# Records games with gpu-screen-recorder: the last minutes (replay) and normal
# recordings. Each runs as its own systemd user unit, so restarting Caelestia
# doesn't stop them. Caelestia's overlay (modules/caelestia-recorder.patch) and
# the shortcuts in dots/hypr/hyprland/keybinds.lua call this. Packaged in
# home/recorder.nix.
defaults="${XDG_CONFIG_HOME:-$HOME/.config}/game-recorder/defaults.json"
state="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/recorder.json" # Changed in the overlay
run="$XDG_RUNTIME_DIR/game-recorder"
mkdir -p "$run" "$(dirname "$state")"

usage() {
  cat <<'USAGE'
game-recorder replay start|stop|toggle
game-recorder replay save [seconds]              All of it if no number is given
game-recorder record toggle [screen|region|window]
game-recorder record stop|pause                  Pause again to go on
game-recorder set <setting> <value>              Same settings as the overlay
game-recorder games on|off                       Told by Hyprland (gameworkspace.lua)
game-recorder overlay open|closed                Told by Caelestia
game-recorder status
USAGE
}

toast() { # type title text icon
  caelestia shell ipc toaster "$1" "$2" "$3" "$4" > /dev/null 2>&1 \
    || notify-send -a "Game recorder" "$2" "$3" || true
}

settings() {
  local files=()
  for f in "$defaults" "$state"; do
    if jq -e 'type == "object"' "$f" > /dev/null 2>&1; then files+=("$f"); fi
  done
  if [ ${#files[@]} = 0 ]; then echo '{}'; else jq -cs 'add' "${files[@]}"; fi
}

get() { settings | jq -r --arg k "$1" --arg d "$2" 'if has($k) then .[$k] else $d end'; }

unit() { echo "game-recorder-$1.service"; }
active() { systemctl --user -q is-active "$(unit "$1")"; }
now() { date +%s; }

length() { # seconds, in words
  if [ "$1" -lt 60 ]; then echo "$1 seconds"
  elif [ "$1" -lt 120 ]; then echo "1 minute"
  else echo "$(($1 / 60)) minutes"; fi
}

# What Caelestia shows. Settings are included, so it only reads one file
write_status() {
  local replay=null record=null
  if active replay && [ -f "$run/replay.json" ]; then replay=$(cat "$run/replay.json"); fi
  if active record && [ -f "$run/record.json" ]; then record=$(cat "$run/record.json"); fi
  local status
  status=$(jq -cn --argjson replay "$replay" --argjson record "$record" --argjson settings "$(settings)" \
    '{replay: $replay, record: $record, settings: $settings}')
  printf '%s\n' "$status" > "$run/status.json"
}

# The monitor with the game, or else the focused one
monitor() {
  local name=''
  if [ "${1:-}" = game ]; then
    name=$(hyprctl workspaces -j | jq -r 'first(.[] | select(.name == "games" and .windows > 0) | .monitor) // empty')
  fi
  [ -n "$name" ] || name=$(hyprctl monitors -j | jq -r 'first(.[] | select(.focused) | .name) // empty')
  echo "$name"
}

audio() { if [ "$(get mic false)" = true ]; then echo "default_output|default_input"; else echo default_output; fi; }

# Starts gpu-screen-recorder as a unit, and waits until it's ready
start() { # replay|record seconds-to-wait options...
  local kind=$1 wait=$2; shift 2
  rm -f "$run/$kind.sock" "$run/$kind.stopping"
  systemd-run --user --quiet --collect --unit="$(unit "$kind")" \
    --description="Game recorder ($kind)" \
    -p KillSignal=SIGINT -p KillMode=mixed -p TimeoutStopSec=30 \
    -p PartOf=graphical-session.target \
    -p "ExecStopPost=$(readlink -f "$0") _stopped $kind" \
    --setenv=PATH="$PATH" --setenv=MANGOHUD=0 \
    -- gpu-screen-recorder "$@" -v no -ipc "$run/$kind.sock" || return 1
  local i
  for ((i = 0; i < wait * 5; i++)); do
    if gsr-cli -ipc "$run/$kind.sock" status > /dev/null 2>&1; then return 0; fi
    active "$kind" || return 1
    sleep 0.2
  done
  systemctl --user stop "$(unit "$kind")" || true
  return 1
}

why() { # The last thing the recorder said
  journalctl --user -u "$(unit "$1")" -n 20 -o cat --no-pager 2> /dev/null \
    | grep -i 'error' | tail -n 1 | sed 's/^gsr error: //' | cut -c1-120 || true
}

replay_start() {
  if active replay; then return; fi
  local dir seconds storage mon
  dir=$(get replayDir "$HOME/Videos")
  seconds=$(get replaySeconds 60)
  storage=$(get replayStorage ram)
  # Such as the hard drive not being mounted. Don't fill the RAM or SSD instead
  if ! mkdir -p "$dir" 2> /dev/null || [ ! -w "$dir" ]; then
    dir="$HOME/Videos"; storage=ram
    if [ "$seconds" -gt 60 ]; then seconds=60; fi
    mkdir -p "$dir"
    toast warn "Replay folder not available" "Keeping $(length "$seconds") in RAM instead" folder_off
  fi
  mon=$(monitor game)
  jq -cn --argjson since "$(now)" --argjson seconds "$seconds" --arg storage "$storage" \
    '{since: $since, seconds: $seconds, storage: $storage}' > "$run/replay.json"
  if start replay 10 -w "$mon" -c mp4 -f "$(get fps 60)" -bm cbr -q "$(get replayKbps 40000)" \
    -a "$(audio)" -r "$seconds" -replay-storage "$storage" -o "$dir"; then
    write_status
    toast info "Replay on" "Keeping the last $(length "$seconds")" replay
  else
    write_status
    toast error "Replay didn't start" "$(why replay)" error
    return 1
  fi
}

stop_unit() {
  touch "$run/$1.stopping"
  systemctl --user stop "$(unit "$1")" 2> /dev/null || true
}

replay_stop() {
  rm -f "$run/auto"
  if ! active replay; then return; fi
  stop_unit replay
  write_status
  toast info "Replay off" "" replay
}

replay_save() {
  if ! active replay; then
    toast warn "Replay is off" "Nothing to save" replay
    return 1
  fi
  local kept elapsed seconds file
  kept=$(jq -r .seconds "$run/replay.json")
  elapsed=$(($(now) - $(jq -r .since "$run/replay.json")))
  if [ "$elapsed" -lt "$kept" ]; then kept=$elapsed; fi
  seconds=${1:-$kept}
  local args=(save-replay)
  if [ "$seconds" -lt "$kept" ]; then args+=("$seconds"); else seconds=$kept; fi
  if file=$(gsr-cli -ipc "$run/replay.sock" "${args[@]}" 2>&1); then
    toast success "Replay saved" "Last $(length "$seconds"), $(basename "$file")" movie
  else
    toast error "Replay not saved" "$file" error
    return 1
  fi
}

record_start() {
  local target=$1 dir file capture wait=10 quality
  dir=$(get recordDir "$HOME/Videos")
  mkdir -p "$dir"
  file="$dir/Recording_$(date +%F_%H-%M-%S).mp4"
  case $target in
    screen) capture=(-w "$(monitor)") ;;
    region)
      local region
      region=$(slurp -f '%wx%h+%x+%y') || return 0 # Cancelled
      capture=(-w region -region "$region") ;;
    window) capture=(-w portal); wait=120 ;; # Time to choose the window
    *) usage; return 2 ;;
  esac
  quality=$(get recordQuality very_high)
  jq -cn --argjson since "$(now)" --arg target "$target" --arg file "$file" \
    '{since: $since, target: $target, file: $file, pausedAt: null}' > "$run/record.json"
  if start record "$wait" "${capture[@]}" -c mp4 -f "$(get fps 60)" -q "$quality" -a "$(audio)" -o "$file"; then
    if [ "$target" = window ]; then # It started once the window was chosen
      record_json --argjson t "$(now)" '.since = $t'
    fi
    write_status
    toast info "Recording" "" screen_record
  else
    write_status
    local reason; reason=$(why record)
    if [ "$target" = window ] && [ -z "$reason" ]; then return 0; fi # Cancelled
    toast error "Recording didn't start" "$reason" error
    return 1
  fi
}

record_json() { # jq options and filter
  local new
  new=$(jq -c "$@" "$run/record.json")
  printf '%s\n' "$new" > "$run/record.json"
}

record_stop() {
  if ! active record; then return; fi
  local file
  touch "$run/record.stopping"
  if file=$(gsr-cli -ipc "$run/record.sock" stop 2> /dev/null) && [ -n "$file" ]; then
    toast success "Recording saved" "$(basename "$file")" movie
  else
    file=$(jq -r .file "$run/record.json")
    stop_unit record
    if [ -s "$file" ]; then
      toast success "Recording saved" "$(basename "$file")" movie
    else
      toast error "Recording not saved" "$(why record)" error
    fi
  fi
  # It exits by itself a moment after saving
  for _ in $(seq 25); do active record || break; sleep 0.2; done
  write_status
}

record_pause() {
  if ! active record; then
    toast warn "Not recording" "" screen_record
    return 1
  fi
  if [ "$(jq -r .pausedAt "$run/record.json")" = null ]; then
    gsr-cli -ipc "$run/record.sock" set-paused true
    record_json --argjson t "$(now)" '.pausedAt = $t'
    toast info "Recording paused" "" pause
  else
    gsr-cli -ipc "$run/record.sock" set-paused false
    # Moves the start forward, so the time shown leaves the pause out
    record_json --argjson t "$(now)" '.since += ($t - .pausedAt) | .pausedAt = null'
    toast info "Recording again" "" screen_record
  fi
  write_status
}

set_setting() {
  local key=$1 value=$2 restart=0
  case $key in
    replaySeconds|replayKbps|fps) [[ $value =~ ^[1-9][0-9]*$ ]]; restart=1 ;;
    replayStorage) [[ $value =~ ^(ram|disk)$ ]]; restart=1 ;;
    mic) [[ $value =~ ^(true|false)$ ]]; restart=1 ;;
    autoReplay) [[ $value =~ ^(true|false)$ ]] ;;
    recordQuality) [[ $value =~ ^(medium|high|very_high|ultra)$ ]] ;;
    *) echo "Unknown setting: $key" >&2; return 2 ;;
  esac
  if [ "$(get "$key" '')" = "$value" ]; then return; fi
  local new old='{}'
  if [ -s "$state" ]; then old=$(cat "$state"); fi
  case $key in
    replayStorage|recordQuality) new=$(jq --arg k "$key" --arg v "$value" '.[$k] = $v' <<< "$old") ;;
    *) new=$(jq --arg k "$key" --argjson v "$value" '.[$k] = $v' <<< "$old") ;;
  esac
  printf '%s\n' "$new" > "$state"
  # A running replay only takes new settings by starting again
  if [ "$restart" = 1 ] && active replay; then
    stop_unit replay
    replay_start
  fi
  write_status
}

# The games workspace got its first window, or lost its last one. Hyprland says
# so again after reloading its config, so this remembers it
games() {
  if [ "$1" = on ]; then
    if [ -e "$run/games" ]; then return; fi
    touch "$run/games"
    if [ "$(get autoReplay true)" = true ] && ! active replay; then
      touch "$run/auto"
      replay_start || rm -f "$run/auto"
    fi
  else
    rm -f "$run/games"
    # Only if it was started here, and not by hand
    if [ -e "$run/auto" ]; then replay_stop; fi
  fi
}

# From the unit, whenever it ends
stopped() {
  if [ ! -e "$run/$1.stopping" ] && [ "${SERVICE_RESULT:-success}" != success ] && [ -S "$run/$1.sock" ]; then
    toast error "The $1 stopped" "$(why "$1")" error
  fi
  rm -f "$run/$1.stopping" "$run/$1.sock" "$run/$1.json"
  # The unit still counts as active here, but its file is gone
  write_status
}

case "${1:-} ${2:-}" in
  "_stopped "*) stopped "$2"; exit ;;
  # scripts/controller-home.py looks at this file
  "overlay open") touch "$run/overlay"; exit ;;
  "overlay closed") rm -f "$run/overlay"; write_status; exit ;;
  "status "*) write_status; cat "$run/status.json"; exit ;;
  "replay save") replay_save "${3:-}"; exit ;;
esac

# One change at a time
exec 9> "$run/lock"
flock -w 130 9
case "${1:-} ${2:-}" in
  "replay start") rm -f "$run/auto"; replay_start ;;
  "replay stop") replay_stop ;;
  "replay toggle") if active replay; then replay_stop; else replay_start; fi ;;
  "record toggle") if active record; then record_stop; else record_start "${3:-screen}"; fi ;;
  "record stop") record_stop ;;
  "record pause") record_pause ;;
  "games on"|"games off") games "$2" ;;
  "set "*) if [ $# = 3 ]; then set_setting "$2" "$3"; else usage; exit 2; fi ;;
  *) usage; exit 2 ;;
esac
