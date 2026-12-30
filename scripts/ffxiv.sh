# Opens XIVLauncher, or with --play logs in and starts Final Fantasy XIV directly.
# Before that, it installs or updates ReShade with ffxiv-reshade and sets up or repairs
# Proton with ffxiv-proton, each in a terminal when needed, and opens Steam if the account
# needs it. The first time Steam is open, it also adds the game to Steam's library,
# with the cover art of Steam's own version.

cd "$HOME" # Steam's sandbox can't start from some folders, like /etc/nixos

xl=$HOME/.xlcore
game=$xl/ffxiv/game
state=${XDG_STATE_HOME:-$HOME/.local/state}/ffxiv
data=${XDG_DATA_HOME:-$HOME/.local/share}/ffxiv-reshade

usage() {
  echo "Usage: ffxiv                   open XIVLauncher"
  echo "       ffxiv --play            log in with the saved account and start the game"
  echo "       ffxiv --add-to-steam    put the game and its cover art in Steam's library again"
}
say() {
  echo "$1"
  notify-send -a "Final Fantasy XIV" -i xivlauncher "Final Fantasy XIV" "$1" 2>/dev/null || true
}

play=false
case "${1:-}" in
  "") ;;
  --play) play=true ;;
  --add-to-steam) ;;
  --wait-for-steam) ;; # Used by start_steam below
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

# The saved account XIVLauncher would use, as JSON
account() {
  jq -e --arg id "$(setting CurrentAccountId)" '
    def yes: if . then "True" else "False" end;
    (if length > 1
     then map(select("\(.UserName)-\(.UseOtp | yes)-\(.UseSteamServiceAccount | yes)" == $id))
     else . end)
    | .[0] // empty' "$xl/accounts.json" 2>/dev/null
}

# Is its password saved? The password itself is in the keyring. If it's missing there,
# XIVLauncher stops at its menu on its own
login_saved() { account | jq -e '.SavePassword and (.UserName // "") != ""' >/dev/null; }

# Is "Steam service account" checked for it?
uses_steam() { account | jq -e '.UseSteamServiceAccount' >/dev/null; }

steam_log=$HOME/.steam/steam/logs/connection_log.txt
steam_log_size() { stat -Lc %s "$steam_log" 2>/dev/null || echo 0; }

# Is Steam open and logged in? Only looks at what it logged after the first $1 bytes
steam_ready() {
  local from=$1 last
  pgrep -x steam >/dev/null || return 1
  [ "$(steam_log_size)" -ge "$from" ] || from=0 # Steam started a new log
  last=$(tail -c "+$((from + 1))" "$steam_log" 2>/dev/null \
    | grep -aoE '^\[[^]]+\] \[(Logged|Logging|Connect)[A-Za-z]* ?[A-Za-z]*,' | tail -n1) || true
  [[ $last == *"[Logged On,"* ]]
}

# Waits for Steam, with a spinner. Gives up after two minutes
wait_for_steam() {
  local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏' i=0
  printf '\e[?25l\n'
  while ! steam_ready "$1"; do
    if [ "$SECONDS" -ge 120 ]; then printf '\e[?25h\n'; return 1; fi
    printf '\r\e[K   %s  Launching Steam...' "${frames:i++%10:1}"
    sleep 0.2
  done
  printf '\r\e[K   ✓  Steam is ready\e[?25h\n'
  sleep 0.5
}

# Opens Steam in the background if it isn't, and shows a small window until it's logged in.
# hypr/hyprland/rules.lua makes that window float
start_steam() {
  local from=0
  ! steam_ready 0 || return 0
  if ! pgrep -x steam >/dev/null; then
    from=$(steam_log_size) # What's there is from the last time it was open
    setsid -f steam -silent >/dev/null 2>&1 </dev/null
  fi
  if [ -t 1 ]; then
    wait_for_steam "$from" || true
  else
    kitty --class ffxiv-steam --title "Launching Steam" -o confirm_os_window_close=0 \
      "$0" --wait-for-steam "$from" >/dev/null 2>&1 || true
  fi
  steam_ready "$from"
}

# Is the game in Steam's library, for any account on this machine?
in_steam() { grep -qaF '"ffxiv"' "$HOME"/.steam/steam/userdata/*/config/shortcuts.vdf 2>/dev/null; }

# Adds the "Final Fantasy XIV" desktop entry (ffxiv --play) to Steam, which has to be open.
# Steam only accepts this link if that file in /tmp exists, and deletes it afterwards
add_to_steam() {
  if ! in_steam; then
    touch /tmp/addnonsteamgamefile
    timeout 30 steam "steam://addnonsteamgame/$(jq -rn --arg path "$(readlink -f "$DESKTOP_ENTRY")" '$path | @uri')" \
      >/dev/null 2>&1 </dev/null || true
    for _ in {1..20}; do
      ! in_steam || break
      sleep 0.5
    done
    in_steam || return 1
  fi
  mkdir -p "$state"
  touch "$state/steam-added" # So it isn't added again if you remove it
}

# Prints the ID Steam gave the game in the shortcuts.vdf $1. It's the 4 bytes after
# "appid", lowest first, and the name and command come right after it
steam_id() {
  local hex
  hex=$(od -An -v -tx1 "$1" | tr -d ' \n' \
    | grep -oP '02617070696400\K[0-9a-f]{8}(?=014170704e616d6500(?:(?!00)..)*0001457865002266667869762200)' | head -n1) || true
  [ -z "$hex" ] || echo "$((16#${hex:6:2}${hex:4:2}${hex:2:2}${hex:0:2}))"
}

# Gives the game in Steam the art of Steam's own Final Fantasy XIV (39210). Art that's
# already there, such as your own, is kept
add_art() {
  local vdf id grid slot tmp failed=0
  for vdf in "$HOME"/.steam/steam/userdata/*/config/shortcuts.vdf; do
    [ -e "$vdf" ] || continue
    id=$(steam_id "$vdf")
    [ -n "$id" ] || continue
    grid=${vdf%/*}/grid
    mkdir -p "$grid"
    # Cover, wide cover, background and logo: Steam's name for it, then the file there
    for slot in p.jpg:library_600x900_2x.jpg .jpg:library_header_2x.jpg \
      _hero.jpg:library_hero_2x.jpg _logo.png:logo_2x.png; do
      if compgen -G "$grid/$id${slot%%.*}.*" >/dev/null; then continue; fi
      tmp=$(mktemp "$grid/.ffxiv.XXXXXX")
      if curl -fsSL -m 30 -o "$tmp" \
        "https://shared.steamstatic.com/store_item_assets/steam/apps/39210/${slot#*:}" 2>/dev/null; then
        chmod 644 "$tmp"
        mv "$tmp" "$grid/$id${slot%%:*}"
      else
        rm -f "$tmp"
        failed=1
      fi
    done
  done
  [ "$failed" = 0 ] || return 1
  mkdir -p "$state"
  touch "$state/steam-art" # So it doesn't come back if you remove it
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

# Shows ffxiv-proton in a terminal, with what it has to fix. If it fails, the game still starts
run_proton() {
  if [ -t 1 ]; then
    echo "Proton: $1"
    ffxiv-proton || echo "Proton setup failed, starting anyway"
    return 0
  fi
  # shellcheck disable=SC2016
  kitty --title "Proton for Final Fantasy XIV" bash -c '
    echo "Proton: $1"; echo
    if ffxiv-proton; then sleep 3; else
      echo; read -rp "That failed. Press Enter to continue anyway "
    fi' _ "$1" || true
}

if [ "${1:-}" = --wait-for-steam ]; then wait_for_steam "$2"; exit; fi

if [ "${1:-}" = --add-to-steam ]; then
  if ! start_steam || ! add_to_steam; then say "Couldn't add the game to Steam"; exit 1; fi
  if ! add_art; then say "The game is in Steam's library, but its cover art didn't download"; exit 1; fi
  say "The game is in Steam's library"
  exit
fi

if running; then
  if $play; then say "The game is already running"; exit; fi
elif downloaded; then
  needs=$(reshade_needs)
  [ -z "$needs" ] || run_reshade "$needs"
  needs=$(ffxiv-proton --check)
  [ -z "$needs" ] || run_proton "$needs"
fi

if $play && ! downloaded; then
  say "The game isn't downloaded yet. Log in to install it"
  play=false
elif $play && ! login_saved; then
  say "No saved login. Log in with \"Save password\" on"
  play=false
fi

if ! running && uses_steam && ! start_steam; then
  say "Steam did not log in. Opening XIVLauncher's menu instead"
  play=false
fi

# In the background, so the game doesn't wait for it
{
  if [ ! -e "$state/steam-added" ] && steam_ready 0; then add_to_steam || true; fi
  if [ ! -e "$state/steam-art" ] && in_steam; then add_art || true; fi
} &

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
