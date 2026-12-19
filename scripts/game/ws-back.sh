
last=$(cat "${XDG_RUNTIME_DIR:-/run/user/1000}/last-normal-ws" 2>/dev/null)
if [ -n "$last" ]; then
  if printf '%s' "$last" | grep -qE '^[0-9]+$'; then
    hyprctl dispatch "hl.dsp.focus({ workspace = $last })"
  else
    hyprctl dispatch "hl.dsp.focus({ workspace = 'name:$last' })"
  fi
else
  hyprctl dispatch 'hl.dsp.focus({ workspace = "previous_per_monitor" })'
fi
