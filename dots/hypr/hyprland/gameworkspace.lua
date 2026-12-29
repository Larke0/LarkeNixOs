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

-- Sets the curves for a switch to the workspace called to. Defined in "Switch
-- animations" below.
local prepare_switch

local function focus_workspace(name)
	prepare_switch(name)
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
	prepare_switch(GAMES)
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
-- Switch animations
-- -----------------------------------------------------------------------------

-- Hyprland has separate settings for the workspace coming in (workspacesIn) and
-- the one going out (workspacesOut). Going to games or heroic, the workspace you
-- leave stays as it is while games comes in over it. Leaving them, the workspace
-- you go to is there at once while games goes out over it.
--
-- Hyprland reads the style when a switch starts, but the curve on every frame.
-- So the switches this file and workspaces.lua make set their curves just
-- before, and the curves for leaving are set while games or heroic is shown, for
-- other ways out. After a switch, the next ones wait SETTLE_MS, so the curves
-- don't change while it plays.
--
-- Games are drawn over Heroic. So from heroic to games, games comes in over it.
-- From games to heroic, both fade with the same curve. Both fill the screen, so
-- little of the wallpaper shows through.
local SWITCH_SPEED = 4 -- In tenths of a second
local SETTLE_MS = 500
-- A new switch starts its fade from the beginning, so switching again halfway
-- makes games pop back in. SUPER + G, SUPER + H and the controller's home button
-- do nothing for this long after one of them.
local COOLDOWN_MS = SWITCH_SPEED * 100

hl.curve("games_fade", { type = "bezier", points = { { 0.25, 1 }, { 0.5, 1 } } })
-- Stays at the start until close to the end
hl.curve("games_hold", { type = "bezier", points = { { 1, 0 }, { 1, 0 } } })
-- Gets close to the end at once
hl.curve("games_jump", { type = "bezier", points = { { 0, 1 }, { 0, 1 } } })

local function games_spec(leaf, curve)
	return { leaf = leaf, enabled = true, speed = SWITCH_SPEED, bezier = curve, style = GAMES_STYLE }
end

local function usual_spec(leaf, enabled)
	local spec = {}
	for key, value in pairs(looks.workspaces) do
		spec[key] = value
	end
	spec.leaf = leaf
	spec.enabled = enabled
	return spec
end

local MODES = {
	normal = { usual_spec("workspacesIn", true), usual_spec("workspacesOut", true) },
	entering = { games_spec("workspacesIn", "games_fade"), games_spec("workspacesOut", "games_hold") },
	leaving = { games_spec("workspacesIn", "games_jump"), games_spec("workspacesOut", "games_fade") },
	crossfade = { games_spec("workspacesIn", "games_fade"), games_spec("workspacesOut", "games_fade") },
	-- SUPER + ALT + G
	paused = { usual_spec("workspacesIn", false), usual_spec("workspacesOut", false) },
}

local mode, paused, settle_timer

local function set_mode(name)
	if name == mode then
		return
	end
	mode = name
	for _, spec in ipairs(MODES[name]) do
		hl.animation(spec)
	end
end

-- monitor: the one to check, nil for the focused one
local function on_games(monitor)
	local ws = hl.get_active_workspace(monitor)
	return ws ~= nil and (ws.name == GAMES or ws.name == HEROIC)
end

local function settled_mode(monitor)
	if paused then
		return "paused"
	end
	return on_games(monitor) and "leaving" or "normal"
end

local function settle_later()
	if settle_timer then
		settle_timer:set_enabled(false)
	end
	settle_timer = hl.timer(function()
		settle_timer = nil
		set_mode(settled_mode())
	end, { timeout = SETTLE_MS, type = "oneshot" })
end

hl.on("workspace.active", settle_later)
-- Hyprland sends monitor.focused before it has that monitor as focused, so that
-- event passes it. Only focus moved, so nothing needs to settle, unless a switch
-- just started.
hl.on("monitor.focused", function(monitor)
	if not settle_timer then
		set_mode(settled_mode(monitor))
	end
end)
set_mode(settled_mode())

prepare_switch = function(to)
	if paused then
		return
	end
	local from = current_name()
	if to == GAMES or to == HEROIC then
		set_mode((to == HEROIC and from == GAMES) and "crossfade" or "entering")
	else
		set_mode((from == GAMES or from == HEROIC) and "leaving" or "normal")
	end
	settle_later()
end
workspaces.before_switch = prepare_switch

-- SUPER + G, SUPER + H and the controller's home button: runs fn, unless one of
-- them did under COOLDOWN_MS ago
local cooldown

local function with_cooldown(fn)
	if cooldown then
		return
	end
	cooldown = hl.timer(function()
		cooldown = nil
	end, { timeout = COOLDOWN_MS, type = "oneshot" })
	fn()
end

-- Runs fn with the workspace switch animation off. Window animations, such as
-- going fullscreen, still play. Hyprland skips a running animation to its end
-- only on its next frame, so it stays off for NO_SWITCH_ANIM_MS afterwards.
local NO_SWITCH_ANIM_MS = 150
local pause_timer

local function without_switch_animation(fn)
	if pause_timer then
		pause_timer:set_enabled(false)
	end
	paused = true
	set_mode("paused")
	local ok, err = pcall(fn)
	pause_timer = hl.timer(function()
		pause_timer = nil
		paused = false
		set_mode(settled_mode())
	end, { timeout = NO_SWITCH_ANIM_MS, type = "oneshot" })
	if not ok then
		error(err, 0)
	end
end

-- Where going back goes, as a workspace name: the last one used of that kind on
-- the main monitor. last is empty after a config reload, so then Hyprland's
-- previous workspace there, if it's a normal one.
local function back_workspace(kind)
	local name = last[kind]
	if name == HEROIC and #windows_on(HEROIC) == 0 then
		name = last.normal
	end
	if name then
		return name
	end
	local games = hl.get_workspace("name:" .. GAMES)
	local ws = games and hl.get_last_workspace(games.monitor)
	if ws and not ws.special and ws.name ~= GAMES and ws.name ~= HEROIC then
		return ws.name
	end
end

local function go_back(kind)
	local name = back_workspace(kind)
	if name then
		focus_workspace(name)
	else
		prepare_switch(nil)
		hl.dispatch(hl.dsp.focus({ workspace = "previous_per_monitor" }))
	end
end

-- -----------------------------------------------------------------------------
-- Actions
-- -----------------------------------------------------------------------------

local function show_games()
	if #windows_on(GAMES) > 0 then
		workspaces.close_special() -- Or games would open behind it
		focus_workspace(GAMES)
	else
		notify("No games open")
	end
end

-- SUPER + G: switch between the games workspace and where you were
local function switch_games()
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

local function toggle_games()
	with_cooldown(switch_games)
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
	workspaces.close_special() -- Or Heroic would open behind it
	prepare_switch(win.workspace.name)
	hl.dispatch(hl.dsp.focus({ window = "address:" .. win.address }))
	if win.workspace.name ~= HEROIC then
		prepare_switch(HEROIC)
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

local function switch_heroic()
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
		show_games()
	else
		local heroic = hl.get_windows({ class = HEROIC_CLASS })[1]
		if heroic then
			show_heroic(heroic)
		else
			launch_heroic()
		end
	end
end

-- SUPER + H and the controller's home button. Global, because
-- scripts/controller-home.py calls it through hyprctl.
function toggle_heroic()
	with_cooldown(switch_heroic)
end

-- -----------------------------------------------------------------------------
-- Focus
-- -----------------------------------------------------------------------------

-- While you're on games or heroic (the focused monitor shows it):
--   - Apps that ask for focus, such as a password prompt, don't get it or pull
--     the cursor. Hyprland only marks them urgent.
--   - New windows open without focus, also on the other monitor.
-- Windows on games or heroic, such as the game, still get it. So does the screen
-- share picker.
local FOCUS_ON_ACTIVATE = hl.get_config("misc.focus_on_activate") == true
local no_initial_focus = hl.window_rule({
	match = { class = "negative:^(hyprland-share-picker)$" },
	no_initial_focus = true,
	enabled = false,
})
local focus_locked = false

-- monitor: the one to check, nil for the focused one
local function update_focus_lock(monitor)
	local locked = on_games(monitor)
	if locked == focus_locked then
		return
	end
	focus_locked = locked
	hl.config({ misc = { focus_on_activate = FOCUS_ON_ACTIVATE and not locked } })
	no_initial_focus:set_enabled(locked)
end

hl.on("workspace.active", function()
	update_focus_lock()
end)
-- Hyprland sends monitor.focused before it has that monitor as focused, so that
-- event passes it
hl.on("monitor.focused", update_focus_lock)
update_focus_lock()

-- Whether win is on the games or heroic you're on
local function on_shown_games(win)
	return win and win.workspace and win.workspace.name == current_name()
end

hl.on("window.urgent", function(win)
	if focus_locked and FOCUS_ON_ACTIVATE and not win.active and on_shown_games(win) then
		hl.dispatch(hl.dsp.focus({ window = "address:" .. win.address }))
	end
end)

-- -----------------------------------------------------------------------------
-- Events
-- -----------------------------------------------------------------------------

-- New windows that open on games or heroic. Only games belong there, so:
--   - Windows Heroic starts (launchers, loading screens, games) go to games.
--   - Windows started by a window already on that workspace, such as a game's
--     own popups, stay.
--   - Others go to the workspace SUPER + G goes back to.

local function parent_pid(pid)
	local file = io.open("/proc/" .. pid .. "/stat", "r")
	if not file then
		return nil
	end
	local stat = file:read("*l")
	file:close()
	-- The process name in brackets can have spaces and brackets in it, so this
	-- reads after the last ")"
	return tonumber(stat and stat:match("%)%s+%S+%s+(%d+)[^)]*$"))
end

-- Whether pid is in pids, or was started by one of them
local function started_by(pid, pids)
	for _ = 1, 64 do
		if not pid or pid <= 1 then
			return false
		end
		if pids[pid] then
			return true
		end
		pid = parent_pid(pid)
	end
	return false
end

local function pids_of(windows, except)
	local pids = {}
	for _, w in ipairs(windows) do
		if w.address ~= except.address and w.pid and w.pid > 0 then
			pids[w.pid] = true
		end
	end
	return pids
end

-- Adding a tiled window to a workspace takes fullscreen away from the window it
-- opens over, before window.open. So window.open_early saves the fullscreen
-- state of the windows there, for move_off to put back.
local fullscreen_before = { owner = nil, modes = {} }

hl.on("window.open_early", function(win)
	fullscreen_before = { owner = win and win.address, modes = {} }
	local ws = win and win.workspace and win.workspace.name
	if ws ~= GAMES and ws ~= HEROIC then
		return
	end
	for _, w in ipairs(windows_on(ws)) do
		if w.address ~= win.address and (w.fullscreen or 0) ~= 0 then
			fullscreen_before.modes[w.address] = { internal = w.fullscreen, client = w.fullscreen_client or 0 }
		end
	end
end)

local setting_timer

-- Moves a new window off games or heroic, from window.open. First it puts the
-- fullscreen back, and has Hyprland open the window behind it, without focus:
-- right after window.open, Hyprland reads on_focus_under_fullscreen. Then it
-- moves the window, once it has opened, so focus never goes to it, which would
-- also switch to its new workspace.
local function move_off(win, workspace, follow)
	if fullscreen_before.owner == win.address then
		for address, modes in pairs(fullscreen_before.modes) do
			hl.dispatch(hl.dsp.window.fullscreen_state({
				internal = modes.internal,
				client = modes.client,
				action = "set",
				window = "address:" .. address,
			}))
		end
	end
	fullscreen_before = { owner = nil, modes = {} }

	if not setting_timer then
		local before = hl.get_config("misc.on_focus_under_fullscreen")
		hl.config({ misc = { on_focus_under_fullscreen = 0 } })
		setting_timer = hl.timer(function()
			setting_timer = nil
			hl.config({ misc = { on_focus_under_fullscreen = before } })
		end, { timeout = 1, type = "oneshot" })
	end

	hl.timer(function()
		if not hl.get_window("address:" .. win.address) then
			return -- Closed already
		end
		if follow then
			prepare_switch(GAMES)
		end
		move_window(win, workspace, follow)
	end, { timeout = 1, type = "oneshot" })
end

-- Returns whether it moves the window
local function sort_new_window(win)
	local ws = win.workspace and win.workspace.name
	if (ws ~= GAMES and ws ~= HEROIC) or win.initial_class == HEROIC_CLASS then
		return false
	end

	if started_by(win.pid, pids_of(hl.get_windows({ class = HEROIC_CLASS }), win)) then
		if ws == HEROIC then
			move_off(win, "name:" .. GAMES, current_name() == HEROIC)
			return true
		end
		return false
	end

	if started_by(win.pid, pids_of(windows_on(ws), win)) then
		return false
	end

	-- Where SUPER + G goes back to
	local name = back_workspace("normal")
	local back = name and (tonumber(name) or "name:" .. name) or workspaces.first_empty()
	if back then
		move_off(win, back, false)
		return true
	end
	return false
end

hl.on("window.open", function(win)
	if not win then
		return
	end
	local moved = true
	if heroic_timeout and win.initial_class == HEROIC_CLASS then
		heroic_timeout:set_enabled(false)
		heroic_timeout = nil
		show_heroic(win)
	elseif is_saved(win) then
		local ws = win.workspace and win.workspace.name
		if #windows_on(GAMES) == 0 or ws == HEROIC then
			move_to_games(win)
		elseif ws == GAMES then
			fullscreen(win, "set") -- opened there, such as after its launcher
			moved = false
		end
	else
		moved = sort_new_window(win)
	end

	-- Windows that stay on the games or heroic you're on still get focus, once
	-- they have opened
	if focus_locked and not moved and on_shown_games(win) then
		hl.timer(function()
			if hl.get_window("address:" .. win.address) then
				hl.dispatch(hl.dsp.focus({ window = "address:" .. win.address }))
			end
		end, { timeout = 1, type = "oneshot" })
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
