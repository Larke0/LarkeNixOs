# Puts Final Fantasy XIV (XIVLauncher) on Proton's wine, DXVK and vkd3d-proton, all from the
# same Proton release. This is what OptiScaler (e.g. Sildur's "FFXIV FSR Mod") needs for
# FSR 4, which hands each DX11 frame to DX12 and back. It:
#   - points XIVLauncher at Proton's wine (packaged in home/ffxiv.nix, $XIV_WINE)
#   - puts Proton's DXVK in XIVLauncher's DXVK folders, which it copies into the prefix
#   - puts Proton's vkd3d-proton (d3d12.dll, d3d12core.dll) in the game folder
#   - tells wine to load winmm.dll, d3d12.dll and d3d12core.dll from the game folder
#   - runs the game on Wayland, with wine's Wayland driver instead of XWayland
# The mod itself (winmm.dll, amd_fidelityfx_dx12.dll, OptiScaler.ini) is installed by hand.

xl=${XLCORE:-$HOME/.xlcore}
game=$xl/ffxiv/game
prefix=$xl/wineprefix
data=${XDG_DATA_HOME:-$HOME/.local/share}/ffxiv-proton
: "${PROTON:?set by home/ffxiv.nix}" "${XIV_WINE:?set by home/ffxiv.nix}"

usage() {
  echo "Usage: ffxiv-proton            set up Proton for XIVLauncher, or repair it"
  echo "       ffxiv-proton --check    print what needs doing, if anything, without changing anything"
  echo "       ffxiv-proton --remove   go back to XIVLauncher's own wine and DXVK, and to X11"
}
fail() { echo "ffxiv-proton: $*" >&2; exit 1; }

action=install
case "${1:-}" in
  "") ;;
  --check) action=check ;;
  --remove) action=remove ;;
  -h | --help) usage; exit ;;
  *) usage >&2; exit 1 ;;
esac

proton_dxvk=$PROTON/files/lib/wine/dxvk
proton_vkd3d=$PROTON/files/lib/wine/vkd3d-proton/x86_64-windows
wine_bin=$XIV_WINE/bin
vkd3d_files=(d3d12.dll d3d12core.dll)

# Wine settings in the prefix
wine_reg() { WINEPREFIX=$prefix WINEDEBUG=-all "$wine_bin/wine64" reg "$@" >/dev/null 2>&1; }
# Is wine's Wayland driver chosen? ([Software\\Wine\\Drivers] "Graphics"="wayland" in user.reg)
on_wayland() {
  awk 'index($0, "[Software\\\\Wine\\\\Drivers]") == 1 { f = 1; next } /^\[/ { f = 0 }
    f && $0 == "\"Graphics\"=\"wayland\"" { ok = 1 } END { exit !ok }' "$prefix/user.reg" 2>/dev/null
}

setting() { sed -n "s/^$1=//p" "$xl/launcher.ini" 2>/dev/null | tr -d '\r' | head -n1; }
set_setting() { sed -i "s|^$1=.*|$1=$2|" "$xl/launcher.ini"; }

# XIVLauncher's DXVK folders, whichever version it's set to
dxvk_dirs() { find "$xl/compatibilitytool/dxvk" -mindepth 1 -maxdepth 1 -type d ! -name '*.xivlauncher' 2>/dev/null; }

# Is each DXVK folder Proton's DXVK?
dxvk_ok() {
  local dir
  while read -r dir; do
    cmp -s "$dir/x64/d3d11.dll" "$proton_dxvk/x86_64-windows/d3d11.dll" || return 1
  done < <(dxvk_dirs)
}

# Prints what's missing, if anything
needs() {
  [ -e "$xl/launcher.ini" ] || return 0
  local file
  for file in "${vkd3d_files[@]}"; do
    cmp -s "$game/$file" "$proton_vkd3d/$file" \
      || { echo "vkd3d-proton isn't in the game folder, or needs an update"; return; }
  done
  [ "$(setting WineStartupType)" = Custom ] && [ "$(setting WineBinaryPath)" = "$wine_bin" ] \
    || { echo "XIVLauncher isn't using Proton's wine"; return; }
  dxvk_ok || { echo "XIVLauncher's DXVK isn't Proton's"; return; }
  grep -q '^"d3d12core"="native,builtin"' "$prefix/user.reg" 2>/dev/null \
    || { echo "wine isn't set to load vkd3d-proton"; return; }
  on_wayland || { echo "the game isn't set to run on Wayland"; return; }
}

if [ "$action" = check ]; then
  [ ! -e "$data/removed" ] || exit 0 # Turned off with --remove
  [ ! -e "$game/ffxiv_dx11.exe" ] || needs
  exit 0
fi

[ -e "$game/ffxiv_dx11.exe" ] || fail "the game isn't in $game. Install it with XIVLauncher first"
if pgrep -f 'ffxiv_dx11\.exe' >/dev/null; then fail "close the game first"; fi
# It writes launcher.ini when it closes, which would undo the change
if pgrep -f 'XIVLauncher\.Core' >/dev/null; then fail "close XIVLauncher first"; fi

mkdir -p "$data"

if [ "$action" = remove ]; then
  touch "$data/removed" # So "ffxiv" doesn't set it up again
  for file in "${vkd3d_files[@]}"; do rm -f "${game:?}/$file"; done
  while read -r dir; do
    if [ -d "$dir.xivlauncher" ]; then rm -rf "$dir" && mv "$dir.xivlauncher" "$dir"; fi
  done < <(dxvk_dirs)
  if [ "$(setting WineBinaryPath)" = "$wine_bin" ]; then
    set_setting WineStartupType Managed
    if [ -s "$data/WineBinaryPath" ]; then set_setting WineBinaryPath "$(cat "$data/WineBinaryPath")"; fi
  fi
  # Back to X11 too: XIVLauncher's own wine may not have the Wayland driver. Done with
  # Proton's wine, which is still there
  if on_wayland; then
    wine_reg delete 'HKCU\Software\Wine\Drivers' /v Graphics /f
    WINEPREFIX=$prefix "$wine_bin/wineserver" -w
  fi
  echo "XIVLauncher is back on its own wine and DXVK. Mods in the game folder were left alone"
  exit
fi

rm -f "$data/removed"

echo "Copying vkd3d-proton into the game folder"
install -m 644 "$proton_vkd3d/d3d12.dll" "$proton_vkd3d/d3d12core.dll" "$game/"

# XIVLauncher copies its DXVK into the prefix each time the game starts. Its own copy is
# kept next to each folder, as <folder>.xivlauncher
if ! dxvk_ok; then
  echo "Putting Proton's DXVK in XIVLauncher's DXVK folders"
  while read -r dir; do
    [ -d "$dir.xivlauncher" ] || cp -a "$dir" "$dir.xivlauncher"
    for arch in x64:x86_64-windows x32:i386-windows; do
      mkdir -p "$dir/${arch%%:*}"
      for dll in d3d8 d3d9 d3d10core d3d11 dxgi; do
        install -m 644 "$proton_dxvk/${arch#*:}/$dll.dll" "$dir/${arch%%:*}/$dll.dll"
      done
    done
  done < <(dxvk_dirs)
fi

if [ -e "$xl/launcher.ini" ] && [ "$(setting WineBinaryPath)" != "$wine_bin" ]; then
  echo "Setting XIVLauncher to Proton's wine"
  if [ "$(setting WineStartupType)" != Custom ] || [ ! -s "$data/WineBinaryPath" ]; then
    setting WineBinaryPath > "$data/WineBinaryPath" # Put back by --remove
  fi
  set_setting WineStartupType Custom
  set_setting WineBinaryPath "$wine_bin"
fi

if [ -d "$prefix" ]; then
  changed=false
  if ! grep -q '^"d3d12core"="native,builtin"' "$prefix/user.reg" 2>/dev/null; then
    echo "Telling wine to load vkd3d-proton and OptiScaler from the game folder"
    for dll in winmm d3d12 d3d12core; do
      wine_reg add 'HKCU\Software\Wine\DllOverrides' /v "$dll" /d native,builtin /f
    done
    changed=true
  fi
  if ! on_wayland; then
    echo "Setting the game to run on Wayland"
    wine_reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d wayland /f
    changed=true
  fi
  if $changed; then WINEPREFIX=$prefix "$wine_bin/wineserver" -w; fi
fi

echo "XIVLauncher is set up with Proton's wine, DXVK and vkd3d-proton, on Wayland"
