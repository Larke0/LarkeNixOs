STATE_DIR="$HOME/.local/state/hypr"
GAMES="$STATE_DIR/games.tsv"
mkdir -p "$STATE_DIR"
touch "$GAMES"

key_of() { printf '%s\t%s' "$1" "$2"; }
in_list() { grep -qxF -- "$1" "$GAMES"; }
remove_entry() {
  grep -vxF -- "$1" "$GAMES" >"$GAMES.tmp"
  mv "$GAMES.tmp" "$GAMES"
}
add_entry() { in_list "$1" || printf '%s\n' "$1" >>"$GAMES"; }
notify() { notify-send -t 2000 'Game Workspace' "$1"; }

# First workspace in 1-10 with no windows on it
first_empty() {
  hyprctl -j workspaces | jq -r '[.[] | select(.windows > 0 and .id > 0) | .id] as $u | [range(1;11) | select(. as $i | $u | index($i) | not)] | first'
}

active=$(hyprctl -j activewindow)
A_ADDR=$(echo "$active" | jq -r .address)
A_CLASS=$(echo "$active" | jq -r .initialClass)
A_TITLE=$(echo "$active" | jq -r .initialTitle)
A_WS_ID=$(echo "$active" | jq -r .workspace.id)
A_WS_NAME=$(echo "$active" | jq -r .workspace.name)

if [ -z "$A_ADDR" ] || [ "$A_ADDR" = "null" ]; then
  notify "No active window"
  exit 0
fi

KEY=$(key_of "$A_CLASS" "$A_TITLE")
GAMES_COUNT=$(hyprctl -j workspaces | jq -r '.[] | select(.name == "games") | .windows')

if [ "$A_WS_NAME" = "games" ]; then
  # Leaving the games workspace: drop from the list, go to the first empty workspace
  remove_entry "$KEY"
  WS=$(first_empty)
  if [ -n "$WS" ] && [ "$WS" != "null" ]; then
    hyprctl dispatch "hl.dsp.window.move({ workspace = $WS, follow = true })"
  fi
  notify "Removed: $A_TITLE"

elif [ -n "$GAMES_COUNT" ] && [ "$GAMES_COUNT" -gt 0 ]; then
  # Games workspace is occupied: swap positions. The list is not changed.
  G=$(hyprctl -j clients | jq -c '[.[] | select(.workspace.name == "games")] | .[0]')
  G_ADDR=$(echo "$G" | jq -r .address)
  G_TITLE=$(echo "$G" | jq -r .initialTitle)

  add_entry "$KEY"

  hyprctl dispatch "hl.dsp.focus({ window = 'address:$G_ADDR' })"
  hyprctl dispatch "hl.dsp.window.move({ workspace = $A_WS_ID, follow = false })"
  hyprctl dispatch "hl.dsp.focus({ window = 'address:$A_ADDR' })"
  hyprctl dispatch "hl.dsp.window.move({ workspace = 'name:games', follow = true })"

  notify "Swapped: $A_TITLE in, $G_TITLE out"
else
  # Games workspace is empty: join the list and go there
  add_entry "$KEY"
  hyprctl dispatch "hl.dsp.window.move({ workspace = 'name:games', follow = true })"
  notify "Added: $A_TITLE"
fi
