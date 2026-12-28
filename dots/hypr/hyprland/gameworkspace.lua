-- /etc/nixos/dots/hypr/hyprland/gameworkspace.lua
-- Games get their own workspace, "games", and Heroic gets "heroic". Both live on
-- the main monitor. The games to put there are saved per machine in
-- ~/.local/state/hypr/games.tsv, one "class<TAB>title" per line, and
-- SUPER + ALT + G edits that list.

local workspaces = require("hyprland/workspaces")
local looks = require("hyprland/looks")

local STATE_DIR = os.getenv("HOME") .. "/.local/state/hypr"
local STATE_FILE = STATE_DIR .. "/games.tsv"
local GAMES, HEROIC = "games", "heroic"
local HEROIC_CLASS = "com.heroicgameslauncher.hgl"
-- The variable makes MangoHud load in its games
local HEROIC_LAUNCH = "MANGOHUD=1 heroic"
local HOLD_MS = 500
-- Switching to and from games and heroic, however you do it, uses this
-- instead of the usual workspace animation
local GAMES_STYLE = "fade"

for _, name in ipairs({ GAMES, HEROIC }) do
	-- monitor1 comes from custom/hyprland.lua, on machines with more than one.
	-- Switching to a workspace uses its rule's animation for both halves of the
	-- switch. Hyprland reads it only when the workspace is created, so a change to
	-- it needs Hyprland restarted.
	hl.workspace_rule({
		workspace = "name:" .. name,
		monitor = monitor1,
		persistent = true,
		animation = GAMES_STYLE,
	})
end

-- -----------------------------------------------------------------------------
-- Helpers
-- -----------------------------------------------------------------------------

local function notify(text)
	workspaces.notify("Game Workspace", text, "sports_esports")
end

local function windows_on(name)
	return hl.get_workspace_windows("name:" .. name) or {}
end

local function current_name()
	local ws = hl.get_active_workspace()
	return ws and ws.name
end

local function focus_workspace(name)
	hl.dispatch(hl.dsp.focus({ workspace = tonumber(name) or "name:" .. name }))
end

local function move_window(win, workspace, follow)
	hl.dispatch(hl.dsp.window.move({ workspace = workspace, follow = follow, window = "address:" .. win.address }))
end

-- action: "set" or "unset". Set doesn't tell the game, because some (FFXIV in
-- windowed mode) turn it off again if they know
local function fullscreen(win, action)
	local window = "address:" .. win.address
	if action == "set" then
		hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 2, client = 0, action = "set", window = window }))
	else
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", window = window }))
	end
end

-- Games fill the screen there. SUPER + SHIFT + F still turns it off for one
local function move_to_games(win)
	move_window(win, "name:" .. GAMES, true)
	fullscreen(win, "set")
end

-- -----------------------------------------------------------------------------
-- Saved games
-- -----------------------------------------------------------------------------

local function entry(win)
	return win.initial_class .. "\t" .. win.initial_title
end

local function load_games()
	local games = {}
	local file = io.open(STATE_FILE, "r")
	if file then
		for line in file:lines() do
			if line ~= "" then
				games[#games + 1] = line
			end
		end
		file:close()
	end
	return games
end

local function is_saved(win)
	for _, line in ipairs(load_games()) do
		if line == entry(win) then
			return true
		end
	end
	return false
end

local function save_game(win, keep)
	local lines = {}
	for _, line in ipairs(load_games()) do
		if line ~= entry(win) then
			lines[#lines + 1] = line
		end
	end
	if keep then
		lines[#lines + 1] = entry(win)
	end

	local file = io.open(STATE_FILE, "w")
	if not file then
		os.execute("mkdir -p '" .. STATE_DIR .. "'")
		file = io.open(STATE_FILE, "w")
	end
	if file then
		file:write(table.concat(lines, "\n"), #lines > 0 and "\n" or "")
		file:close()
	end
end

-- -----------------------------------------------------------------------------
-- Going back to where you were
-- -----------------------------------------------------------------------------

-- The last workspaces used on the main monitor: "normal" is never games or
-- heroic, "any" is only never games
local last = {}

local function remember(ws)
	local games = hl.get_workspace("name:" .. GAMES)
	if not ws or ws.special or ws.name == GAMES then
		return
	end
	if not (games and games.monitor and ws.monitor and games.monitor.name == ws.monitor.name) then
		return
	end
	last.any = ws.name
	if ws.name ~= HEROIC then
		last.normal = ws.name
	end
end

hl.on("workspace.active", remember)
remember(hl.get_active_workspace())

-- -----------------------------------------------------------------------------
-- Leaving with GAMES_STYLE
-- -----------------------------------------------------------------------------

-- Switching away from games or heroic uses the animation of the workspace you go
-- to, which is the usual one. So while either is shown on the focused monitor, the
-- usual one is GAMES_STYLE. Hyprland sends workspace.active after a switch has
-- started, so the switch away still uses it.
local leaving_style = false
-- Set while SUPER + ALT + G has the workspace switch animation off
local switch_paused = false

-- Sets the workspaces animation from leaving_style and switch_paused
local function apply_workspace_animation()
	local spec = {}
	for key, value in pairs(looks.workspaces) do
		spec[key] = value
	end
	if leaving_style then
		spec.style = GAMES_STYLE
	end
	if switch_paused then
		spec.enabled = false
	end
	hl.animation(spec)
end

-- monitor: the one to check, nil for the focused one. Hyprland sends
-- monitor.focused before it has that monitor as focused, so that event passes it.
local function update_style(monitor)
	local ws = hl.get_active_workspace(monitor)
	local name = ws and ws.name
	local on_games = name == GAMES or name == HEROIC
	if on_games == leaving_style then
		return
	end
	leaving_style = on_games
	apply_workspace_animation()
end

hl.on("workspace.active", function()
	update_style()
end)
hl.on("monitor.focused", update_style)
update_style()

local function go_back(kind)
	local name = last[kind]
	if name == HEROIC and #windows_on(HEROIC) == 0 then
		name = last.normal
	end
	if name then
		focus_workspace(name)
	else
		hl.dispatch(hl.dsp.focus({ workspace = "previous_per_monitor" }))
	end
end

-- -----------------------------------------------------------------------------
-- Actions
-- -----------------------------------------------------------------------------

local function show_games()
	if #windows_on(GAMES) > 0 then
		focus_workspace(GAMES)
	else
		notify("No games open")
	end
end

-- SUPER + G: switch between the games workspace and where you were
local function toggle_games()
	local name = current_name()
	if name == GAMES and workspaces.close_special() then
		return
	end
	if name == GAMES or name == HEROIC then
		go_back("normal")
	else
		show_games()
	end
end

-- Runs fn with the workspace switch animation off. Window animations, such as
-- going fullscreen, still play. Hyprland skips a running animation to its end
-- only on its next frame, so it stays off for NO_SWITCH_ANIM_MS afterwards.
local NO_SWITCH_ANIM_MS = 150
local switch_timer

local function without_switch_animation(fn)
	if switch_timer then
		switch_timer:set_enabled(false)
	end
	switch_paused = true
	apply_workspace_animation()
	local ok, err = pcall(fn)
	switch_timer = hl.timer(function()
		switch_timer = nil
		switch_paused = false
		apply_workspace_animation()
	end, { timeout = NO_SWITCH_ANIM_MS, type = "oneshot" })
	if not ok then
		error(err, 0)
	end
end

-- SUPER + ALT + G: add the focused window to the games workspace, swap it with
-- the game that's there, or take it out. Without the workspace switch animation,
-- because the window moving while the workspace slides flickers.
local function edit_games()
	local win = hl.get_active_window()
	if not win then
		notify("No active window")
		return
	end

	if win.workspace and win.workspace.name == GAMES then
		save_game(win, false)
		fullscreen(win, "unset")
		local id = workspaces.first_empty()
		if id then
			move_window(win, id, true)
		end
		notify("Removed: " .. win.initial_title)
		return
	end

	save_game(win, true)
	local game = windows_on(GAMES)[1]
	if game then
		fullscreen(game, "unset")
		move_window(game, win.workspace.id or win.workspace.addressable_name, false)
		notify("Swapped: " .. win.initial_title .. " in, " .. game.initial_title .. " out")
	else
		notify("Added: " .. win.initial_title)
	end
	move_to_games(win)
end

local function show_heroic(win)
	hl.dispatch(hl.dsp.focus({ window = "address:" .. win.address }))
	if win.workspace.name ~= HEROIC then
		move_window(win, "name:" .. HEROIC, true)
	end
	if win.fullscreen ~= 2 then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen" }))
	end
end

local heroic_timeout -- Set while waiting for Heroic to open

local function launch_heroic()
	if heroic_timeout then
		return
	end
	workspaces.notify("Heroic", "Starting Heroic...", "sports_esports")
	hl.exec_cmd(HEROIC_LAUNCH)
	heroic_timeout = hl.timer(function()
		heroic_timeout = nil
		workspaces.notify("Heroic", "Heroic did not open", "sports_esports")
	end, { timeout = 15000, type = "oneshot" })
end

-- SUPER + H and the controller's home button. Global, because
-- scripts/controller-home.py calls it through hyprctl.
function toggle_heroic()
	local name = current_name()
	if name == GAMES and workspaces.close_special() then
		return
	end

	-- On the other monitor, while the main one shows games or Heroic: go there
	local games = hl.get_workspace("name:" .. GAMES)
	local main = games and games.monitor
	local shown = main and main.active_workspace and main.active_workspace.name
	if main and not main.focused and (shown == GAMES or shown == HEROIC) then
		focus_workspace(shown)
		return
	end

	if name == HEROIC then
		show_games()
	elseif name ~= GAMES and #windows_on(GAMES) > 0 then
		focus_workspace(GAMES)
	else
		local heroic = hl.get_windows({ class = HEROIC_CLASS })[1]
		if heroic then
			show_heroic(heroic)
		else
			launch_heroic()
		end
	end
end

-- -----------------------------------------------------------------------------
-- Events
-- -----------------------------------------------------------------------------

hl.on("window.open", function(win)
	if not win then
		return
	end
	if heroic_timeout and win.initial_class == HEROIC_CLASS then
		heroic_timeout:set_enabled(false)
		heroic_timeout = nil
		show_heroic(win)
	elseif is_saved(win) then
		if #windows_on(GAMES) == 0 then
			move_to_games(win)
		elseif win.workspace and win.workspace.name == GAMES then
			fullscreen(win, "set") -- opened there, such as after its launcher
		end
	end
end)

-- Leave games or heroic once its last window has closed
hl.on("window.close", function()
	hl.timer(function()
		local name = current_name()
		if (name == GAMES or name == HEROIC) and #windows_on(name) == 0 then
			go_back("any")
		end
	end, { timeout = 300, type = "oneshot" })
end)

-- -----------------------------------------------------------------------------
-- Keybinds
-- -----------------------------------------------------------------------------

-- SUPER + G: tap switches to games and back, hold opens the recorder. Letting go
-- of either key ends a tap. A release bind would miss Super being let go first,
-- so this checks every POLL_MS whether both are still down.
local POLL_MS = 15
local hold

local function held(...)
	for _, key in ipairs({ ... }) do
		if hl.is_key_down(key) then
			return true
		end
	end
	return false
end

hl.bind("SUPER + G", function()
	if hold then
		return
	end
	local waited = 0
	hold = hl.timer(function()
		waited = waited + POLL_MS
		local tap = not (held("g", "G") and held("Super_L", "Super_R"))
		if tap or waited >= HOLD_MS then
			hold:set_enabled(false)
			hold = nil
			if tap then
				toggle_games()
			else
				hl.exec_cmd("gsr-ui-cli toggle-show")
			end
		end
	end, { timeout = POLL_MS, type = "repeat" })
end)

hl.bind("SUPER + H", toggle_heroic)
hl.bind("SUPER + ALT + G", function()
	without_switch_animation(edit_games)
end)
