# Quiet NixOS rebuilds: the output goes to a log file, and the terminal only
# shows progress, a short summary, or the error. Packaged in home/rebuild.nix.
flake=/etc/nixos
profile=/nix/var/nix/profiles/system
logs="${XDG_STATE_HOME:-$HOME/.local/state}/rebuild"
keep_logs=20

usage() {
  cat <<'EOF'
rebuild [options]          Build and switch to the current config
rebuild update [inputs]    Show what an update of the flake inputs (all by
                           default) changes, then install it if you agree.
                           Puts flake.lock back if the build fails.
rebuild preview            Show the full package list from the last update
rebuild log                Open the last log
rebuild diff               Show what the last rebuild changed
rebuild undo               Go back to the previous generation

Before building, checks whether the other machine pushed commits to GitHub,
and offers to pull them. After an update, pushes the new flake.lock.

-v, --verbose              Show the full output as well
-y, --yes                  Install updates and pull without asking
--no-git                   Don't check GitHub or push
Other options go to nixos-rebuild, for example --show-trace
EOF
}

# --- Runs as root, with its output already going to the log -------------------
if [ "${1:-}" = __root ]; then
  new_lock=$2; shift 2
  exec 9> /run/nixos-rebuild-quiet.lock
  flock -n 9 || { echo "error: another rebuild is already running"; exit 1; }

  # Nix ignores files git doesn't know about, so register new ones
  git -C "$flake" add --intent-to-add . || true

  if [ -n "$new_lock" ]; then
    backup=$(mktemp)
    cat "$flake/flake.lock" > "$backup"
    finished=0
    before=$(readlink -f "$profile")
    # Keep the new lock file only if the system built from it was installed
    # shellcheck disable=SC2329
    restore() {
      if [ "$finished" = 0 ] && [ "$(readlink -f "$profile")" = "$before" ]; then
        cat "$backup" > "$flake/flake.lock"
        echo "@@ flake.lock restored"
      fi
      rm -f "$backup"
    }
    trap restore EXIT
    trap 'exit 130' INT TERM
    cat "$new_lock" > "$flake/flake.lock"
  fi

  # "switch --specialisation X" would also make X the default boot entry. Install
  # the main system as the default instead, then switch to X only for now.
  special='' args=()
  while [ $# -gt 0 ]; do
    case $1 in
      --specialisation) special=$2; shift 2 ;;
      *) args+=("$1"); shift ;;
    esac
  done
  if [ -n "$special" ] && [ "${args[0]}" = switch ]; then args[0]=boot; fi

  echo "@@ Building"
  nixos-rebuild "${args[@]}"
  if [ -n "$special" ]; then
    "$profile/specialisation/$special/bin/switch-to-configuration" test
  fi
  # shellcheck disable=SC2034
  finished=1
  exit 0
fi

# --- Runs as you ---------------------------------------------------------------
verbose=0 yes=0 git_check=1 update=0 undo=0 new_lock='' inputs=() options=()
case "${1:-}" in
  -h|--help|help) usage; exit 0 ;;
  log)
    [ -e "$logs/last.log" ] || { echo "No rebuild log yet"; exit 1; }
    exec less -R +G "$logs/last.log" ;;
  diff)
    [ -e "$logs/last.diff" ] || { echo "Nothing to compare yet"; exit 1; }
    exec less -RFX "$logs/last.diff" ;;
  preview)
    [ -e "$logs/last.preview" ] || { echo "No update preview yet"; exit 1; }
    exec less -FX "$logs/last.preview" ;;
  undo) undo=1; shift ;;
  update)
    update=1; shift
    while [ $# -gt 0 ] && [[ $1 != -* ]]; do inputs+=("$1"); shift; done ;;
  ""|-*) ;;
  *) echo "Unknown command: $1"; usage; exit 2 ;;
esac
for arg in "$@"; do
  case $arg in
    -v|--verbose) verbose=1 ;;
    -y|--yes) yes=1 ;;
    --no-git) git_check=0 ;;
    *) options+=("$arg") ;;
  esac
done

if [ -t 1 ]; then
  red=$'\e[31m' green=$'\e[32m' yellow=$'\e[33m' dim=$'\e[2m' bold=$'\e[1m' reset=$'\e[0m'
else
  red='' green='' yellow='' dim='' bold='' reset=''
fi

command=(switch --flake "$flake#$(uname -n)" --fallback)
[ "$undo" = 1 ] && command=(switch --rollback)
# Stay on the "eac" boot entry if it's the one running. Only until the next
# restart: the normal entry stays the default (see __root above).
special=''
if [[ $(uname -r) == *-eac ]]; then
  special=eac
  command+=(--specialisation eac)
fi
command+=("${options[@]}")

plain() { sed -E 's/\x1b\[[0-9;]*[A-Za-z]//g' "$@"; }
count() { grep -cE "$1" "$log" || true; }
elapsed() { printf '%dm%02ds' $((SECONDS / 60)) $((SECONDS % 60)); }

# Toast through Caelestia, or a normal notification if that fails
announce() {
  local out
  out=$(timeout 5 caelestia shell ipc toaster "$1" "$2" "$3" "$4" 2>&1) && [ -z "$out" ] && return
  timeout 5 notify-send -a NixOS "$2" "$3" 2> /dev/null || true
}

progress() {
  local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏' i=0 stage built fetched detail
  while :; do
    stage=$(grep -oE '^@@ (Checking for updates|Comparing versions|Building)' "$log" | tail -n 1 | cut -c4-) || true
    if grep -qE '^(switching to system configuration|activating the configuration)' "$log"; then stage=Switching; fi
    built=$(count "^building '/nix/store") fetched=$(count "^copying path '/nix/store")
    detail=''
    [ "$built" -gt 0 ] && detail+=" · $built built"
    [ "$fetched" -gt 0 ] && detail+=" · $fetched downloaded"
    printf '\r\e[K%s %s%s%s · %s%s' "${frames:i++%10:1}" "${stage:-Starting}" "$dim" "$detail" "$(elapsed)" "$reset"
    sleep 0.2
  done
}

for input in "${inputs[@]}"; do
  jq -e --arg n "$input" '.nodes.root.inputs | has($n)' "$flake/flake.lock" > /dev/null && continue
  echo "No input called '$input'. Available:"
  jq -r '.nodes.root.inputs | keys | join(" ")' "$flake/flake.lock" | fold -s -w 76 | sed 's/^/  /'
  exit 2
done

mkdir -p "$logs"
log="$logs/$(date +%Y-%m-%d_%H-%M-%S).log"
: > "$log"
ln -sfn "$log" "$logs/last.log"
find "$logs" -name '*.log' -type f -printf '%f\n' | sort -r | tail -n +$((keep_logs + 1)) \
  | while read -r old; do rm -f "$logs/$old"; done

spinner='' tmp=''
start_progress() {
  [ -t 1 ] && [ "$verbose" = 0 ] || return 0
  printf '\e[?25l'
  progress & spinner=$!
}
stop_progress() {
  [ -n "$spinner" ] || return 0
  kill "$spinner" 2> /dev/null || true
  wait "$spinner" 2> /dev/null || true
  spinner=''
  printf '\r\e[K\e[?25h'
}
cleanup() {
  stop_progress
  [ -z "$tmp" ] || rm -rf "$tmp"
}
trap cleanup EXIT
interrupted=0
trap 'interrupted=1' INT

# The cause is at the end. Leave out the usual noise.
show_error() {
  echo
  plain "$log" | awk '/^@@ (Checking|Comparing|Building)/ { text = ""; next } { text = text $0 "\n" } END { printf "%s", text }' \
    | grep -vE "^(@@ |evaluation warning:|warning: Git tree|(building|copying path) '/nix/store)" | tail -n 30 || true
  echo
  echo "${dim}Full log: rebuild log${reset}"
}

cancelled() {
  echo "${yellow}Cancelled${reset}, nothing was changed"
  exit 130
}

# "name old → new" for every package in the new system whose version differs.
# Reads the dry run's store paths, and compares them with the current system.
compare_versions() {
  { nix-store -qR "$profile" | sed 's/^/old /'
    grep -oE "^  /nix/store/[^ ]+" "$1" | sed 's/^  /new /'; } | awk '
    { path = $2; sub(/^\/nix\/store\/[a-z0-9]+-/, "", path); sub(/\.drv$/, "", path)
      if (path ~ /\.(patch|diff|tar\.[a-z0-9]+|tgz|zip|crate|json|service|conf|sh)$/) next
      if (!match(path, /-[0-9][^-]*/)) next
      name = substr(path, 1, RSTART - 1); version = substr(path, RSTART + 1)
      sub(/[-_]fish-completions$/, "", version)
      sub(/-[0-9]+(-(bin|dev|getent|locales|static|lib|debug))*$/, "", version)
      sub(/-(bin|dev|lib|man|doc|info|out|debug|data|terminfo|npm|corepack|source|src|vendor|usr-target|fhsenv.*|bwrap|init)$/, "", version)
      if ($1 == "old") { if (!((name, version) in had)) { had[name, version] = 1; old[name] = old[name] (old[name] ? ", " : "") version } }
      else if (name in old && !((name, version) in had) && !((name, version) in seen)) { seen[name, version] = 1; new[name] = new[name] (new[name] ? ", " : "") version } }
    END { for (name in new) print name " " old[name] " → " new[name] }' | sort
}

# Works out the update on a copy, so the real config isn't touched until you agree
preview_update() {
  local new="$tmp/nixos" inputs_changed all apps
  echo "@@ Checking for updates"
  mkdir "$new"
  cp -r --no-preserve=mode,ownership "$flake/." "$new/"
  rm -rf "$new/.git"
  nix flake update "${inputs[@]}" --flake "path:$new" || return 1

  # shellcheck disable=SC2016
  jq -nr --slurpfile a "$flake/flake.lock" --slurpfile b "$new/flake.lock" '
    def locked($l; $n): $l.nodes.root.inputs[$n] as $k
      | if ($k | type) == "string" then $l.nodes[$k].locked else null end;
    def day: if . then (.lastModified // 0 | strftime("%Y-%m-%d")) else "new" end;
    $b[0].nodes.root.inputs | keys[] as $n
    | locked($a[0]; $n) as $o | locked($b[0]; $n) as $c
    | select($c != null and $o.narHash != $c.narHash)
    | "\($n) \($o | day) → \($c | day)"' > "$tmp/inputs"
  inputs_changed=$(wc -l < "$tmp/inputs")
  [ "$inputs_changed" -gt 0 ] || return 0

  echo "@@ Comparing versions"
  nix build --dry-run --no-link \
    "path:$new#nixosConfigurations.$(uname -n).config.system.build.toplevel" 2>&1 | tee "$tmp/dry" || return 1
  compare_versions "$tmp/dry" > "$tmp/versions"

  # Packages you installed yourself, rather than libraries they need
  for all in "$profile/sw" "/etc/profiles/per-user/$USER"; do
    [ -e "$all" ] && nix-store -q --references "$(readlink -f "$all")"
  done | sed -E 's|^/nix/store/[a-z0-9]+-||; s/-[0-9].*//' | sort -u > "$tmp/installed"
  apps=$(awk 'NR == FNR { mine[$0]; next } $1 in mine' "$tmp/installed" "$tmp/versions")
  printf '%s' "${apps:+$apps$'\n'}" > "$tmp/apps"
}

# --- Pull what the other machine pushed -----------------------------------------
repo_git() { git -c safe.directory="$flake" -C "$flake" "$@"; }
pull_first() {
  local state count lock_date='' answer=''
  [ -t 1 ] && printf '%sChecking GitHub…%s' "$dim" "$reset"
  state=$(nixgit state)
  [ -t 1 ] && printf '\r\e[K'
  case $state in
    offline) echo "${dim}Offline, so GitHub wasn't checked for new commits${reset}"; return 0 ;;
    behind) ;;
    *) return 0 ;;
  esac
  nixgit fetch || return 0
  if repo_git merge-base --is-ancestor origin/main HEAD; then return 0; fi
  count=$(repo_git rev-list --count HEAD..origin/main)
  echo "${bold}GitHub has $count commit(s) this machine doesn't${reset}"
  repo_git log --format='  %s' HEAD..origin/main | head -n 10
  if [ "$count" -gt 10 ]; then echo "  ${dim}and $((count - 10)) more${reset}"; fi
  if [ "$update" = 1 ] && ! repo_git diff --quiet HEAD...origin/main -- flake.lock; then
    lock_date=$(repo_git show origin/main:flake.lock | jq -r '[.nodes[].locked.lastModified // 0] | max | strftime("%Y-%m-%d")')
  fi

  if [ "$yes" = 1 ]; then
    answer=pull
  elif [ ! -t 0 ]; then
    echo "Not pulled: run rebuild in a terminal to be asked, or with --yes"
    return 0
  else
    trap cancelled INT
    if [ -n "$lock_date" ]; then
      echo "They include an update of the flake inputs, up to $lock_date"
      echo "  ${bold}u${reset}  Pull, and install that update"
      echo "  ${bold}n${reset}  Pull, then look for newer updates"
      echo "  ${bold}s${reset}  Don't pull, update from here"
      read -rp "Choice? [U/n/s] " answer || cancelled
      case $answer in ""|[uU]*) answer=use ;; [nN]*) answer=pull ;; [sS]*) answer=skip ;; *) cancelled ;; esac
    else
      read -rp "Pull them first? [Y/n] " answer || cancelled
      case $answer in ""|[yY]*) answer=pull ;; *) answer=skip ;; esac
    fi
    trap 'interrupted=1' INT
  fi
  if [ "$answer" = skip ]; then
    echo "${dim}Not pulled${reset}"
    return 0
  fi
  if ! nixgit sync; then
    echo "Nothing was built. To build without pulling, run rebuild again and don't pull."
    exit 1
  fi
  echo "${green}✓ Pulled${reset}"
  if [ "$answer" = use ]; then
    update=0
    echo "Installing the update from GitHub"
  fi
}
if [ "$undo" = 0 ] && [ "$git_check" = 1 ]; then pull_first; fi

if [ "$update" = 1 ]; then
  tmp=$(mktemp -d)
  SECONDS=0
  start_progress
  # In a condition, "set -e" is off, so preview_update checks its own errors
  if [ "$verbose" = 1 ]; then
    preview_update 2>&1 | tee -i "$log" && ok=1 || ok=0
  else
    preview_update > "$log" 2>&1 && ok=1 || ok=0
  fi
  stop_progress
  [ "$interrupted" = 1 ] && cancelled
  if [ "$ok" = 0 ]; then
    echo "${red}${bold}✗ The update doesn't work${reset}, nothing was changed"
    show_error
    exit 1
  fi

  if [ ! -s "$tmp/inputs" ]; then
    echo "Inputs are already up to date"
  else
    new_lock="$tmp/nixos/flake.lock"
    echo "${bold}Inputs${reset}"
    column -t < "$tmp/inputs" | sed 's/^/  /'
    others=$(($(wc -l < "$tmp/versions") - $(wc -l < "$tmp/apps")))
    if [ -s "$tmp/versions" ]; then
      echo "${bold}Packages${reset}"
      sed -E 's/^([^ ]+) /\1\t/' "$tmp/apps" | column -t -s $'\t' | sed 's/^/  /'
      [ "$others" -gt 0 ] && echo "  ${dim}and $others libraries and other packages: rebuild preview${reset}"
      cp "$tmp/versions" "$logs/last.preview"
    else
      echo "No package version numbers change"
    fi
    grep -E '^(this|these) .*will be (built|fetched)' "$log" | sed -E "s/^(this|these) /  /; s/:\$//; s/^/${dim}/; s/\$/${reset}/" || true

    if [ "$yes" = 0 ]; then
      if [ ! -t 0 ]; then echo "Run with --yes to install these without asking"; exit 1; fi
      announce info "Update ready" "Waiting for you to confirm" system_update_alt
      answer=''
      trap cancelled INT
      read -rp "Install? [Y/n] " answer || cancelled
      case $answer in ""|[yY]*) ;; *) cancelled ;; esac
    fi
  fi
fi

# Ask for the password now, so nothing interrupts the build
trap 'interrupted=1' INT
sudo -v
interrupted=0
before=$(readlink -f "$profile")
SECONDS=0
echo "@@ Starting" >> "$log"

root=(sudo -n "${BASH_SOURCE[0]}" __root "$new_lock" "${command[@]}")
status=0
if [ "$verbose" = 1 ]; then
  "${root[@]}" < /dev/null 2>&1 | tee -i -a "$log" || status=$?
else
  start_progress
  "${root[@]}" < /dev/null >> "$log" 2>&1 || status=$?
fi
stop_progress
after=$(readlink -f "$profile")

if grep -q '^@@ flake.lock restored' "$log"; then restored=1; else restored=0; fi

if [ "$interrupted" = 1 ]; then
  echo "${yellow}Cancelled${reset} after $(elapsed)"
  [ "$before" != "$after" ] && echo "The new system was already installed, run rebuild to finish switching"
  [ "$restored" = 1 ] && echo "flake.lock was put back"
  exit 130
fi

if [ "$status" != 0 ]; then
  if [ "$before" != "$after" ]; then
    echo "${yellow}${bold}! The new system is installed, but something failed while switching${reset}"
  else
    echo "${red}${bold}✗ Failed after $(elapsed)${reset}, your system wasn't changed"
  fi
  [ "$restored" = 1 ] && echo "  flake.lock was put back"
  show_error
  announce error "Rebuild failed" "Run 'rebuild log' for details" error
  exit "$status"
fi

echo "${green}${bold}✓ Done${reset} in $(elapsed)"
if [ "$before" = "$after" ]; then
  echo "  No changes"
else
  nix store diff-closures "$before" "$after" 2> /dev/null | plain > "$logs/last.diff" || true
  # Only real version changes: "name: 1.0 → 1.1, +2 MiB"
  changes=$(grep -E '^[^:]+: [^∅ε]*[0-9][^∅ε]* → [^∅ε]*[0-9]' "$logs/last.diff" | sed -E 's/, [-+]?[0-9.]+ [KMGT]?i?B$//' || true)
  if [ -n "$changes" ]; then
    total=$(wc -l <<< "$changes")
    head -n 10 <<< "$changes" | sed 's/^/  /'
    [ "$total" -gt 10 ] && echo "  ${dim}and $((total - 10)) more: rebuild diff${reset}"
  fi
fi

warnings=$(grep -E '^evaluation warning:' "$log" | sort -u | wc -l || true)
[ "$warnings" -gt 0 ] && echo "  ${yellow}$warnings warning(s)${reset}${dim}: rebuild log${reset}"

# Share a new flake.lock right away, so the other machine gets the same versions
if [ -n "$new_lock" ] && [ "$restored" = 0 ] && [ "$git_check" = 1 ]; then
  echo "${bold}Pushing the new flake.lock${reset}"
  nixgit push-lock "flake: update inputs" "$(cat "$tmp/inputs")" | sed 's/^/  /' || true
fi
nixgit pending || true

new=$after
[ -n "$special" ] && [ -e "$after/specialisation/$special" ] && new="$after/specialisation/$special"
if [ "$(readlink -f "$new/kernel")" != "$(readlink -f /run/booted-system/kernel)" ]; then
  echo "  ${yellow}Restart to use the new kernel${reset}"
fi
announce success "Rebuild finished" "Took $(elapsed)" check
