# pkg — find and install software, the easy way. No full rebuild to try things.
#
#   pkg                  full-screen search TUI: type to find a package, pick it,
#                        choose to add it to the config (or just install it now)
#   pkg search TERM…     list matching packages (name + what they are)
#   pkg add PKG…         install NOW into your profile — instant, no rebuild, no
#                        sudo. Just for you on this machine, and it won't come
#                        back on a fresh install or on your other machines.
#   pkg keep PKG…        install now AND write it into this machine's config so
#                        it survives rebuilds and reinstalls (packages.local.list)
#   pkg keep -g PKG…     …for ALL your machines — packages.list, tracked in git,
#                        so `menu update` on another machine picks it up
#   pkg rm PKG…          remove it (from your profile and from both lists)
#   pkg list             what you've kept, and what's installed just-for-now
#   pkg refresh          rebuild the search index
#
# "add" is nix-env (per-user, instant). "keep" also appends one line per package
# to a plain list that core.nix reads into environment.systemPackages, so a kept
# package is declared like everything else — visible to `debloat`, removable,
# and (with -g) synced. Names are nixpkgs attribute paths (what `pkg search`
# shows on the left, e.g. `ripgrep`, `python3Packages.httpie`).

DIR="${NIXOS_DIR:-/etc/nixos}"
GLOBAL="$DIR/packages.list"
LOCAL="$DIR/packages.local.list"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/mooreos/pkgs.tsv"
NIXPKGS="${NIXPKGS_EXPR:-<nixpkgs>}"

have() { command -v "$1" >/dev/null 2>&1; }
die() { echo "pkg: $*" >&2; exit 1; }

usage() {
  # Print this file's leading comment block (works whichever line it starts on).
  awk '/^# pkg / {p=1} p && /^#/ {sub(/^# ?/, ""); print; next} p {exit}' "$0"
}

# Build the searchable index of every package in your nixpkgs. Slow (it reads
# all of nixpkgs once) but cached, so only the first search waits.
build_cache() {
  mkdir -p "$(dirname "$CACHE")"
  echo "pkg: building the package index (one-off, about a minute)…" >&2
  local tmp err
  tmp="$(mktemp)"
  err="$(mktemp)"
  if nix-env -f "$NIXPKGS" -qaP --meta --json 2>"$err" \
       | jq -r 'to_entries[] | [.key, (.value.meta.description // "")] | @tsv' >"$tmp" \
       && [ -s "$tmp" ]; then
    mv "$tmp" "$CACHE"
    rm -f "$err"
  else
    rm -f "$tmp"
    echo "pkg: couldn't build the package index:" >&2
    sed 's/^/  /' "$err" >&2
    rm -f "$err"
    return 1
  fi
}

ensure_cache() { [ -s "$CACHE" ] || build_cache; }

# Lines from CACHE matching every TERM (case-insensitive, literal). attr<TAB>desc
search() {
  ensure_cache || return 1
  local out t
  out="$(cat "$CACHE")"
  for t in "$@"; do
    out="$(printf '%s\n' "$out" | grep -iF -- "$t" || true)"
  done
  printf '%s\n' "$out"
}

install_now() {
  [ "$#" -gt 0 ] || die "install what? e.g. pkg add ripgrep"
  local p
  for p in "$@"; do
    echo ":: installing $p …"
    nix-env -f "$NIXPKGS" -iA "$p" \
      || echo "pkg: couldn't install '$p' — check the name with: pkg search $p" >&2
  done
}

# Append PKG to a list file, with sudo if the repo isn't ours to write.
add_to_list() {
  local file="$1" pkg="$2"
  if [ -e "$file" ] && grep -qxF "$pkg" "$file"; then return 0; fi
  if [ -w "$file" ] || { [ ! -e "$file" ] && [ -w "$(dirname "$file")" ]; }; then
    printf '%s\n' "$pkg" >>"$file"
  else
    printf '%s\n' "$pkg" | sudo tee -a "$file" >/dev/null
  fi
}

remove_from_list() {
  local file="$1" pkg="$2" tmp
  [ -e "$file" ] || return 0
  grep -qxF "$pkg" "$file" || return 0
  tmp="$(mktemp)"
  grep -vxF "$pkg" "$file" >"$tmp" || true
  if [ -w "$file" ]; then cat "$tmp" >"$file"; else sudo cp "$tmp" "$file"; fi
  rm -f "$tmp"
}

cmd_search() {
  [ "$#" -gt 0 ] || die "what to search for? e.g. pkg search image editor"
  local r
  r="$(search "$@")" || return 1
  [ -n "$r" ] || { echo "no packages match: $*"; return 1; }
  printf '%s\n' "$r" | awk -F'\t' '{printf "%-28s %s\n", $1, $2}'
}

cmd_keep() {
  local file="$LOCAL" scope="this machine" p
  case "${1:-}" in
    -g|--global) file="$GLOBAL"; scope="all your machines"; shift ;;
  esac
  [ "$#" -gt 0 ] || die "keep what? e.g. pkg keep ripgrep"
  [ -d "$DIR" ] || die "config repo not found at $DIR (set NIXOS_DIR)"
  for p in "$@"; do
    add_to_list "$file" "$p" || die "couldn't write $file"
    echo ":: kept $p for $scope"
    if nix-env -f "$NIXPKGS" -iA "$p" >/dev/null 2>&1; then
      echo "   installed now; the next rebuild makes it permanent"
    else
      echo "   added to the list; it installs on the next rebuild (check the name if that fails)"
    fi
  done
  if [ "$file" = "$GLOBAL" ]; then
    echo "On your other machines: commit & push $DIR, then run 'menu update' there."
  fi
  if [ -t 0 ]; then
    printf 'Rebuild now to apply? [y/N] '
    read -r a || a=""
    case "$a" in
      y|Y)
        if rebuild --no-update; then
          # drop the now-duplicate per-user copies; the declarative ones win
          for p in "$@"; do nix-env -e "$p" >/dev/null 2>&1 || true; done
        fi
        ;;
    esac
  else
    echo "Run 'rebuild' to apply."
  fi
}

cmd_rm() {
  [ "$#" -gt 0 ] || die "remove what? e.g. pkg rm ripgrep"
  local p
  for p in "$@"; do
    nix-env -e "$p" >/dev/null 2>&1 || true
    remove_from_list "$LOCAL" "$p"
    remove_from_list "$GLOBAL" "$p"
    echo ":: removed $p"
  done
  if [ -t 0 ]; then
    printf 'Rebuild now to apply? [y/N] '
    read -r a || a=""
    case "$a" in y|Y) rebuild --no-update ;; esac
  fi
}

cmd_list() {
  echo "Kept for this machine ($LOCAL):"
  if [ -s "$LOCAL" ]; then sed 's/^/  /' "$LOCAL"; else echo "  (none)"; fi
  echo "Kept for all machines ($GLOBAL):"
  if [ -s "$GLOBAL" ]; then sed 's/^/  /' "$GLOBAL"; else echo "  (none)"; fi
  echo "Installed just-for-now in your profile:"
  nix-env -q 2>/dev/null | sed 's/^/  /' || true
}

# Full-screen terminal TUI: type to search the whole package set live (fzf
# filters as you type), Enter to pick, then choose what to do with it. No
# dmenu, no desktop bar — its own thing, works over SSH / in any terminal.
cmd_pick() {
  have fzf || die "no TUI here (fzf missing) — use: pkg search TERM / pkg keep NAME"
  ensure_cache || die "couldn't build the package index"
  local line pkg action
  # fzf over "attr<TAB>description": shows both columns, searches both, and the
  # preview pane spells out the description for the highlighted row.
  line="$(fzf --delimiter='\t' --with-nth=1,2 \
              --prompt='search packages > ' \
              --header='type to search · Enter to choose · Esc to cancel' \
              --height=100% --reverse --cycle \
              --preview='printf "%s\n\n%s" {1} {2}' --preview-window='down,4,wrap' \
              <"$CACHE")" || exit 0
  [ -n "$line" ] || exit 0
  pkg="$(printf '%s' "$line" | cut -f1)"
  [ -n "$pkg" ] || exit 0
  # Pick what to do, in the same TUI. Default (top) is the one that lands it in
  # the config for every machine, since that's usually the point.
  action="$(printf '%s\n%s\n%s\n' \
    "keep-global	Add $pkg to the config for ALL my machines (synced via git)" \
    "keep-local	Keep $pkg on THIS machine only" \
    "now	Install $pkg now, just once (no rebuild)" \
    | fzf --delimiter='\t' --with-nth=2 --prompt="$pkg > " \
          --header='what should happen with it?' --height=40% --reverse --cycle)" || exit 0
  case "$(printf '%s' "$action" | cut -f1)" in
    keep-global) cmd_keep -g "$pkg" ;;
    keep-local)  cmd_keep "$pkg" ;;
    now)         install_now "$pkg" ;;
    *)           exit 0 ;;
  esac
}

case "${1:-}" in
  ""|pick)                   cmd_pick ;;
  search|find|s)             shift; cmd_search "$@" ;;
  add|install|i)             shift; install_now "$@" ;;
  keep|k)                    shift; cmd_keep "$@" ;;
  rm|remove|uninstall)       shift; cmd_rm "$@" ;;
  list|ls)                   cmd_list ;;
  refresh|update)            build_cache ;;
  help|-h|--help)            usage ;;
  *)                         cmd_search "$@" ;;   # `pkg firefox` → search for it
esac
