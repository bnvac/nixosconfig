# ai-models — get models from Hugging Face, kept on your models partition.
#
#   ai-models                 the menu: search, paste a link, installed, remove…
#   ai-models search WORDS    find GGUF models (most downloaded first) and install one
#   ai-models get REPO|LINK   install owner/name or a huggingface.co link
#   ai-models list            what's installed, and how much room is left
#   ai-models rm [NAME]       remove an Ollama model
#   ai-models share           add models downloaded in Unsloth/LM Studio now
#   ai-models disk            choose the partition models live on (never formats)
#
# GGUF models (the ones that run locally) go straight into Ollama:
# `ollama pull hf.co/owner/name:Q4_K_M` — then `ollama run`, ai-local, Neb and
# Open WebUI all see them. Others (safetensors, for Unsloth / Python) are
# downloaded to the Hugging Face folder. Gated models (Llama, Gemma …): accept
# the licence on the model's page, then `hf auth login` once.
models_dir=${AI_MODELS_DIR:-}
hf_home=${HF_HOME:-$HOME/.cache/huggingface}
api=https://huggingface.co/api

die() { gum style --foreground 1 "$*"; exit 1; }
where() {
  local d=${models_dir:-/var/lib/ollama}
  echo "Models: $d$( [ -z "$models_dir" ] && echo '   (no separate partition set: ai-models disk)')"
  # (the folder may not exist yet: then say nothing rather than stop)
  { df -h --output=avail,size "$d" 2>/dev/null || true; } | tail -n +2 | awk '{print "Free: " $1 " of " $2}'
}

# owner/name from "owner/name", "hf.co/owner/name", or any huggingface.co link
repo_of() {
  local r=$1
  r=${r#https://}; r=${r#http://}; r=${r#huggingface.co/}; r=${r#hf.co/}; r=${r#www.huggingface.co/}
  r=${r%%\?*}
  IFS=/ read -r o n _ <<<"$r"
  [ -n "$o" ] && [ -n "${n:-}" ] || return 1
  echo "$o/${n%%:*}"
}

# quantisations available as GGUF in a repo (Q4_K_M first when present)
quants() {
  curl -fsS --max-time 20 "$api/models/$1" \
    | jq -r '.siblings[]?.rfilename | select(test("\\.gguf$"; "i"))' \
    | grep -v -i 'mmproj' \
    | grep -oiE '(IQ[1-4]_[A-Z0-9_]+|Q[2-8]_[A-Z0-9_]+|Q[2-8]_[0-9]|BF16|F16|F32)' \
    | tr '[:lower:]' '[:upper:]' | sed 's/_$//' | sort -u \
    | awk '{ k = ($0 == "Q4_K_M") ? 0 : ($0 ~ /^Q4/) ? 1 : ($0 ~ /^Q5|^Q6/) ? 2 : 3; print k "\t" $0 }' \
    | sort -k1,1n -k2 | cut -f2
}

get() {
  local repo q
  repo=$(repo_of "$1") || die "Not a model: $1  (want owner/name or a huggingface.co link)"
  echo "Model: $repo"
  where
  q=$(quants "$repo" || true)
  if [ -n "$q" ]; then
    q=$(printf '%s\n' "$q" | gum choose --header "Which size? Q4_K_M is the usual pick; bigger Q = better and larger") || exit 0
    echo
    ollama pull "hf.co/$repo:$q" || die "Download failed. Gated model? Accept its licence on huggingface.co, then: hf auth login"
    gum style --foreground 2 "Installed: hf.co/$repo:$q  —  try it: ollama run hf.co/$repo:$q  (or ai-local)"
  else
    gum confirm "$repo has no GGUF files (it's for Python/Unsloth, not Ollama). Download it to $hf_home?" || exit 0
    hf download "$repo" || die "Download failed. Gated model? Accept its licence on huggingface.co, then: hf auth login"
    gum style --foreground 2 "Downloaded to $hf_home (Unsloth and transformers find it by name: $repo)"
  fi
}

search() {
  local q=$* picked
  [ -n "$q" ] || q=$(gum input --placeholder "e.g. qwen3 coder, gemma, llama 8b") || exit 0
  [ -n "$q" ] || exit 0
  picked=$(curl -fsS --max-time 20 -G "$api/models" --data-urlencode "search=$q" \
             --data-urlencode "filter=gguf" --data-urlencode "sort=downloads" \
             --data-urlencode "direction=-1" --data-urlencode "limit=40" \
           | jq -r '.[] | "\(.id)\t\(.downloads // 0)"' \
           | awk -F'\t' '{ printf "%-60s %8s downloads\n", $1, $2 }' \
           | gum filter --placeholder "pick one" --height 20) || exit 0
  get "${picked%% *}"
}

list() {
  where; echo
  gum style --faint "In Ollama:"; ollama list 2>/dev/null || echo "(ollama isn't running)"
  if [ -d "$hf_home/hub" ]; then
    echo; gum style --faint "Hugging Face downloads ($hf_home):"
    du -sh "$hf_home"/hub/models--* 2>/dev/null | sed 's|models--||; s|--|/|' | sed "s|$hf_home/hub/||"
  fi
}

rm_model() {
  local m=${1:-}
  [ -n "$m" ] || m=$(ollama list 2>/dev/null | awk 'NR>1 {print $1}' | gum choose --header "Remove which model?") || exit 0
  [ -n "$m" ] || exit 0
  gum confirm "Remove $m?" && ollama rm "$m"
}

disk() {
  echo "Pick the partition your models should live on. It must already have a"
  echo "filesystem (ext4 is best); this never formats anything."
  echo
  local line dev uuid fs parts
  # JSON: empty columns (no label, not mounted) can't shift the others.
  parts=$(lsblk -Jpo NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT,UUID)
  line=$(jq -r '.. | objects | select(has("fstype") and .fstype != null and .uuid != null)
                    | select(.fstype | test("^(swap|crypto_LUKS|vfat|squashfs|iso9660)$") | not)
                    | [.name, .size, .fstype, (.label // "-"), (.mountpoint // "(not mounted)")] | @tsv' <<<"$parts" \
           | awk -F'\t' '{ printf "%-16s %8s  %-6s %-14s %s\n", $1, $2, $3, $4, $5 }' \
           | gum choose --header "NAME             SIZE  FS     LABEL          MOUNTED AT") || {
    echo "No partition with a filesystem found (or none picked). A new one must be formatted"
    echo "first — this erases it!  e.g.: sudo mkfs.ext4 -L models /dev/sdXN"; exit 0; }
  dev=${line%% *}
  field() { jq -r --arg d "$dev" --arg f "$1" '.. | objects | select(.name? == $d) | .[$f] // empty' <<<"$parts" | head -1; }
  uuid=$(field uuid); fs=$(field fstype)
  [ -n "$uuid" ] || die "$dev has no filesystem UUID. Format it first (this erases it!), e.g.: sudo mkfs.ext4 -L models $dev"
  case "$fs" in ntfs*|exfat|vfat) gum style --foreground 3 "Note: $fs can't keep Linux permissions; ext4 works best for models." ;; esac
  local dir mp
  mp=$(field mountpoint)
  if [ -n "$mp" ]; then
    # Already mounted (your root, /home, a data disk): use a folder on it.
    dir=$(gum input --value "${mp%/}/ai-models" --header "It's mounted at $mp — keep models in") || exit 0
    sudo nix2-setup unset aiModelsDevice >/dev/null 2>&1 || true
    sudo nix2-setup set aiModelsDir "$dir"
  else
    dir=$(gum input --value "/mnt/models" --header "Mount it at") || exit 0
    sudo nix2-setup set aiModelsDevice "/dev/disk/by-uuid/$uuid"
    sudo nix2-setup set aiModelsDir "$dir"
  fi
  gum style --foreground 2 "Set: $dev → $dir. Ollama's models and the Hugging Face cache go there after a rebuild."
  gum confirm "Rebuild now?" && rebuild --no-update
  echo "Models you already had stay in /var/lib/ollama/models; pull them again to move them (or delete them there)."
}

case "${1:-}" in
  search) shift; search "$@" ;;
  get) get "${2:?usage: ai-models get owner/name}" ;;
  list|ls) list ;;
  rm|remove) rm_model "${2:-}" ;;
  disk) disk ;;
  share)
    echo "Looking for models from Unsloth Studio, LM Studio, Hugging Face and Downloads…"
    /run/wrappers/bin/sudo systemctl start model-share
    journalctl -u model-share -n 20 --no-pager -o cat | grep '^model-share:' || echo "Nothing new." ;;
  -h|--help|help)
    echo "ai-models | search WORDS | get REPO|LINK | list | rm [NAME] | disk | share" ;;
  "")
    while true; do
      a=$(gum choose --header "Local AI models — $(where | head -1)" \
            "Search Hugging Face" "Paste a Hugging Face link" "Installed models" \
            "Add models from Unsloth / LM Studio" "Remove a model" "Choose the models partition" "Quit") || exit 0
      case "$a" in
        # each in a subshell: cancelling a picker comes back here
        Search*) ( search ) || true ;;
        Paste*) l=$(gum input --placeholder "https://huggingface.co/owner/name  or  owner/name") && [ -n "$l" ] && { ( get "$l" ) || true; } ;;
        Installed*) ( list ) || true ;;
        Remove*) ( rm_model ) || true ;;
        Add*) ( "$0" share ) || true ;;
        Choose*) ( disk ) || true ;;
        Quit) exit 0 ;;
      esac
      echo; gum input --placeholder "Enter for the menu" >/dev/null || exit 0
    done ;;
  *) get "$1" ;;
esac
