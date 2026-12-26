HEROIC_CLASS="com.heroicgameslauncher.hgl"

dispatch() { hyprctl dispatch "hl.dsp.$1"; }
ws_windows() { hyprctl -j workspaces | jq -r --arg n "$1" '[.[] | select(.name == $n) | .windows][0] // 0'; }
find_heroic() { hyprctl -j clients | jq -c --arg c "$HEROIC_CLASS" '[.[] | select(.initialClass == $c)][0] // empty'; }

# Focus Heroic, pull it onto the heroic workspace, and fullscreen it
show_heroic() {
  read -r addr ws fs < <(jq -r '[.address, .workspace.name, .fullscreen] | @tsv' <<<"$1")
  dispatch "focus({ window = 'address:$addr' })"
  [ "$ws" = heroic ] || dispatch 'window.move({ workspace = "name:heroic", follow = true })'
  [ "$fs" = 2 ] || dispatch 'window.fullscreen({ mode = "fullscreen" })'
}

# Special workspace open above games: close it, like Super+G does
special=$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .specialWorkspace.name // ""')
if [ -n "$special" ] && [ "$(hyprctl -j activeworkspace | jq -r .name)" = games ]; then
  dispatch "workspace.toggle_special('${special#special:}')"
  exit 0
fi

# Focus is on the other monitor and the main one is showing heroic or games
focused=$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name')
main=$(hyprctl -j workspaces | jq -r '.[] | select(.name == "games") | .monitor')
main_ws=$(hyprctl -j monitors | jq -r --arg m "$main" '.[] | select(.name == $m) | .activeWorkspace.name')
if [ -n "$main" ] && [ "$focused" != "$main" ] && [[ $main_ws == heroic || $main_ws == games ]]; then
  dispatch "focus({ workspace = 'name:$main_ws' })"
  exit 0
fi

# On heroic: go to games, or say so if it's empty
if [ "$(hyprctl -j activeworkspace | jq -r .name)" = heroic ]; then
  if [ "$(ws_windows games)" -gt 0 ]; then
    dispatch "focus({ workspace = 'name:games' })"
  else
    notify-send -t 2000 'Game Workspace' 'No games open'
  fi
  exit 0
fi

# Elsewhere: prefer games when it has windows
current=$(hyprctl -j activeworkspace | jq -r .name)
if [ "$current" != games ] && [ "$(ws_windows games)" -gt 0 ]; then
  dispatch "focus({ workspace = 'name:games' })"
  exit 0
fi

# Otherwise show Heroic, starting it if it isn't running
hw=$(find_heroic)
if [ -z "$hw" ]; then
  notify-send -t 2000 'Heroic' 'Starting Heroic...'
  MANGOHUD=1 gio launch /run/current-system/sw/share/applications/com.heroicgameslauncher.hgl.desktop
  for _ in $(seq 30); do
    sleep 0.5
    hw=$(find_heroic)
    [ -n "$hw" ] && break
  done
fi

if [ -n "$hw" ]; then
  show_heroic "$hw"
else
  notify-send -t 3000 'Heroic' 'Heroic did not open'
fi
