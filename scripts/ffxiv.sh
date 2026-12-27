# Opens XIVLauncher, or with --play logs in and starts Final Fantasy XIV directly.
# Before that, it installs or updates ReShade with ffxiv-reshade, in a terminal.

xl=$HOME/.xlcore
game=$xl/ffxiv/game
state=${XDG_STATE_HOME:-$HOME/.local/state}/ffxiv
data=${XDG_DATA_HOME:-$HOME/.local/share}/ffxiv-reshade

usage() {
  echo "Usage: ffxiv           open XIVLauncher"
  echo "       ffxiv --play    log in with the saved account and start the game"
}
say() {
  echo "$1"
  notify-send -a "Final Fantasy XIV" -i xivlauncher "Final Fantasy XIV" "$1" 2>/dev/null || true
}

play=false
case "${1:-}" in
  "") ;;
  --play) play=true ;;
  -h | --help) usage; exit ;;
  *) usage >&2; exit 1 ;;
esac

setting() { sed -n "s/^$1=//p" "$xl/launcher.ini" 2>/dev/null | tr -d '\r' | head -n1; }

running() { pgrep -f 'ffxiv_dx11\.exe' >/dev/null; }

# XIVLauncher leaves the 2012 version there until the first download is done
downloaded() {
  [ -e "$game/ffxiv_dx11.exe" ] && [ -s "$game/ffxivgame.ver" ] \
    && ! grep -q '^2012\.01\.01' "$game/ffxivgame.ver"
}

# Is there a password for the account XIVLauncher would use? The password itself is in
# the keyring. If it's missing there, XIVLauncher stops at its menu on its own
login_saved() {
  jq -e --arg id "$(setting CurrentAccountId)" '
    (if length > 1
     then map(select("\(.UserName)-\(if .UseOtp then "True" else "False" end)-\(if .UseSteamServiceAccount then "True" else "False" end)" == $id))
     else . end)
    | .[0] | .SavePassword and (.UserName // "") != ""' "$xl/accounts.json" >/dev/null 2>&1
}

# Prints what ffxiv-reshade has to do: "install", "update" or nothing
reshade_needs() {
  local dll=$game/d3d11.dll installed latest
  [ ! -e "$data/removed" ] || return 0 # Turned off with ffxiv-reshade --remove
  if [ ! -e "$dll" ]; then echo install; return 0; fi
  grep -qaF "ReShade" "$dll" || return 0 # Something else, which ffxiv-reshade won't replace
  if [ ! -e "$game/d3dcompiler_47.dll" ] || [ ! -d "$game/reshade-shaders/Shaders" ]; then
    echo install
    return 0
  fi

  # Look for a new version once a day
  if [ -n "$(find "$state/reshade-checked" -mmin -1440 2>/dev/null)" ]; then return 0; fi
  latest=$(curl -fsSL -m 5 https://reshade.me 2>/dev/null \
    | sed -nE 's/.*ReShade_Setup_([0-9.]+)_Addon\.exe.*/\1/p' | sort -uV | tail -n1) || true
  [ -n "$latest" ] || return 0
  mkdir -p "$state"
  touch "$state/reshade-checked"
  installed=$(strings -el "$dll" | grep -xA1 ProductVersion | tail -n1) || true
  [ -n "$installed" ] || return 0
  if [ "$installed" != "$latest" ] \
    && [ "$(printf '%s\n' "$installed" "$latest" | sort -V | tail -n1)" = "$latest" ]; then
    echo update
  fi
}

# Shows ffxiv-reshade in a terminal. If it fails, the game still starts
run_reshade() {
  local command=(ffxiv-reshade)
  [ "$1" != update ] || command+=(--update)
  if [ -t 1 ]; then
    "${command[@]}" || echo "ReShade failed, starting without it"
    return 0
  fi
  # shellcheck disable=SC2016
  kitty --title "ReShade for Final Fantasy XIV" bash -c '
    echo "ReShade needs an $1"; shift; echo
    if "$@"; then sleep 3; else
      echo; read -rp "That failed. Press Enter to continue anyway "
    fi' _ "$1" "${command[@]}" || true
}

if running; then
  if $play; then say "The game is already running"; exit; fi
elif downloaded; then
  needs=$(reshade_needs)
  [ -z "$needs" ] || run_reshade "$needs"
fi

if $play && ! downloaded; then
  say "The game isn't downloaded yet. Log in to install it"
  play=false
elif $play && ! login_saved; then
  say "No saved login. Log in with \"Save password\" on"
  play=false
fi

$play || exec XIVLauncher.Core

# XIVLauncher saves this setting when it logs in. Put yours back when it closes, so
# opening it normally still stops at the menu
autologin=$(setting IsAutologin)
restore() {
  [ ! -e "$xl/launcher.ini" ] || sed -i "s/^IsAutologin=.*/IsAutologin=${autologin:-false}/" "$xl/launcher.ini"
}
trap restore EXIT
trap 'exit 130' INT TERM HUP
XIVLauncher.Core IsAutologin=true
