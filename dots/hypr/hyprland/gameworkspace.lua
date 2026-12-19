-- ~/.config/hypr/hyprland/gameworkspace.lua
-- Per-machine game list. Games live on a normal named workspace.

local HOME = os.getenv("HOME")
local STATE_DIR = HOME .. "/.local/state/hypr"
local STATE_FILE = STATE_DIR .. "/games.lua"
local GAME_WS = "name:games"
local MAIN_MONITOR = "DP-3" -- per machine, or set to nil

-- Shell commands run asynchronously via hl.exec_cmd, so they never block Hyprland.
-- (Calling hyprctl from inside Lua with io.popen deadlocks the compositor.)

-- Move the focused window to the first workspace in 1-10 with no windows
local MOVE_TO_FIRST_EMPTY = [==[
ws=$(hyprctl -j workspaces | jq '[.[] | select(.windows > 0 and .id > 0) | .id] as $u | [range(1;11) | select(. as $i | $u | index($i) | not)] | first')
[ -n "$ws" ] && [ "$ws" != "null" ] && hyprctl dispatch "hl.dsp.window.move({ workspace = $ws, follow = true })"
]==]

-- SUPER + G: go to the games workspace, or back to where the main monitor was
local TOGGLE_GAMES = [==[
current=$(hyprctl -j activeworkspace | jq -r .name)
if [ "$current" = "games" ]; then
  hyprctl dispatch 'hl.dsp.focus({ workspace = "previous_per_monitor" })'
else
  count=$(hyprctl -j workspaces | jq -r '.[] | select(.name == "games") | .windows')
  if [ -n "$count" ] && [ "$count" -gt 0 ]; then
    hyprctl dispatch 'hl.dsp.focus({ workspace = "name:games" })'
  else
    notify-send -t 2000 'Game Workspace' 'No games open'
  fi
fi
]==]

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function notify(msg)
	hl.exec_cmd("notify-send -t 2000 'Game Workspace' '" .. msg:gsub("'", "") .. "'")
end

-- Escape regex metacharacters and anchor the result, so the match is exact
local function exact(s)
	return "^" .. s:gsub("[%^%$%(%)%.%[%]%*%+%-%?%{%}%|\\]", "\\%0") .. "$"
end

local function load_games()
	local chunk = loadfile(STATE_FILE)
	if not chunk then
		return {}
	end
	local ok, list = pcall(chunk)
	if ok and type(list) == "table" then
		return list
	end
	return {}
end

local function save_games(list)
	os.execute("mkdir -p '" .. STATE_DIR .. "'")
	local f = io.open(STATE_FILE, "w")
	if not f then
		notify("Could not write " .. STATE_FILE)
		return false
	end
	f:write("return {\n")
	for _, g in ipairs(list) do
		f:write(string.format("\t{ class = %q, title = %q },\n", g.class, g.title))
	end
	f:write("}\n")
	f:close()
	return true
end

local function active_window()
	local win = hl.get_active_window()
	if not win then
		return nil, nil
	end
	return win.initial_class or win.initialClass, win.initial_title or win.initialTitle
end

-- ---------------------------------------------------------------------------
-- Window rules: one per saved game, applied when the config loads
-- ---------------------------------------------------------------------------

if MAIN_MONITOR then
	hl.workspace_rule({ workspace = GAME_WS, monitor = MAIN_MONITOR, persistent = true })
else
	hl.workspace_rule({ workspace = GAME_WS, persistent = true })
end

for _, g in ipairs(load_games()) do
	hl.window_rule({
		match = {
			initial_class = exact(g.class),
			initial_title = exact(g.title),
		},
		workspace = GAME_WS,
	})
end

-- ---------------------------------------------------------------------------
-- SUPER + ALT + G: add or remove the focused window from the game list
-- ---------------------------------------------------------------------------

local function toggle_active_game()
	local cls, title = active_window()
	if not cls or cls == "" then
		notify("No active window")
		return
	end

	local games = load_games()
	local index = nil
	for i, g in ipairs(games) do
		if g.class == cls and g.title == title then
			index = i
			break
		end
	end

	if index then
		table.remove(games, index)
		save_games(games)
		hl.exec_cmd(MOVE_TO_FIRST_EMPTY)
		hl.exec_cmd("sleep 0.5 && hyprctl reload")
		notify("Removed: " .. title)
	else
		games[#games + 1] = { class = cls, title = title }
		save_games(games)
		hl.dispatch(hl.dsp.window.move({ workspace = GAME_WS, follow = false }))
		hl.exec_cmd("sleep 0.5 && hyprctl reload")
		notify("Added: " .. title)
	end
end

-- ---------------------------------------------------------------------------
-- Keybinds
-- ---------------------------------------------------------------------------

hl.bind("SUPER + G", hl.dsp.exec_cmd("game-key press"))
hl.bind("SUPER + G", hl.dsp.exec_cmd("game-key release"), { release = true })
hl.bind("SUPER + ALT + G", toggle_active_game)
