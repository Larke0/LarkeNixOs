
current=$(hyprctl -j activeworkspace | jq -r .name)
special=$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .specialWorkspace.name // ""')

# Close the special workspace only when it's open above the games workspace
if [ -n "$special" ] && [ "$current" = "games" ]; then
  name=${special#special:}
  hyprctl dispatch "hl.dsp.workspace.toggle_special('$name')"
  exit 0
fi

if [ "$current" = "games" ] || [ "$current" = "heroic" ]; then
  ws-back
else
  count=$(hyprctl -j workspaces | jq -r '.[] | select(.name == "games") | .windows')
  if [ -n "$count" ] && [ "$count" -gt 0 ]; then
    hyprctl dispatch 'hl.dsp.focus({ workspace = "name:games" })'
  else
    notify-send -t 2000 'Game Workspace' 'No games open'
  fi
fi
