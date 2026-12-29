# Keeps /etc/nixos in step with GitHub, so the laptop and the desktop don't
# drift apart. Used by npush, npull and rebuild. Packaged in home/rebuild.nix.
repo=/etc/nixos

usage() {
  cat <<'EOF'
nixgit push "message"      Commit everything, put it on top of what's on
                           GitHub, and push (npush)
nixgit pull                Get what the other machine pushed (npull)

Used by rebuild:
nixgit state               offline, behind (GitHub has commits this machine
                           doesn't), or "ahead N" (N commits to push, maybe 0)
nixgit fetch               Download GitHub's commits without applying them
nixgit sync                Put this machine's commits on top of the fetched ones
nixgit push-lock "subject" ["body"]
                           Commit only flake.lock, and push it
nixgit pending             Say what hasn't been pushed yet
EOF
}

# Root's git reads the key from your home. A GIT_SSH_COMMAND set by the caller wins.
: "${GIT_SSH_COMMAND:=ssh -i $HOME/.ssh/id_ed25519 -o UserKnownHostsFile=$HOME/.ssh/known_hosts -o BatchMode=yes -o ConnectTimeout=5}"
export GIT_SSH_COMMAND
git=$(command -v git)

if [ -t 1 ]; then
  red=$'\e[31m' green=$'\e[32m' yellow=$'\e[33m' dim=$'\e[2m' bold=$'\e[1m' reset=$'\e[0m'
else
  red='' green='' yellow='' dim='' bold='' reset=''
fi

# Reading works as you. Writing needs root, because root owns /etc/nixos.
r() { "$git" -c safe.directory="$repo" -C "$repo" "$@"; }
w() {
  if [ "$(id -u)" = 0 ]; then
    "$git" -C "$repo" "$@"
  else
    sudo env GIT_SSH_COMMAND="$GIT_SSH_COMMAND" "$git" -C "$repo" "$@"
  fi
}

# A quick name lookup first, so being offline doesn't mean waiting for SSH
online() {
  local host
  host=$(r remote get-url origin | sed -E 's|^[a-z+]+://||; s|^[^@]*@||; s|[:/].*||')
  timeout 3 getent ahosts "$host" > /dev/null 2>&1
}

indent() { sed 's/^/  /'; }
rebasing() { [ -d "$repo/.git/rebase-merge" ] || [ -d "$repo/.git/rebase-apply" ]; }
newest_input() { jq '[.nodes[].locked.lastModified // 0] | max' 2> /dev/null || echo 0; }

cmd_state() {
  local remote=''
  if online; then
    remote=$(timeout 15 "$git" -c safe.directory="$repo" -C "$repo" ls-remote origin refs/heads/main 2> /dev/null | cut -f1) || true
  fi
  if [ -z "$remote" ]; then
    echo offline
  elif ! r cat-file -e "$remote^{commit}" 2> /dev/null || ! r merge-base --is-ancestor "$remote" HEAD; then
    echo behind
  else
    echo "ahead $(r rev-list --count "$remote..HEAD")"
  fi
}

cmd_fetch() {
  online || { echo "${yellow}Can't reach GitHub${reset}"; return 1; }
  w fetch --quiet origin
}

# Puts this machine's commits on top of GitHub's. If both changed flake.lock, the
# one with the newest inputs is kept. Any other clash puts everything back.
cmd_sync() {
  local overlap conflicts mine github lock_note=''
  r merge-base --is-ancestor origin/main HEAD && return 0

  # rebuild marks new files with "git add --intent-to-add", and git can't set
  # those aside, so unmark them. They stay as they are on disk.
  w reset --quiet

  # Changes you haven't committed are set aside during the pull and put back
  # after. That only goes cleanly if the new commits don't touch the same files.
  overlap=$(comm -12 \
    <(r status --porcelain --untracked-files=all | cut -c4- | sed 's/.* -> //' | sort -u) \
    <(r diff --name-only HEAD...origin/main | sort -u))
  if [ -n "$overlap" ]; then
    echo "${red}${bold}✗ Can't pull${reset}: these have changes you haven't committed, and the new commits change them too:"
    indent <<< "$overlap"
    echo "Commit them with npush: it pulls and puts your commit on top"
    return 1
  fi

  if ! w -c rebase.autoStash=true rebase origin/main > /dev/null 2>&1; then
    while rebasing; do
      conflicts=$(r diff --name-only --diff-filter=U)
      if [ "$conflicts" != flake.lock ]; then
        w rebase --abort > /dev/null 2>&1 || true
        echo "${red}${bold}✗ Can't pull${reset}: your commits and the new ones change the same lines in:"
        indent <<< "${conflicts:-(unknown, see: ngit rebase origin/main)}"
        echo "Nothing was changed. To sort it out by hand: ngit rebase origin/main"
        return 1
      fi
      # In a rebase, "ours" is GitHub's side and "theirs" is this machine's commit
      github=$(r show :2:flake.lock | newest_input) mine=$(r show :3:flake.lock | newest_input)
      if [ "$mine" -gt "$github" ]; then
        w checkout --theirs -- flake.lock
        lock_note="Both machines updated flake.lock: kept this machine's, it's newer"
      else
        w checkout --ours -- flake.lock
        lock_note="Both machines updated flake.lock: kept GitHub's, it's newer"
      fi
      w add flake.lock
      w -c core.editor=true -c rebase.autoStash=true rebase --continue > /dev/null 2>&1 || true
    done
  fi
  if ! r merge-base --is-ancestor origin/main HEAD; then
    echo "${red}${bold}✗ Couldn't pull${reset}, see: ngit status"
    return 1
  fi
  [ -z "$lock_note" ] || echo "${yellow}$lock_note${reset}"
}

cmd_pull() {
  local count
  cmd_fetch || return 1
  if r merge-base --is-ancestor origin/main HEAD; then
    echo "Already up to date"
    return 0
  fi
  count=$(r rev-list --count HEAD..origin/main)
  echo "${bold}$count new commit(s)${reset}"
  r log --format='  %s' HEAD..origin/main
  cmd_sync || return 1
  echo "${green}${bold}✓ Pulled${reset}, run rebuild to use it"
}

# Gets the commits here onto GitHub, pulling first if GitHub has new ones
publish() {
  local try
  if ! online; then
    echo "${yellow}Committed, but GitHub can't be reached${reset}: run npush again later"
    return 1
  fi
  for try in 1 2; do
    w fetch --quiet origin
    cmd_sync || return 1
    if r merge-base --is-ancestor HEAD origin/main; then
      echo "Nothing to push"
      return 0
    fi
    # Pushing can still lose a race with the other machine: then pull again
    if w push --quiet origin HEAD:main 2> /dev/null; then
      echo "${green}${bold}✓ Pushed${reset}"
      return 0
    fi
    [ "$try" = 1 ] && echo "${dim}GitHub changed meanwhile, trying again${reset}"
  done
  echo "${red}${bold}✗ Couldn't push${reset}, see: ngit push"
  return 1
}

cmd_push() {
  if [ $# -eq 0 ]; then
    echo "Usage: npush \"Your commit message here\""
    return 1
  fi
  w add -A
  if ! r diff --cached --quiet; then
    w commit --quiet -m "$*"
  fi
  publish
}

cmd_push_lock() {
  [ $# -ge 1 ] || { usage; return 2; }
  if ! r diff --quiet HEAD -- flake.lock; then
    if [ $# -ge 2 ]; then
      w commit --quiet -m "$1" -m "$2" -- flake.lock
    else
      w commit --quiet -m "$1" -- flake.lock
    fi
  fi
  publish
}

cmd_pending() {
  local files commits text=''
  files=$(r status --porcelain | wc -l)
  commits=$(r rev-list --count origin/main..HEAD 2> /dev/null || echo 0)
  if [ "$files" -gt 0 ]; then text="$files changed file(s)"; fi
  if [ "$commits" -gt 0 ]; then text="${text:+$text and }$commits commit(s)"; fi
  if [ -n "$text" ]; then
    echo "  ${yellow}Not pushed: $text${reset}${dim} · npush \"message\"${reset}"
  fi
}

case "${1:-}" in
  state) cmd_state ;;
  fetch) cmd_fetch ;;
  sync) cmd_sync ;;
  pull) cmd_pull ;;
  push) shift; cmd_push "$@" ;;
  push-lock) shift; cmd_push_lock "$@" ;;
  pending) cmd_pending ;;
  -h|--help|help|"") usage ;;
  *) echo "Unknown command: $1"; usage; exit 2 ;;
esac
