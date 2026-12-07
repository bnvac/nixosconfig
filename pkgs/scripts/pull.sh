# nix2-pull — bring /etc/nixos up to date without losing your own edits.
# `menu update` and the weekly auto-update run it before rebuilding.
#
#   1. Anything you changed (edited files, new files) is committed locally
#      first, as "My changes on <host>, <date>". Nothing is pushed anywhere;
#      it just means your edits are saved in git and can't get lost.
#      (settings.local.nix and hardware-configuration.nix aren't in git at
#      all, so they're never touched.)
#   2. The update is fetched and your commits are replayed on top of it.
#   3. If an update changed the same lines you did, everything is put back
#      exactly as it was (your edits, the old version) and it tells you
#      which files clashed. Nothing half-merged is ever left behind.
#
#   nix2-pull           do it
#   nix2-pull --quiet   less talk (for the timer); a clash still says why
#   nix2-pull --mine    just list your local commits
dir=${NIXOS_DIR:-/etc/nixos}
quiet=0
case "${1:-}" in
  "" | --mine) ;;
  --quiet) quiet=1 ;;
  *) echo "usage: nix2-pull [--quiet|--mine]"; exit 2 ;;
esac
say() { [ "$quiet" = 1 ] || echo "$@"; }

[ -d "$dir/.git" ] || { echo "nix2-pull: $dir isn't a git clone"; exit 1; }
# git's own files must all belong to the folder's owner. Running git with sudo
# in a folder you own leaves some owned by root (often .git/FETCH_HEAD), and
# then every later fetch fails with "Permission denied".
foreign() { find "$dir" ! -user "$(stat -c %U "$dir")" -print -quit 2>/dev/null; }
# /etc/nixos normally belongs to root; if you can't write it (or root's files
# are in the way), become root.
if [ "$(id -u)" -ne 0 ] && { ! [ -w "$dir/.git" ] || [ -n "$(foreign)" ]; }; then
  exec /run/wrappers/bin/sudo env "PATH=$PATH" "$0" "$@"
fi
if [ "$(id -u)" -eq 0 ] && [ -n "$(foreign)" ]; then
  say ":: giving the files in $dir back to $(stat -c %U "$dir") (some belonged to another user)"
  chown -R "$(stat -c %U:%G "$dir")" "$dir"
fi
cd "$dir" || exit 1
# git always runs as whoever owns the folder. As root in a folder YOU own
# (some people chown /etc/nixos to edit it without sudo), git refuses to work
# ("dubious ownership") and would leave root's files in your repo.
asowner=()
owner=$(stat -c %U .)
if [ "$(id -u)" -eq 0 ] && [ "$owner" != root ] && [ "$owner" != UNKNOWN ]; then
  asowner=(runuser -u "$owner" --)
fi
git() { "${asowner[@]}" "$(type -P git)" "$@"; }
host=$(uname -n)
g() { git -c user.name="nix2 on $host" -c user.email="nix2@localhost" "$@"; }
if [ "${1:-}" = --mine ]; then
  git log --format='  %h  %ad  %s' --date=short '@{upstream}..HEAD'
  exit 0
fi

# Half-finished git work from before: don't pile on top of it.
gd=$(git rev-parse --git-dir)
if [ -d "$gd/rebase-merge" ] || [ -d "$gd/rebase-apply" ] || [ -f "$gd/MERGE_HEAD" ]; then
  echo "nix2-pull: $dir is in the middle of a merge or rebase."
  echo "  Finish it (git status says how) or undo it: sudo git -C $dir rebase --abort  (or merge --abort)"
  exit 1
fi
up=$(git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null) || {
  echo "nix2-pull: the branch in $dir doesn't follow a remote branch, so there's nothing to pull."
  echo "  Fix: sudo git -C $dir branch --set-upstream-to=origin/<branch>"
  exit 1
}

# 1. Save your edits as a local commit.
if [ -n "$(git status --porcelain)" ]; then
  say ":: saving your local changes:"
  [ "$quiet" = 1 ] || git status --short | sed 's/^/     /'
  g add -A
  g commit -q -m "My changes on $host, $(date '+%Y-%m-%d %H:%M')" \
    -m "Saved automatically by nix2-pull before updating."
fi

# 2. Fetch and put your commits on top.
say ":: fetching $up …"
was=$(git rev-parse -q --verify "$up" || true)       # where the update stood last time
git fetch -q || { echo "nix2-pull: couldn't reach the remote (offline?). Nothing changed."; exit 1; }
# Updates land on the repo's main branch. If this machine follows some other
# (old) branch, every update silently never arrives — say so loudly.
remote=${up%%/*}
main=$(git ls-remote --symref "$remote" HEAD 2>/dev/null | awk '/^ref:/ {sub("refs/heads/", "", $2); print $2; exit}')
if [ -n "$main" ] && [ "$up" != "$remote/$main" ]; then
  echo "nix2-pull: WARNING — $dir follows $up, but updates go to $remote/$main."
  echo "  You won't get new fixes until you switch:  sudo git -C $dir checkout -B $main --track $remote/$main"
fi
before=$(git rev-parse HEAD)
if why=$(g rebase -q "$up" 2>&1); then
  mine=$(git rev-list --count "$up..HEAD")
  if [ "$(git rev-parse HEAD)" = "$before" ]; then
    say ":: already up to date"
  else
    say ":: updated — what's new:"
    # Each change's one-line title, newest first (merges and your own commits left out).
    if [ "$quiet" != 1 ] && [ -n "$was" ]; then
      news=$(git log --no-merges --format='%s' "$was..$up" 2>/dev/null || true)
      n=$(printf '%s' "$news" | grep -c . || true)
      printf '%s\n' "$news" | head -n 15 | sed 's/^/     • /'
      [ "$n" -gt 15 ] && echo "     … and $((n - 15)) more (git -C $dir log $was..$up)"
    fi
  fi
  [ "$mine" -gt 0 ] && say ":: your own changes on top: $mine commit(s) (nix2-pull --mine lists them)"
  exit 0
fi

# 3. A clash: undo the attempt, leave everything as it was.
clash=$(git diff --name-only --diff-filter=U 2>/dev/null)
g rebase --abort 2>/dev/null || true
git reset -q --hard "$before"
# As the folder's owner: running git with sudo in a folder you own is what
# leaves root-owned files behind.
as=""; [ "$(stat -c %U .)" = root ] && as="sudo "
if [ -z "$clash" ]; then
  echo "nix2-pull: the update couldn't be applied. Nothing changed. Git said:"
  printf '%s\n' "$why" | grep -v '^hint:' | head -n 12 | sed 's/^/    /'
  echo "  Your own commits on top of the update: ${as}git -C $dir log --oneline $up..HEAD"
  exit 1
fi
echo "nix2-pull: the update changes the same lines as your own edits, so it wasn't applied."
echo "  Your changes are safe: every file is just as it was. The files that clash:"
printf '%s\n' "$clash" | sed 's/^/    /'
echo "  To merge them by hand:  cd $dir && ${as}git rebase $up"
echo "  (fix each file git names, then: ${as}git add <file> && ${as}git rebase --continue;"
echo "   changed your mind: ${as}git rebase --abort). Then run menu update again."
exit 1
