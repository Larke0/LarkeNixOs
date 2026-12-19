-- ~/.config/hypr/hyprland/gameworkspace.lua
-- Games live on a normal named workspace. The per-machine list is kept in
-- ~/.local/state/hypr/games.tsv (one "class<TAB>title" per line) and is
-- edited by the game-slot command in home.nix.

local HOME = os.getenv("HOME")
local STATE_FILE = HOME .. "/.local/state/hypr/games.tsv"
local GAME_WS = "name:games"
local HEROIC_WS = "name:heroic"
local MAIN_MONITOR = monitor1

-- Runs asynchronously when a saved game opens. Moves it to the games
-- workspace only if that workspace is empty.
local PLACE_GAME = [==[
games=$(hyprctl -j workspaces | jq -r '.[] | select(.name == "games") | .windows')
if [ -z "$games" ] || [ "$games" -eq 0 ]; then
  hyprctl dispatch "hl.dsp.window.move({ workspace = 'name:games', follow = true })"
fi
]==]

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function load_games()
	local list = {}
	local f = io.open(STATE_FILE, "r")
	if not f then
		return list
	end
	for line in f:lines() do
		local cls, title = line:match("^(.-)\t(.*)$")
		if cls and cls ~= "" then
			list[#list + 1] = { class = cls, title = title }
		end
	end
	f:close()
	return list
end

local function active_window()
	local win = hl.get_active_window()
	if not win then
		return nil, nil
	end
	return win.initial_class or win.initialClass, win.initial_title or win.initialTitle
end

-- ---------------------------------------------------------------------------
-- Workspace and placement
-- ---------------------------------------------------------------------------

for _, ws in ipairs({ GAME_WS, HEROIC_WS }) do
	if MAIN_MONITOR then
		hl.workspace_rule({ workspace = ws, monitor = MAIN_MONITOR, persistent = true })
	else
		hl.workspace_rule({ workspace = ws, persistent = true })
	end
end

-- When a window opens, if it's a saved game, let the shell decide placement
hl.on("window.open", function()
	local cls, title = active_window()
	if not cls or cls == "" then
		return
	end
	for _, g in ipairs(load_games()) do
		if g.class == cls and g.title == title then
			hl.exec_cmd(PLACE_GAME)
			return
		end
	end
end)

-- Shell helper, run asynchronously after a window closes. Waits briefly so
-- the closed window is gone, then returns to the previous workspace if the
-- games workspace is now empty and we're still on it.
local RETURN_IF_EMPTY = [==[
sleep 0.3
current=$(hyprctl -j activeworkspace | jq -r .name)
case "$current" in
  games|heroic)
    count=$(hyprctl -j workspaces | jq -r --arg ws "$current" '.[] | select(.name == $ws) | .windows')
    if [ -z "$count" ] || [ "$count" -eq 0 ]; then
      /etc/profiles/per-user/larke/bin/ws-back any
    fi
    ;;
esac
]==]

-- When any window closes, check whether we should leave the games workspace
hl.on("window.close", function()
	hl.exec_cmd(RETURN_IF_EMPTY)
end)

-- ---------------------------------------------------------------------------
-- Keybinds
-- ---------------------------------------------------------------------------

-- SUPER + G: tap toggles the games workspace, hold opens the recorder UI
hl.bind("SUPER + G", hl.dsp.exec_cmd("game-key press"))
hl.bind("SUPER + G", hl.dsp.exec_cmd("game-key release"), { release = true })

-- SUPER + h: Does the same as the home button incontrollers
hl.bind("SUPER + H", hl.dsp.exec_cmd("heroic-toggle"))

-- SUPER + ALT + G: add, remove or swap the focused window (see game-slot)
hl.bind("SUPER + ALT + G", hl.dsp.exec_cmd("game-slot"))
