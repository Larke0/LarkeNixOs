-- /etc/nixos/dots/hypr/hyprland/workspaces.lua
-- Ten workspaces per monitor. SUPER + 1 is the first one of the monitor you're on,
-- and scrolling wraps around inside its ten.

local M = {}

local PER_MONITOR = 10
-- Where each monitor's ten start. Monitors that aren't listed start at 1.
local FIRST = {
	["HDMI-A-1"] = 11,
}

-- -----------------------------------------------------------------------------
-- Helpers (gameworkspace.lua uses some of these too)
-- -----------------------------------------------------------------------------

-- Caelestia shows these as toasts (modules/caelestia-notifications.patch)
function M.notify(title, text, icon)
	local function quote(s)
		return "'" .. s:gsub("'", "'\\''") .. "'"
	end
	hl.exec_cmd("notify-send -a Hyprland -i " .. (icon or "info") .. " " .. quote(title) .. " " .. quote(text))
end

function M.first_workspace()
	local monitor = hl.get_active_monitor()
	return monitor and FIRST[monitor.name] or 1
end

-- First workspace of this monitor without windows, or nil if they're all in use
function M.first_empty()
	local first = M.first_workspace()
	for id = first, first + PER_MONITOR - 1 do
		local ws = hl.get_workspace(id)
		if not ws or ws.windows == 0 then
			return id
		end
	end
end

-- Runs just before each switch here, with the workspace it goes to (nil when it
-- isn't known). gameworkspace.lua sets it, to pick the switch animation. wrap is
-- "next" from the last one to the first, "previous" the other way, or nil.
function M.before_switch(_, _wrap) end

-- Hides the open special workspace. Returns whether there was one.
function M.close_special()
	local special = hl.get_active_special_workspace()
	if not special then
		return false
	end
	hl.dispatch(hl.dsp.workspace.toggle_special((special.name:gsub("^special:", ""))))
	return true
end

-- Goes to a workspace, or takes the focused window there
local function go(id, move, wrap)
	M.before_switch(id, wrap)
	if move then
		local win = hl.get_active_window()
		if win then
			hl.dispatch(hl.dsp.window.move({ workspace = id, follow = true, window = "address:" .. win.address }))
		end
		M.close_special()
	else
		M.close_special()
		hl.dispatch(hl.dsp.focus({ workspace = id }))
	end
end

-- -----------------------------------------------------------------------------
-- Actions
-- -----------------------------------------------------------------------------

-- The nth workspace of this monitor
local function go_to(n, move)
	return function()
		go(M.first_workspace() + n - 1, move)
	end
end

-- The next (1) or previous (-1) one, wrapping around
local function step(delta, move)
	return function()
		local first = M.first_workspace()
		local current = hl.get_active_workspace()
		local index = current and current.id and current.id - first
		if not index or index < 0 or index >= PER_MONITOR then
			-- On a named workspace such as games: start from the edge
			index = delta > 0 and -1 or 0
		end
		local target = index + delta
		local wrap
		if target >= PER_MONITOR then
			wrap = "next"
		elseif target < 0 then
			wrap = "previous"
		end
		go(first + target % PER_MONITOR, move, wrap)
	end
end

-- Scrolling over the workspaces in Caelestia's bar. Global, because
-- modules/caelestia-workspace-scroll.patch calls it through Hyprland's socket.
function step_workspace(delta)
	step(delta)()
end

local function go_to_empty(move)
	return function()
		local id = M.first_empty()
		if not id then
			M.notify("Hyprland", "No empty workspaces available")
			return
		end
		-- Moving a window that's already alone to a later workspace does nothing useful
		local current = hl.get_active_workspace()
		if move and current and current.id and id > current.id and current.windows <= 1
			and not hl.get_active_special_workspace() then
			return
		end
		go(id, move)
	end
end

-- -----------------------------------------------------------------------------
-- Keybinds
-- -----------------------------------------------------------------------------

for n = 1, PER_MONITOR do
	local key = tostring(n % 10) -- 10 is the 0 key
	hl.bind("SUPER + " .. key, go_to(n))
	hl.bind("SUPER + ALT + " .. key, go_to(n, true))
end

for dir, delta in pairs({ down = 1, up = -1 }) do
	hl.bind("SUPER + mouse_" .. dir, step(delta))
	hl.bind("SUPER + CTRL + " .. dir, step(delta))
	hl.bind("SUPER + ALT + mouse_" .. dir, step(delta, true))
	-- Only the workspaces that are open
	hl.bind("SUPER + SHIFT + mouse_" .. dir, function()
		M.before_switch(nil)
		hl.dispatch(hl.dsp.focus({ workspace = delta > 0 and "m+1" or "m-1" }))
	end)
end

-- Touchpad: three fingers up is the next one, down the previous. Hyprland's own
-- "workspace" gesture would follow your fingers, but it also goes to games and
-- bigpicture. "start" switches as soon as you swipe, not when you let go.
hl.gesture({ fingers = 3, direction = "up", action = { start = step(1) } })
hl.gesture({ fingers = 3, direction = "down", action = { start = step(-1) } })

hl.bind("SUPER + X", go_to_empty())
hl.bind("SUPER + ALT + X", go_to_empty(true))
hl.bind("SUPER + A", M.close_special)

return M
