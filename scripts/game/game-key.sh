state="${XDG_RUNTIME_DIR:-/tmp}/game-key-press"
HOLD_MS=500

case "$1" in
press)
  date +%s%3N >"$state"
  ;;
release)
  [ -f "$state" ] || exit 0
  start=$(cat "$state")
  rm -f "$state"
  held=$(($(date +%s%3N) - start))
  if [ "$held" -ge "$HOLD_MS" ]; then
    gsr-ui-cli toggle-show
  elif [ "$2" = "home" ]; then
    heroic-toggle
  else
    game-toggle
  fi
  ;;
esac
