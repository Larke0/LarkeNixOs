# Sets up FSR 4 in Final Fantasy XIV (XIVLauncher) with Sildur's "FFXIV FSR Mod", which
# is OptiScaler. The game is DX11 and FSR 4 is DX12 only, so OptiScaler hands each frame
# to DX12 and back. On Linux that only works with Proton's wine, DXVK and vkd3d-proton,
# from the same release, so this also:
#   - points XIVLauncher at Proton's wine (packaged in home/ffxiv.nix, $XIV_WINE)
#   - puts Proton's DXVK in XIVLauncher's DXVK folders, which it copies into the prefix
#   - puts Proton's vkd3d-proton (d3d12.dll) in the game folder
#   - tells wine to load winmm.dll, d3d12.dll and d3d12core.dll from the game folder
# The mod is a Nexus Mods download, so it can't be fetched here: the first time, it comes
# from the game folder or from the zip in ~/Downloads, and is kept in
# ~/.local/share/ffxiv-fsr4, with your OptiScaler.ini, so it can be repeated whenever a
# repair removes it.

xl=${XLCORE:-$HOME/.xlcore}
game=$xl/ffxiv/game
prefix=$xl/wineprefix
data=${XDG_DATA_HOME:-$HOME/.local/share}/ffxiv-fsr4
mod=$data/mod
: "${PROTON:?set by home/ffxiv.nix}" "${XIV_WINE:?set by home/ffxiv.nix}"

# The OptiScaler preset used when there's no OptiScaler.ini of yours yet
preset="Presets/FSR4/3-quality_OptiScaler.ini"

usage() {
  echo "Usage: ffxiv-fsr4            set up FSR 4, or repair it"
  echo "       ffxiv-fsr4 --check    print what needs doing, if anything, without changing anything"
  echo "       ffxiv-fsr4 --remove   turn it off and go back to XIVLauncher's own wine and DXVK"
}
fail() { echo "ffxiv-fsr4: $*" >&2; exit 1; }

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
game_files=(winmm.dll amd_fidelityfx_dx12.dll OptiScaler.ini d3d12.dll d3d12core.dll)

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
  local file
  [ -e "$xl/launcher.ini" ] || return 0
  for file in "${game_files[@]}"; do
    [ -e "$game/$file" ] || { echo "OptiScaler or vkd3d-proton isn't in the game folder"; return; }
  done
  cmp -s "$game/d3d12core.dll" "$proton_vkd3d/d3d12core.dll" || { echo "vkd3d-proton needs an update"; return; }
  [ "$(setting WineStartupType)" = Custom ] && [ "$(setting WineBinaryPath)" = "$wine_bin" ] \
    || { echo "XIVLauncher isn't using Proton's wine"; return; }
  dxvk_ok || { echo "XIVLauncher's DXVK isn't Proton's"; return; }
  grep -q '^"d3d12core"="native,builtin"' "$prefix/user.reg" 2>/dev/null \
    || { echo "wine isn't set to load the mod's DLLs"; return; }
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

mkdir -p "$mod"
if [ -e "$game/OptiScaler.ini" ]; then cp "$game/OptiScaler.ini" "$data/"; fi

if [ "$action" = remove ]; then
  touch "$data/removed" # So "ffxiv" doesn't set it up again
  for file in "${game_files[@]}"; do rm -f "${game:?}/$file"; done
  rm -f "$game/OptiScaler.log"
  while read -r dir; do
    if [ -d "$dir.xivlauncher" ]; then rm -rf "$dir" && mv "$dir.xivlauncher" "$dir"; fi
  done < <(dxvk_dirs)
  if [ "$(setting WineBinaryPath)" = "$wine_bin" ]; then
    set_setting WineStartupType Managed
    if [ -s "$data/WineBinaryPath" ]; then set_setting WineBinaryPath "$(cat "$data/WineBinaryPath")"; fi
  fi
  echo "FSR 4 removed, and XIVLauncher is back on its own wine and DXVK."
  echo "Your OptiScaler.ini is kept in $data"
  exit
fi

rm -f "$data/removed"

# The mod: the copy kept here, or the one in the game folder, or the zip in ~/Downloads
if [ ! -s "$mod/winmm.dll" ] || [ ! -s "$mod/amd_fidelityfx_dx12.dll" ] || [ ! -s "$mod/$preset" ]; then
  zip=$(find "$(xdg-user-dir DOWNLOAD 2>/dev/null || echo "$HOME/Downloads")"/ -maxdepth 1 \
    -iname 'FFXIV FSR Mod*.zip' -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -n1 | cut -d' ' -f2-) || true
  if [ -n "$zip" ]; then
    echo "Taking the mod from $zip"
    work=$(mktemp -d "$data/tmp.XXXXXX")
    trap 'rm -rf "$work"' EXIT
    unzip -q -o "$zip" -d "$work"
    if [ ! -s "$work/winmm.dll" ] || [ ! -s "$work/$preset" ]; then fail "$zip isn't the FFXIV FSR Mod"; fi
    rm -rf "${mod:?}" && mv "$work" "$mod"
    trap - EXIT
  elif [ -s "$game/winmm.dll" ] && [ -s "$game/amd_fidelityfx_dx12.dll" ]; then
    echo "Keeping the mod from the game folder"
    cp "$game/winmm.dll" "$game/amd_fidelityfx_dx12.dll" "$mod/"
  else
    fail "download \"FFXIV FSR Mod\" (by Sildur, on Nexus Mods) into ~/Downloads, then run this again"
  fi
fi

echo "Copying OptiScaler and vkd3d-proton into the game folder"
cp "$mod/winmm.dll" "$mod/amd_fidelityfx_dx12.dll" "$game/"
if [ ! -e "$game/OptiScaler.ini" ]; then
  if [ -e "$data/OptiScaler.ini" ]; then cp "$data/OptiScaler.ini" "$game/"
  elif [ -e "$mod/$preset" ]; then cp "$mod/$preset" "$game/OptiScaler.ini"
  else fail "there's no OptiScaler.ini to use: $mod/$preset is missing"
  fi
fi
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

if [ -d "$prefix" ] && ! grep -q '^"d3d12core"="native,builtin"' "$prefix/user.reg" 2>/dev/null; then
  echo "Telling wine to load the mod's DLLs"
  for dll in winmm d3d12 d3d12core; do
    WINEPREFIX=$prefix WINEDEBUG=-all "$wine_bin/wine64" reg add 'HKCU\Software\Wine\DllOverrides' \
      /v "$dll" /d native,builtin /f >/dev/null 2>&1
  done
  WINEPREFIX=$prefix "$wine_bin/wineserver" -w
fi

echo "FSR 4 is set up. In the game, choose DLSS as the upscaler; Insert opens OptiScaler's menu"
