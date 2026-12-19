mode=${1:-normal}
runtime=${XDG_RUNTIME_DIR:-/run/user/1000}
case "$mode" in
any) file="$runtime/last-any-ws" ;;
*) file="$runtime/last-normal-ws" ;;
esac

last=$(cat "$file" 2>/dev/null)

# Heroic is only a valid target while its window still exists
if [ "$last" = heroic ]; then
  hcount=$(hyprctl -j workspaces | jq -r '[.[] | select(.name == "heroic") | .windows][0] // 0')
  [ "$hcount" -gt 0 ] || last=""
fi

if [ -n "$last" ]; then
  if printf '%s' "$last" | grep -qE '^[0-9]+$'; then
    hyprctl dispatch "hl.dsp.focus({ workspace = $last })"
  else
    hyprctl dispatch "hl.dsp.focus({ workspace = 'name:$last' })"
  fi
else
  hyprctl dispatch 'hl.dsp.focus({ workspace = "previous_per_monitor" })'
fi
