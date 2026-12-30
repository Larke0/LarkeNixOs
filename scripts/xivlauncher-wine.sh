# Proton's wine, for XIVLauncher (packaged in home/ffxiv.nix, which sets $PROTON,
# $RUNTIME and $SDL2). XIVLauncher runs it as wine64 for everything it does in the prefix.

# Proton's wine is built for Steam's runtime. This gives it the runtime's libraries
# through nix-ld, without steam-run's sandbox, so all of XIVLauncher's wine commands
# share one wineserver
export NIX_LD_LIBRARY_PATH="$RUNTIME/lib64:$RUNTIME/lib32:$SDL2/lib${NIX_LD_LIBRARY_PATH:+:$NIX_LD_LIBRARY_PATH}"
export LD_LIBRARY_PATH="$RUNTIME/lib64:$RUNTIME/lib32:$SDL2/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# scripts/controller-home.py keeps each controller to itself and forwards it through a
# virtual Xbox 360 pad. Only show wine that one, so the game doesn't pick the silent
# original. When Steam Input is on, Steam hides the pad for its own, so leave that alone
steam_hides=${SDL_GAMECONTROLLER_IGNORE_DEVICES:-}
if [[ ${steam_hides,,} != *0x045e/0x028e* ]] \
  && systemctl --user --quiet is-active controller-home.service 2>/dev/null; then
  export SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0x045e/0x028e
fi

# Wine 11's icu.dll is incomplete, which stops Dalamud's .NET. This makes .NET use
# Windows' NLS instead, as it does on XIVLauncher's own wine, which has no icu.dll
export DOTNET_SYSTEM_GLOBALIZATION_USENLS=1

wine=$PROTON/files/bin/wine

# XIVLauncher finds the game's Linux process with 'winedbg --command "info procmap"',
# which only its own patched wine has: Proton's winedbg crashes on it. Without it,
# XIVLauncher shows an error and stays open in the background after the game closes.
# This prints what the patched one does: "info proc" with a unix_pid column, taken from
# the Linux process running the same .exe in this prefix
if [ "${1:-}" = winedbg ] && [[ "$*" == *procmap* ]]; then
  prefix=${WINEPREFIX:-$HOME/.wine}

  # unix_pid <name.exe>: the newest process in this prefix running it, in hex
  unix_pid() {
    local pid exe found=0
    for pid in $(pgrep -U "$(id -u)" -f -- "$1" 2>/dev/null); do
      # Its first argument, up to .exe in case wine left the whole command line in it
      exe=$(tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null | head -n1 | sed -E 's/(\.exe).*/\1/I') || continue
      exe=${exe##*[\\/]}
      [ "${exe,,}" = "${1,,}" ] || continue
      grep -qzx "WINEPREFIX=$prefix" "/proc/$pid/environ" 2>/dev/null || continue
      found=$pid
    done
    printf '%08x' "$found"
  }

  "$wine" winedbg --command "info proc" 2>/dev/null | while IFS= read -r line; do
    if [[ $line == " pid "* ]]; then
      echo " pid      unix_pid threads  executable (all id:s are in hex)"
    elif [[ $line =~ \'([^\']+)\'$ ]]; then
      echo "${line:0:9} $(unix_pid "${BASH_REMATCH[1]}")${line:9}"
    else
      echo "$line"
    fi
  done
  exit 0
fi

exec "$wine" "$@"
