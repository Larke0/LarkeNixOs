-- ~/.config/hypr/hyprland/keybinds.lua
-- Corrected for Hyprland 0.55+

-- -----------------------------------------------------------------------------
-- Local Path & Variable Definitions
-- -----------------------------------------------------------------------------
local terminal = "kitty"
local fileManager = "nautilus --new-window"
local menu = "caelestia shell ipc call drawers toggle launcher"
local browser = "zen-twilight"

local function smart_maximize()
	local win = hl.get_active_window()
	if not win then
		return
	end

	-- Check if window is fullscreen/maximized
	local is_maxed = win.fullscreen == true or (type(win.fullscreen) == "number" and win.fullscreen > 0)

	if is_maxed then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
	elseif win.pinned then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
	elseif win.floating then
		hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
	else
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
	end
end

local scroll_disabled = false
local scroll_watchdog_timer = nil

local function enable_scroll()
	if not scroll_disabled then
		return
	end
	scroll_disabled = false
	if scroll_watchdog_timer then
		scroll_watchdog_timer:set_enabled(false)
	end
	hl.config({ input = { scroll_factor = 2 } })
end

local function disable_scroll()
	if scroll_disabled then
		return
	end
	scroll_disabled = true
	hl.config({ input = { scroll_factor = 0 } })

	if hl.timer then
		if not scroll_watchdog_timer then
			scroll_watchdog_timer = hl.timer(function()
				-- If Super_L is no longer reported as held, restore scrolling and stop timer
				local super_held = false
				if hl.is_key_down then
					local ok, down = pcall(hl.is_key_down, "Super_L")
					super_held = ok and down == true
				end
				if not super_held then
					enable_scroll()
				end
			end, { timeout = 1000, type = "repeat" })
		else
			scroll_watchdog_timer:set_enabled(true)
		end
	end
end

local function launch_menu()
	-- Ensures scroll is restored when the menu pops up
	hl.config({ input = { scroll_factor = 2 } })
	hl.dispatch(hl.dsp.exec_cmd(menu))
end

-- -----------------------------------------------------------------------------
-- 1. Core App Launchers & System Actions
-- -----------------------------------------------------------------------------
hl.bind("SUPER + T", hl.dsp.exec_cmd(terminal))
hl.bind("SUPER + W", hl.dsp.exec_cmd(browser))
hl.bind("SUPER + E", hl.dsp.exec_cmd(fileManager))
hl.bind("ALT + TAB", hl.dsp.window.cycle_next())
hl.bind("CTRL + SHIFT + Escape", hl.dsp.exec_cmd("kitty --class btop -e btop"))
hl.bind("SUPER + L", hl.dsp.exec_cmd("caelestia shell ipc lock lock"))
hl.bind("SUPER + Q", hl.dsp.window.close())
hl.bind("SUPER + SHIFT + Q", hl.dsp.exec_cmd("kill -9 $(hyprctl activewindow -j | jq .pid)"))

-- Clipboard & Screenshots
hl.bind("SUPER + V", hl.dsp.exec_cmd("caelestia clipboard pick"))
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd("caelestia screenshot region -e -c"))
hl.bind("Print", hl.dsp.exec_cmd("caelestia screenshot"))

-- Dynamic Application Menu (Triggers on left Super key release)
hl.bind("SUPER + SUPER_L", launch_menu, { release = true })

-- Scroll Sensitivity Mod Flags (No Timers)
hl.bind("SUPER_L", disable_scroll, { non_blocking = true, locked = true, transparent = true })
hl.bind("SUPER + SUPER_L", enable_scroll, { release = true, non_blocking = true, locked = true, transparent = true })

-- Replay Controls (scripts/game-recorder.sh). The overlay is on SUPER + G, in
-- gameworkspace.lua
hl.bind("SHIFT + ALT + F10", hl.dsp.exec_cmd("game-recorder replay toggle"))
hl.bind("ALT + F10", hl.dsp.exec_cmd("game-recorder replay save"))
hl.bind("ALT + F11", hl.dsp.exec_cmd("game-recorder replay save 60"))
hl.bind("ALT + F12", hl.dsp.exec_cmd("game-recorder replay save 600"))

-- Recording Controls
hl.bind("ALT + F9", hl.dsp.exec_cmd("game-recorder record toggle"))
hl.bind("ALT + F7", hl.dsp.exec_cmd("game-recorder record pause"))
hl.bind("CTRL + F9", hl.dsp.exec_cmd("game-recorder record toggle region"))
hl.bind("SHIFT + F9", hl.dsp.exec_cmd("game-recorder record toggle window"))

-- -----------------------------------------------------------------------------
-- 2. Directional Matrix (Focus, Move, Resize)
-- -----------------------------------------------------------------------------
local directions = {
	left = { rx = -25, ry = 0 },
	right = { rx = 25, ry = 0 },
	up = { rx = 0, ry = -25 },
	down = { rx = 0, ry = 25 },
}

for dir, res in pairs(directions) do
	hl.bind("SUPER + " .. dir, hl.dsp.focus({ direction = dir }))
	hl.bind("SUPER + ALT + " .. dir, hl.dsp.window.move({ direction = dir }))
	hl.bind("SUPER + SHIFT + " .. dir, hl.dsp.window.resize({ x = res.rx, y = res.ry, relative = true }))
end

-- Window Layout States
hl.bind("SUPER + ALT + F", hl.dsp.window.float({ action = "toggle" }))
hl.bind("SUPER + F", smart_maximize)
hl.bind("SUPER + SHIFT + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))

-- Interactive Mouse Drag Binds
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- -----------------------------------------------------------------------------
-- 3. Audio Controls & System Hardware Keys
-- -----------------------------------------------------------------------------
local hardware_keys = {
	{
		key = "XF86AudioRaiseVolume",
		cmd = "wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 && wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+",
		opts = { repeating = true },
	},
	{
		key = "XF86AudioLowerVolume",
		cmd = "wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 && wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-",
		opts = { repeating = true },
	},
	{
		key = "XF86AudioMute",
		cmd = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle",
		opts = {},
	},
	{
		key = "XF86AudioMicMute",
		cmd = "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle",
		opts = { repeating = true, locked = true },
	},
	{
		-- -n960: never below 1% of the laptop screen (96000), as 0 turns it off
		key = "XF86MonBrightnessUp",
		cmd = "brightnessctl -e4 -n960 set 5%+",
		opts = { repeating = true, locked = true },
	},
	{
		key = "XF86MonBrightnessDown",
		cmd = "brightnessctl -e4 -n960 set 5%-",
		opts = { repeating = true, locked = true },
	},
	{
		key = "XF86AudioNext",
		cmd = "playerctl next",
		opts = { locked = true },
	},
	{
		key = "XF86AudioPause",
		cmd = "playerctl play-pause",
		opts = { locked = true },
	},
	{
		key = "XF86AudioPlay",
		cmd = "playerctl play-pause",
		opts = { locked = true },
	},
	{
		key = "XF86AudioPrev",
		cmd = "playerctl previous",
		opts = { locked = true },
	},
}

for _, hw in ipairs(hardware_keys) do
	-- Falls back to an empty table {} if opts are not specified
	hl.bind(hw.key, hl.dsp.exec_cmd(hw.cmd), hw.opts or {})
end

-- -----------------------------------------------------------------------------
-- 4. Touchpad Gestures
-- -----------------------------------------------------------------------------
-- Three fingers up/down: switch workspace
hl.gesture({
	fingers = 3,
	direction = "vertical",
	action = "workspace",
})
