# Run as root by systemd.services.polkit-asker (system/desktop.nix).
# Watches polkitd ask the password prompt for authentication, and writes who is
# asking to /run/polkit-asker/asker, a line each: the time, the asking pid, the
# prompt's message, the app (the first process up from the pid that isn't a
# shell or a wrapper, "claude" for Claude's run0 calls) and run0's --description.
# Read by Caelestia's polkit prompt (modules/caelestia-polkit.patch) and
# dots/hypr/hyprland/polkit.lua.
set -uo pipefail

out=$RUNTIME_DIRECTORY/asker

# Processes that only pass the request on, so the app is further up
skip=" run0 pkexec sudo doas env bash sh dash zsh fish nu timeout nohup setsid xargs script systemd-run rebuild nixgit npush "
# Where to stop: the session itself, not an app
stop=" Hyprland start-hyprland systemd sddm sddm-helper "

# "/nix/store/...-foo/bin/.foo-wrapped" -> "foo"
clean() {
  local name=${1##*/}
  name=${name#.}
  printf '%s' "${name%-wrapped}"
}

# The app and run0's description for a pid, a line each
describe() {
  local pid=$1 app="" desc="" unit="" seen="" name stat i j arg
  local -a args
  for ((i = 0; i < 32; i++)); do
    [[ $pid =~ ^[0-9]+$ ]] && ((pid > 1)) || break
    mapfile -d '' -t args <"/proc/$pid/cmdline" 2>/dev/null || break
    ((${#args[@]})) && [[ -n ${args[0]} ]] || break
    name=$(clean "${args[0]}")
    # For a script, name the script, not node or python
    if [[ $name =~ ^(node|bun|deno|perl|ruby|python[0-9.]*)$ && -n ${args[1]:-} && ${args[1]} != -* ]]; then
      name=$(clean "${args[1]}")
      name=${name%.*}
    fi
    [[ $stop == *" $name "* ]] && break
    if [[ ($name == run0 || $name == pkexec) && -z $seen ]]; then
      seen=1
      # run0's own options come before the command
      for ((j = 1; j < ${#args[@]}; j++)); do
        arg=${args[j]}
        case $arg in
          --description=*) desc=${arg#*=} ;;
          --unit=*) unit=${arg#*=} ;;
          --description) desc=${args[j + 1]:-}; ((j++)) ;;
          --unit) unit=${args[j + 1]:-}; ((j++)) ;;
          -*) ;;
          *) break ;;
        esac
      done
    fi
    if [[ $skip != *" $name "* ]]; then
      app=$name
      break
    fi
    stat=$(<"/proc/$pid/stat") || break
    # The name in brackets can hold spaces, so read after its closing bracket
    read -r _ pid _ <<<"${stat##*) }"
  done
  [[ $unit == claude-* ]] && app=claude
  desc=${desc//$'\n'/ }
  printf '%s\n%s\n' "$app" "$desc"
}

busctl --system monitor --json=short \
  --match "type='method_call',interface='org.freedesktop.PolicyKit1.AuthenticationAgent',member='BeginAuthentication'" |
  jq --unbuffered -R -r 'fromjson? | .payload.data? // empty
    | [(.[3]["polkit.subject-pid"] // "0"), (.[1] // "" | gsub("[\n\t]"; " "))] | @tsv' |
  while IFS=$'\t' read -r pid message; do
    {
      date +%s
      printf '%s\n%s\n' "$pid" "$message"
      describe "$pid"
    } >"$out.new"
    mv "$out.new" "$out"
  done
