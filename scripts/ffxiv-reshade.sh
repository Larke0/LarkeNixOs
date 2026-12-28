# Installs ReShade in Final Fantasy XIV (XIVLauncher), with the standard shaders and
# iMMERSE. Presets are up to you: extract them into the game folder afterwards.
# Downloads and ReShade.ini are kept in ~/.local/share/ffxiv-reshade, so it can be
# repeated whenever a reinstall or a repair removes them.

xl=${XLCORE:-$HOME/.xlcore}
game=$xl/ffxiv/game
system32=$xl/wineprefix/drive_c/windows/system32
data=${XDG_DATA_HOME:-$HOME/.local/share}/ffxiv-reshade
cache=$data/downloads
compiler_sha=4432bbd1a390874f3f0a503d45cc48d346abc3a8c0213c289f4b615bf0ee84f3

usage() {
  echo "Usage: ffxiv-reshade            install, or install again"
  echo "       ffxiv-reshade --update   also download the newest ReShade and shaders"
  echo "       ffxiv-reshade --remove   turn it off, keeping your presets and settings"
}
fail() { echo "ffxiv-reshade: $*" >&2; exit 1; }

action=install
case "${1:-}" in
  "") ;;
  --update) action=update ;;
  --remove) action=remove ;;
  -h | --help) usage; exit ;;
  *) usage >&2; exit 1 ;;
esac

[ -e "$game/ffxiv_dx11.exe" ] || fail "the game isn't in $game. Install it with XIVLauncher first"
if [ -z "${XLCORE:-}" ] && pgrep -f 'ffxiv_dx11\.exe' >/dev/null; then
  fail "close the game first"
fi

# Is the d3d11.dll in the game folder ReShade's?
is_reshade() { [ -e "$game/d3d11.dll" ] && grep -qaF "ReShade" "$game/d3d11.dll"; }
[ ! -e "$game/d3d11.dll" ] || is_reshade || fail "$game/d3d11.dll belongs to something else, so I'm not replacing it"

mkdir -p "$cache"
if [ -e "$game/ReShade.ini" ]; then cp "$game/ReShade.ini" "$data/"; fi

if [ "$action" = remove ]; then
  is_reshade || fail "ReShade isn't installed"
  touch "$data/removed" # So "ffxiv" doesn't install it again
  rm -f "$game"/{d3d11.dll,d3dcompiler_47.dll,ReShade.log}
  if [ -e "$system32/d3dcompiler_47.dll.wine-backup" ]; then
    mv "$system32/d3dcompiler_47.dll.wine-backup" "$system32/d3dcompiler_47.dll"
  fi
  echo "ReShade removed. Your presets, shaders and settings are still in the game folder"
  exit
fi

rm -f "$data/removed"
work=$(mktemp -d "$data/tmp.XXXXXX")
trap 'rm -rf "$work"' EXIT

if [ "$action" = update ] || [ ! -e "$cache/ReShade64.dll" ]; then
  setup=$(curl -fsSL https://reshade.me | grep -oE 'ReShade_Setup_[0-9.]+_Addon\.exe' | sort -uV | tail -n1) || true
  [ -n "$setup" ] || fail "couldn't find the download on reshade.me"
  echo "Downloading $setup"
  curl -fsSL -o "$work/setup.exe" "https://reshade.me/downloads/$setup"
  7zz e -y -o"$work" "$work/setup.exe" ReShade64.dll >/dev/null
  [ -s "$work/ReShade64.dll" ] || fail "ReShade64.dll isn't in $setup"
  mv "$work/ReShade64.dll" "$cache/"
fi

# download_repo <folder> <GitHub repository> <branch>
download_repo() {
  if [ "$action" != update ] && [ -d "$cache/$1" ]; then return; fi
  echo "Downloading $2"
  mkdir "$work/$1"
  curl -fsSL "https://github.com/$2/archive/$3.tar.gz" | tar -xz --strip-components=1 -C "$work/$1"
  rm -rf "${cache:?}/$1"
  mv "$work/$1" "$cache/"
}
download_repo reshade-shaders crosire/reshade-shaders slim
download_repo immerse martymcmodding/iMMERSE HEAD

# Microsoft's shader compiler. Wine's own can't compile these shaders
if ! echo "$compiler_sha  $cache/d3dcompiler_47.dll" | sha256sum --check --status 2>/dev/null; then
  echo "Downloading d3dcompiler_47.dll"
  curl -fsSL -o "$work/d3dcompiler_47.dll" https://raw.githubusercontent.com/mozilla/fxc2/master/dll/d3dcompiler_47.dll
  echo "$compiler_sha  $work/d3dcompiler_47.dll" | sha256sum --check --status || fail "d3dcompiler_47.dll isn't the expected file"
  mv "$work/d3dcompiler_47.dll" "$cache/"
fi

# Adds to the shader folders, so anything a preset put there stays
shaders=$game/reshade-shaders
mkdir -p "$shaders"/{Shaders,Textures} "$game/reshade-presets"
cp "$cache"/reshade-shaders/Shaders/*.fxh "$cache"/reshade-shaders/Shaders/{DisplayDepth,UIMask}.fx "$shaders/Shaders/"
cp "$cache"/reshade-shaders/Textures/* "$shaders/Textures/"
cp -r "$cache/immerse/Shaders/." "$shaders/Shaders/"
cp -r "$cache/immerse/Textures/." "$shaders/Textures/"

if [ ! -e "$game/ReShade.ini" ]; then
  if [ -e "$data/ReShade.ini" ]; then
    cp "$data/ReShade.ini" "$game/"
  else
    cat > "$game/ReShade.ini" <<'INI'
[GENERAL]
EffectSearchPaths=.\reshade-shaders\Shaders\**
TextureSearchPaths=.\reshade-shaders\Textures\**
PerformanceMode=0
PreprocessorDefinitions=RESHADE_DEPTH_LINEARIZATION_FAR_PLANE=1000.0,RESHADE_DEPTH_INPUT_IS_UPSIDE_DOWN=0,RESHADE_DEPTH_INPUT_IS_REVERSED=1,RESHADE_DEPTH_INPUT_IS_LOGARITHMIC=0

[INPUT]
KeyOverlay=113,0,1,0
INI
  fi
fi

cp "$cache/d3dcompiler_47.dll" "$game/"
if [ -d "$system32" ] && ! cmp -s "$cache/d3dcompiler_47.dll" "$system32/d3dcompiler_47.dll"; then
  if [ -e "$system32/d3dcompiler_47.dll" ] && [ ! -e "$system32/d3dcompiler_47.dll.wine-backup" ]; then
    mv "$system32/d3dcompiler_47.dll" "$system32/d3dcompiler_47.dll.wine-backup"
  fi
  cp "$cache/d3dcompiler_47.dll" "$system32/d3dcompiler_47.dll"
fi
cp "$cache/ReShade64.dll" "$game/d3d11.dll"

echo "ReShade is installed. Extract your preset into:"
echo "  $game"
echo "In the game, Shift+F2 opens ReShade's menu"
