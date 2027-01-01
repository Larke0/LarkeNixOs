-- /etc/nixos/dots/hypr/hyprland/gameworkspace.lua
-- Games get their own workspace, "games", and Steam Big Picture gets
-- "bigpicture". Both live on the main monitor. The games to put there are saved
-- per machine in ~/.local/state/hypr/games.tsv, one "class<TAB>title" per line,
-- and SUPER + ALT + G edits that list. Both always have a fullscreen window, see
-- "Fullscreen" below.

local workspaces = require("hyprland/workspaces")
local looks = require("hyprland/looks")

local STATE_DIR = os.getenv("HOME") .. "/.local/state/hypr"
local STATE_FILE = STATE_DIR .. "/games.tsv"
local GAMES, BIG_PICTURE = "games", "bigpicture"
-- Steam's normal windows have the same class, so only the title tells them apart
local STEAM_CLASS = "steam"
local BIG_PICTURE_TITLE = "Steam Big Picture Mode"
-- Also starts Steam if it isn't open
local BIG_PICTURE_LAUNCH = "steam steam://open/bigpicture"
local LAUNCH_TIMEOUT_MS = 60000 -- Steam can take a while to start
local HOLD_MS = 500
-- Switching to and from games and bigpicture, however you do it, uses this
-- instead of the usual workspace animation
local GAMES_STYLE = "fade"

for _, name in ipairs({ GAMES, BIG_PICTURE }) do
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
-- bigpicture, "any" is only never games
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
	if ws.name ~= BIG_PICTURE then
		last.normal = ws.name
	end
end

hl.on("workspace.active", remember)
remember(hl.get_active_workspace())

-- -----------------------------------------------------------------------------
-- Switch animations
-- -----------------------------------------------------------------------------

-- Hyprland has separate settings for the workspace coming in (workspacesIn) and
-- the one going out (workspacesOut). Going to games or bigpicture, the workspace you
-- leave stays as it is while games comes in over it. Leaving them, the workspace
-- you go to is there at once while games goes out over it.
--
-- Hyprland reads the style when a switch starts, but the curve on every frame.
-- So the switches this file and workspaces.lua make set their curves just
-- before, and the curves for leaving are set while games or bigpicture is shown, for
-- other ways out. After a switch, the next ones wait SETTLE_MS, so the curves
-- don't change while it plays.
--
-- Between the two, games is always the one on top: from bigpicture it comes in over
-- it, and to bigpicture it goes out over it. See raise_games for how it stays on top.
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

-- Hyprland slides by which number is higher, so wrapping around from 10 to 1 would
-- look like going back. This slides in a set direction instead.
local function wrap_specs(side)
	local specs = { usual_spec("workspacesIn", true), usual_spec("workspacesOut", true) }
	for _, spec in ipairs(specs) do
		spec.style = "slide " .. side
	end
	return specs
end

local MODES = {
	wrap_next = wrap_specs("bottom"), -- The new one comes in from the bottom
	wrap_previous = wrap_specs("top"),
	normal = { usual_spec("workspacesIn", true), usual_spec("workspacesOut", true) },
	entering = { games_spec("workspacesIn", "games_fade"), games_spec("workspacesOut", "games_hold") },
	leaving = { games_spec("workspacesIn", "games_jump"), games_spec("workspacesOut", "games_fade") },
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
	return ws ~= nil and (ws.name == GAMES or ws.name == BIG_PICTURE)
end

local function settled_mode(monitor)
	if paused then
		return "paused"
	end
	return on_games(monitor) and "leaving" or "normal"
end

-- During a switch, Hyprland draws fullscreen and maximized windows in stacking
-- order, whichever workspace they're on, and opening or clicking a window raises
-- it. So this puts the windows of the workspace called name back over those of the
-- others, except the workspace called above_ok, which can stay over it.
-- It raises the fullscreen window and what's over it, such as a game's popups, in
-- the same order, and only if needed, because raising can show hidden popups.
local function raise_over(name, above_ok)
	local windows, covered = {}, false
	for _, win in ipairs(hl.get_windows() or {}) do -- From bottom to top
		local ws = win.workspace and win.workspace.name
		if ws == name then
			if #windows > 0 or win.fullscreen == 2 then
				windows[#windows + 1] = win.address
			end
		elseif #windows > 0 and ws ~= above_ok and (win.fullscreen or 0) ~= 0 then
			covered = true
		end
	end
	if covered then
		for _, address in ipairs(windows) do
			hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = "address:" .. address }))
		end
	end
end

-- Normal workspaces at the bottom, then bigpicture, then games
local function raise_games()
	raise_over(BIG_PICTURE, GAMES)
	raise_over(GAMES)
end

local function settle_later()
	if settle_timer then
		settle_timer:set_enabled(false)
	end
	settle_timer = hl.timer(function()
		settle_timer = nil
		set_mode(settled_mode())
		if on_games() then
			raise_games() -- For other ways out
		end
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

-- wrap: see before_switch in workspaces.lua
prepare_switch = function(to, wrap)
	if paused then
		return
	end
	local from = current_name()
	local leaving = from == GAMES or from == BIG_PICTURE
	if to == GAMES or (to == BIG_PICTURE and from ~= GAMES) then
		set_mode("entering")
	else
		set_mode(leaving and "leaving" or wrap and "wrap_" .. wrap or "normal")
	end
	if leaving or to == GAMES or to == BIG_PICTURE then
		raise_games()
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
	if name == BIG_PICTURE and #windows_on(BIG_PICTURE) == 0 then
		name = last.normal
	end
	if name then
		return name
	end
	local games = hl.get_workspace("name:" .. GAMES)
	local ws = games and hl.get_last_workspace(games.monitor)
	if ws and not ws.special and ws.name ~= GAMES and ws.name ~= BIG_PICTURE then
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
-- Cursor
-- -----------------------------------------------------------------------------

-- Focusing a window can put the cursor in the middle of it, which is in the way
-- with a controller. So the Home button's shortcuts hide it until the mouse moves.
-- Hyprland moves it in single jumps, and a mouse keeps moving it, so it has to be
-- somewhere else CURSOR_MOVES times in a row.
local CURSOR_POLL_MS = 50
local CURSOR_MOVES = 3
local cursor_timer -- Set while it's hidden

local function hide_cursor()
	if cursor_timer then
		return
	end
	hl.config({ cursor = { invisible = true } })
	local last = hl.get_cursor_pos()
	local moves = 0
	cursor_timer = hl.timer(function()
		local pos = hl.get_cursor_pos()
		local moved = pos and last and (pos.x ~= last.x or pos.y ~= last.y)
		moves = moved and moves + 1 or 0
		last = pos
		if moves >= CURSOR_MOVES then
			cursor_timer:set_enabled(false)
			cursor_timer = nil
			hl.config({ cursor = { invisible = false } })
		end
	end, { timeout = CURSOR_POLL_MS, type = "repeat" })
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
	if name == GAMES or name == BIG_PICTURE then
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

local function is_big_picture(win)
	return win.initial_class == STEAM_CLASS and win.initial_title == BIG_PICTURE_TITLE
end

local function steam_windows()
	local windows = {}
	for _, win in ipairs(hl.get_windows({ class = STEAM_CLASS }) or {}) do
		if win.initial_class == STEAM_CLASS then
			windows[#windows + 1] = win
		end
	end
	return windows
end

local function find_big_picture()
	for _, win in ipairs(steam_windows()) do
		if is_big_picture(win) then
			return win
		end
	end
end

local function show_big_picture(win)
	workspaces.close_special() -- Or Big Picture would open behind it
	prepare_switch(win.workspace.name)
	hl.dispatch(hl.dsp.focus({ window = "address:" .. win.address }))
	if win.workspace.name ~= BIG_PICTURE then
		prepare_switch(BIG_PICTURE)
		move_window(win, "name:" .. BIG_PICTURE, true)
	end
	if win.fullscreen ~= 2 then
		local window = "address:" .. win.address
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = window }))
	end
end

local launch_timeout -- Set while waiting for Big Picture to open
local update_focus_on_activate -- Defined in "Focus" below

local function launch_big_picture()
	if launch_timeout then
		return
	end
	workspaces.notify("Steam", "Starting Big Picture...", "sports_esports")
	launch_timeout = hl.timer(function()
		launch_timeout = nil
		update_focus_on_activate()
		workspaces.notify("Steam", "Big Picture did not open", "sports_esports")
	end, { timeout = LAUNCH_TIMEOUT_MS, type = "oneshot" })
	update_focus_on_activate()
	hl.exec_cmd(BIG_PICTURE_LAUNCH)
end

local function switch_big_picture()
	local name = current_name()
	if name == GAMES and workspaces.close_special() then
		return
	end

	-- On the other monitor, while the main one shows games or Big Picture: go there
	local games = hl.get_workspace("name:" .. GAMES)
	local main = games and games.monitor
	local shown = main and main.active_workspace and main.active_workspace.name
	if main and not main.focused and (shown == GAMES or shown == BIG_PICTURE) then
		focus_workspace(shown)
		return
	end

	if name == BIG_PICTURE then
		show_games()
	elseif name ~= GAMES and #windows_on(GAMES) > 0 then
		show_games()
	else
		local big_picture = find_big_picture()
		if big_picture then
			show_big_picture(big_picture)
		else
			launch_big_picture()
		end
	end
end

-- SUPER + H and the controller's home button. Global, because
-- scripts/controller-home.py calls it through hyprctl.
function toggle_big_picture()
	hide_cursor()
	with_cooldown(switch_big_picture)
end

-- Closes everything on the games workspace. force: kill it instead of asking it
-- to close. Global, because the Steam plugin in modules/steam-one-game and the
-- recorder's overlay (modules/recorder/Content.qml in Caelestia) call it through
-- hyprctl.
function close_games(force)
	for _, win in ipairs(windows_on(GAMES)) do
		local window = "address:" .. win.address
		if force then
			hl.dispatch(hl.dsp.window.kill({ window = window }))
		else
			hl.dispatch(hl.dsp.window.close({ window = window }))
		end
	end
end

-- -----------------------------------------------------------------------------
-- Focus
-- -----------------------------------------------------------------------------

-- While you're on games or bigpicture (the focused monitor shows it):
--   - Apps that ask for focus, such as a password prompt, don't get it or pull
--     the cursor. Hyprland only marks them urgent.
--   - New windows open without focus, also on the other monitor.
-- Windows on games or bigpicture, such as the game, still get it. So does the screen
-- share picker.
local FOCUS_ON_ACTIVATE = hl.get_config("misc.focus_on_activate") == true
local no_initial_focus = hl.window_rule({
	match = { class = "negative:^(hyprland-share-picker)$" },
	no_initial_focus = true,
	enabled = false,
})
local focus_locked = false

-- Also off while Big Picture opens: Steam first asks for focus for its normal
-- window, which would switch to that window's workspace
update_focus_on_activate = function()
	hl.config({ misc = { focus_on_activate = FOCUS_ON_ACTIVATE and not focus_locked and not launch_timeout } })
end

-- monitor: the one to check, nil for the focused one
local function update_focus_lock(monitor)
	local locked = on_games(monitor)
	if locked == focus_locked then
		return
	end
	focus_locked = locked
	update_focus_on_activate()
	no_initial_focus:set_enabled(locked)
end

hl.on("workspace.active", function()
	update_focus_lock()
end)
-- Hyprland sends monitor.focused before it has that monitor as focused, so that
-- event passes it
hl.on("monitor.focused", update_focus_lock)
update_focus_lock()

-- Tells the Steam plugin in modules/steam-background-input whether Steam has the
-- focus, for Big Picture to ignore the controller while it doesn't
local STEAM_FOCUSED_FILE = (os.getenv("XDG_RUNTIME_DIR") or "/run/user/1000") .. "/steam-focused"
local steam_focused

local function update_steam_focused(win)
	local focused = win ~= nil and win.initial_class == STEAM_CLASS
	if focused == steam_focused then
		return
	end
	local file = io.open(STEAM_FOCUSED_FILE, "w")
	if file then
		file:write(focused and "yes" or "no", "\n")
		file:close()
		steam_focused = focused
	end
end

hl.on("window.active", update_steam_focused)
update_steam_focused(hl.get_active_window()) -- After the config reloads too

-- Whether win is on the games or bigpicture you're on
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

-- New windows that open on games or bigpicture. Only games belong there, so:
--   - Windows Steam starts (launchers, loading screens, games) go to games.
--   - Steam's normal windows go back to where they were, see below.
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
	if ws ~= GAMES and ws ~= BIG_PICTURE then
		return
	end
	for _, w in ipairs(windows_on(ws)) do
		if w.address ~= win.address and (w.fullscreen or 0) ~= 0 then
			fullscreen_before.modes[w.address] = { internal = w.fullscreen, client = w.fullscreen_client or 0 }
		end
	end
end)

local setting_timer

-- Moves a new window off games or bigpicture, from window.open. First it puts the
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

-- Steam closes its normal windows when Big Picture opens, and opens them again
-- on the current workspace when it closes. steam_home is the workspace they were
-- on, to put them back there. It's kept until STEAM_RETURN_MS after Big Picture
-- closes, because they open one after the other.
local STEAM_RETURN_MS = 5000
local steam_home, steam_home_timer

local function keep_steam_home()
	if steam_home_timer then
		steam_home_timer:set_enabled(false)
		steam_home_timer = nil
	end
end

-- The workspace of one of Steam's normal windows, nil for other windows
local function steam_workspace(win)
	if not win or win.initial_class ~= STEAM_CLASS or is_big_picture(win) then
		return nil
	end
	local name = win.workspace and win.workspace.name
	return name ~= GAMES and name ~= BIG_PICTURE and name or nil
end

-- The normal windows can close just before Big Picture opens or just after, so
-- this keeps where the last ones closed, for up to CLOSED_SECONDS
local CLOSED_SECONDS = 2
local steam_closed

local function note_steam_closed(win)
	local name = steam_workspace(win)
	if not name then
		return
	end
	local now = os.time()
	local main = win.initial_title == "Steam"
	-- The main window decides, over others such as the friends list
	if main or not (steam_closed and steam_closed.main and now - steam_closed.at <= CLOSED_SECONDS) then
		steam_closed = { name = name, main = main, at = now }
	end
end

-- From window.open for Big Picture
local function remember_steam_home()
	keep_steam_home()
	steam_home = nil
	if steam_closed and os.time() - steam_closed.at <= CLOSED_SECONDS then
		steam_home = steam_closed.name
		if steam_closed.main then
			return
		end
	end
	for _, win in ipairs(steam_windows()) do
		local name = steam_workspace(win)
		if name then
			steam_home = name
			if win.initial_title == "Steam" then
				return
			end
		end
	end
end

local function forget_steam_home_later()
	if steam_home and not steam_home_timer and not find_big_picture() then
		steam_home_timer = hl.timer(function()
			steam_home_timer = nil
			steam_home = nil
		end, { timeout = STEAM_RETURN_MS, type = "oneshot" })
	end
end

-- The processes Steam's games start from. Its windows belong to steamwebhelper,
-- which Steam starts, as it does the games
local function steam_pids(except)
	local pids = pids_of(steam_windows(), except)
	local parents = {}
	for pid in pairs(pids) do
		parents[#parents + 1] = parent_pid(pid)
	end
	for _, pid in ipairs(parents) do
		if pid > 1 then
			pids[pid] = true
		end
	end
	return pids
end

-- Returns whether it moves the window
local function sort_new_window(win)
	local ws = win.workspace and win.workspace.name
	if is_big_picture(win) then
		return false
	end

	local steam = win.initial_class == STEAM_CLASS
	local home = steam and steam_home
	if home == ws or (not home and ws ~= GAMES and ws ~= BIG_PICTURE) then
		return false
	end

	if not steam then
		if started_by(win.pid, steam_pids(win)) then
			if ws == BIG_PICTURE then
				move_off(win, "name:" .. GAMES, current_name() == BIG_PICTURE)
				return true
			end
			return false
		end

		if started_by(win.pid, pids_of(windows_on(ws), win)) then
			return false
		end
	end

	-- Where SUPER + G goes back to
	local name = home or back_workspace("normal")
	local back
	if name and name:match("^special") then
		back = name
	else
		back = name and (tonumber(name) or "name:" .. name) or workspaces.first_empty()
	end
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
	if is_big_picture(win) then
		remember_steam_home()
	end
	if launch_timeout and is_big_picture(win) then
		launch_timeout:set_enabled(false)
		launch_timeout = nil
		show_big_picture(win)
		update_focus_on_activate()
	elseif is_saved(win) then
		local ws = win.workspace and win.workspace.name
		if #windows_on(GAMES) == 0 or ws == BIG_PICTURE then
			move_to_games(win)
		elseif ws == GAMES then
			fullscreen(win, "set") -- opened there, such as after its launcher
			moved = false
		end
	else
		moved = sort_new_window(win)
	end

	-- Windows that stay on the games or bigpicture you're on still get focus, once
	-- they have opened
	if focus_locked and not moved and on_shown_games(win) then
		hl.timer(function()
			if hl.get_window("address:" .. win.address) then
				hl.dispatch(hl.dsp.focus({ window = "address:" .. win.address }))
			end
		end, { timeout = 1, type = "oneshot" })
	end
end)

-- Leave games or bigpicture once its last window has closed
hl.on("window.close", function(win)
	note_steam_closed(win)
	hl.timer(function()
		forget_steam_home_later()
		local name = current_name()
		if (name == GAMES or name == BIG_PICTURE) and #windows_on(name) == 0 then
			go_back("any")
		end
	end, { timeout = 300, type = "oneshot" })
end)

-- -----------------------------------------------------------------------------
-- Fullscreen
-- -----------------------------------------------------------------------------

-- Keeps a window fullscreen on games and on bigpicture, whatever turned it off:
-- a new window, the game itself or a keybind. If there are more windows, it's the
-- one used last, so a launcher or popup isn't hidden behind the game. Floating
-- windows are left alone, unless they're a saved game or fill most of the screen.
local FULLSCREEN_WAIT_MS = 200 -- For windows that are still opening or moving
-- A window that keeps turning it off would flicker, so this stops after
-- FULLSCREEN_TRIES in a row, until nothing has changed for FULLSCREEN_RESET_MS
local FULLSCREEN_TRIES = 5
local FULLSCREEN_RESET_MS = 3000
local fullscreen_timer, fullscreen_reset
local fullscreen_tries = 0

local function fills_screen(win)
	local monitor, size = win.monitor, win.size
	return monitor ~= nil
		and size.x >= monitor.width / monitor.scale * 0.9
		and size.y >= monitor.height / monitor.scale * 0.9
end

-- The window to make fullscreen, nil if there is none or one already is
local function needs_fullscreen(name)
	local found
	for _, win in ipairs(windows_on(name)) do
		if win.fullscreen == 2 then
			return nil
		end
		local fits
		if name == BIG_PICTURE then
			fits = is_big_picture(win)
		else
			fits = not win.floating or is_saved(win) or fills_screen(win)
		end
		if fits and (not found or win.focus_history_id < found.focus_history_id) then
			found = win
		end
	end
	return found
end

local function keep_fullscreen()
	if fullscreen_timer then
		fullscreen_timer:set_enabled(false)
	end
	fullscreen_timer = hl.timer(function()
		fullscreen_timer = nil
		local game, big_picture = needs_fullscreen(GAMES), needs_fullscreen(BIG_PICTURE)
		if not (game or big_picture) or fullscreen_tries >= FULLSCREEN_TRIES then
			return
		end
		fullscreen_tries = fullscreen_tries + 1
		if game then
			fullscreen(game, "set")
		end
		if big_picture then
			local window = "address:" .. big_picture.address
			hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = window }))
		end
	end, { timeout = FULLSCREEN_WAIT_MS, type = "oneshot" })

	if fullscreen_reset then
		fullscreen_reset:set_enabled(false)
	end
	fullscreen_reset = hl.timer(function()
		fullscreen_reset = nil
		local stopped = fullscreen_tries >= FULLSCREEN_TRIES
		fullscreen_tries = 0
		if stopped then
			keep_fullscreen()
		end
	end, { timeout = FULLSCREEN_RESET_MS, type = "oneshot" })
end

for _, event in ipairs({
	"window.open",
	"window.close",
	"window.move_to_workspace",
	"window.fullscreen",
	"window.update_state",
	"workspace.active",
}) do
	hl.on(event, function()
		keep_fullscreen()
	end)
end
keep_fullscreen() -- After the config reloads too

-- -----------------------------------------------------------------------------
-- Recorder
-- -----------------------------------------------------------------------------

-- Tells scripts/game-recorder.sh when games gets its first window and loses its
-- last one, to turn replay on and off. Waits before saying it's empty, because a
-- launcher can close before its game opens.
local RECORDER_WAIT_MS = 500
local RECORDER_EMPTY_MS = 5000
local recorder_state, recorder_timer

local function update_recorder(waited)
	if recorder_timer then
		recorder_timer:set_enabled(false)
	end
	recorder_timer = hl.timer(function()
		recorder_timer = nil
		local state = #windows_on(GAMES) > 0 and "on" or "off"
		if state == recorder_state then
			return
		elseif state == "off" and not waited then
			update_recorder(true)
			return
		end
		recorder_state = state
		hl.exec_cmd("game-recorder games " .. state)
	end, { timeout = waited and RECORDER_EMPTY_MS or RECORDER_WAIT_MS, type = "oneshot" })
end

for _, event in ipairs({ "window.open", "window.close", "window.move_to_workspace" }) do
	hl.on(event, function()
		update_recorder()
	end)
end
update_recorder() -- After the config reloads too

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

-- The recorder's overlay doesn't take the keyboard's focus, so the game doesn't
-- pause or mute itself. While it's open, these keys go to it and not to the game.
local recorder_keys = {}
for key, name in pairs({
	Left = "Left",
	Right = "Right",
	Up = "Up",
	Down = "Down",
	Return = "Select",
	KP_Enter = "Select",
	Space = "Select",
	Escape = "Back",
}) do
	local arrow = name == key
	table.insert(recorder_keys, hl.bind(key, hl.dsp.global("caelestia:recorder" .. name), { repeating = arrow }))
end

-- Global, because the overlay (services/GameRecorder.qml in Caelestia) calls it
-- through hyprctl
function take_recorder_keys(take)
	for _, bind in ipairs(recorder_keys) do
		bind:set_enabled(take)
	end
end
take_recorder_keys(false)

-- In case Caelestia stops while it's open
hl.on("layer.closed", function(layer)
	if layer and layer.namespace == "caelestia-game-recorder" then
		take_recorder_keys(false)
	end
end)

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
				-- Only opens on games (services/GameRecorder.qml in Caelestia)
				hide_cursor()
				hl.exec_cmd("caelestia shell ipc gameRecorder toggle")
			end
		end
	end, { timeout = POLL_MS, type = "repeat" })
end)

hl.bind("SUPER + H", toggle_big_picture)
hl.bind("SUPER + ALT + G", function()
	without_switch_animation(edit_games)
end)
