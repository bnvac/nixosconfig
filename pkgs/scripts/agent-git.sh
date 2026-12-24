# agent-git — let your coding agents (Claude Code, OpenCode, T3 Code, and your
# own models) work with your GitHub and Gitea repositories.
#   agent-git            sign in (only what isn't yet) and connect everything
#   agent-git status     what's signed in and connected
#   agent-git sync       refresh OpenCode's list of local models
#   agent-git mcp gitea|github    (the agents run this; not for you)
# Tokens stay where gh and tea keep them; the agents' settings hold none.
#   env: GITEA_URLS (space separated, first that answers wins)
tea_cfg=${XDG_CONFIG_HOME:-$HOME/.config}/tea/config.yml
oc_cfg=${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode.json
claude_md=$HOME/.claude/CLAUDE.md
ollama_url=${OLLAMA_URL:-http://127.0.0.1:11434}

# (the single quotes are yq's own syntax)
# shellcheck disable=SC2016
tea_field() { [ -f "$tea_cfg" ] && f="$1" yq -r '([.logins[] | select(.default == true)][0] // .logins[0]) | .[strenv(f)] // ""' "$tea_cfg"; }

gitea_url() {
  local u
  for u in ${GITEA_URLS:-http://127.0.0.1:3002}; do
    curl -fs -o /dev/null --max-time 4 "$u/api/v1/version" && { echo "$u"; return 0; }
  done
  return 1
}

# Add our two tool servers and the local models to OpenCode, keeping the rest.
opencode_config() {
  local models new
  models=$(curl -fs --max-time 3 "$ollama_url/api/tags" 2>/dev/null \
    | jq -c '[.models[].name] | map({key: ., value: {name: .}}) | from_entries' 2>/dev/null) || models=''
  [ -n "$models" ] || models='{}'
  mkdir -p "$(dirname "$oc_cfg")"
  [ -s "$oc_cfg" ] || printf '{"\044schema":"https://opencode.ai/config.json"}\n' > "$oc_cfg"
  if ! new=$(jq --argjson m "$models" --arg url "$ollama_url/v1" '
      .mcp.gitea  //= {type:"local", command:["agent-git","mcp","gitea"],  enabled:true}
    | .mcp.github //= {type:"local", command:["agent-git","mcp","github"], enabled:true}
    | if ($m | length) == 0 then . else
        .provider.ollama.npm //= "@ai-sdk/openai-compatible"
        | .provider.ollama.name //= "Ollama (this machine)"
        | .provider.ollama.options.baseURL //= $url
        | .provider.ollama.models = ($m + (.provider.ollama.models // {} | with_entries(select(.key as $k | $m | has($k)))))
      end' "$oc_cfg"); then
    echo "agent-git: $oc_cfg isn't plain JSON, so it was left alone" >&2
    return 1
  fi
  printf '%s\n' "$new" > "$oc_cfg"
}

case "${1:-setup}" in
  mcp)
    case "${2:-}" in
      gitea)
        token=$(tea_field token); url=$(tea_field url)
        [ -n "$token" ] || { echo "Gitea isn't set up: run agent-git" >&2; exit 1; }
        GITEA_ACCESS_TOKEN=$token exec gitea-mcp -t stdio -host "$url" ;;
      github)
        token=$(gh auth token 2>/dev/null) || { echo "GitHub isn't signed in: run agent-git" >&2; exit 1; }
        GITHUB_PERSONAL_ACCESS_TOKEN=$token exec github-mcp-server stdio ;;
      *) echo "usage: agent-git mcp gitea|github" >&2; exit 2 ;;
    esac ;;

  sync) opencode_config ;;

  status)
    if gh auth status >/dev/null 2>&1; then echo "GitHub: signed in"; else echo "GitHub: not signed in"; fi
    if [ -n "$(tea_field token)" ]; then echo "Gitea:  $(tea_field url)"; else echo "Gitea:  not set up"; fi
    echo "Claude Code tools:"; claude mcp list 2>/dev/null | grep -E '^(gitea|github):' || echo "  none yet (agent-git)"
    ;;

  setup)
    echo "── GitHub ──"
    if gh auth status >/dev/null 2>&1; then echo "Already signed in."
    else gh auth login --hostname github.com --git-protocol https --web || echo "Skipped GitHub."; fi
    gh auth status >/dev/null 2>&1 && gh auth setup-git

    echo "── Gitea ──"
    if [ -n "$(tea_field token)" ]; then echo "Already set up: $(tea_field url)"
    elif url=$(gitea_url); then
      echo "Make a token at $url/user/settings/applications"
      echo "  (Generate New Token; give it read and write on repository, issue and user)."
      read -r -s -p "Paste it here (Enter to skip): " token; echo
      if [ -n "$token" ]; then
        # --helper: git uses the same login for clone and push
        GITEA_SERVER_TOKEN=$token tea logins add --name home --url "$url" --helper \
          && echo "Gitea connected." || echo "That token didn't work; run agent-git again."
      fi
    else echo "No Gitea answered (tried: ${GITEA_URLS:-http://127.0.0.1:3002}). Is the server on?"; fi

    echo "── Agents ──"
    for s in gitea github; do
      if claude mcp get "$s" >/dev/null 2>&1; then echo "Claude Code: $s already connected"
      else claude mcp add --scope user "$s" -- agent-git mcp "$s" >/dev/null && echo "Claude Code: $s connected"; fi
    done
    opencode_config && echo "OpenCode: tools and local models added"
    if [ ! -e "$claude_md" ]; then
      mkdir -p "$(dirname "$claude_md")"
      printf '%s\n' \
        "# How to work with my repositories" \
        "- Projects live in ~/projects; clone there if one is missing." \
        "- GitHub: use \`gh\` (or the github tools). My own Gitea: \`tea\` (or the gitea tools)." \
        "- Work on a branch. Ask before pushing to the default branch, merging, or deleting anything." \
        "- Never commit secrets." > "$claude_md"
      echo "Wrote $claude_md (yours to edit; your local models read it too)."
    fi
    ;;
  *) echo "usage: agent-git [status|sync]" >&2; exit 2 ;;
esac
