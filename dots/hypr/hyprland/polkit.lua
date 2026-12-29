-- /etc/nixos/dots/hypr/hyprland/polkit.lua
-- When a polkit password prompt opens, a toast says what is asking for root. It
-- reads the newest run0 or pkexec process: run0's --description, or else its
-- command. Claude's run0 calls have a unit named claude-..., and a description
-- listing what they do.

local AGENT_CLASS = "polkit-gnome-authentication-agent-1"

local function quote(s)
	return "'" .. s:gsub("'", "'\\''") .. "'"
end

-- The arguments of the newest run0 or pkexec, or nil
local function asker_args()
	local p = io.popen("pgrep -n -x 'run0|pkexec'")
	if not p then
		return nil
	end
	local pid = tonumber(p:read("*l"))
	p:close()
	local file = pid and io.open("/proc/" .. pid .. "/cmdline", "r")
	if not file then
		return nil
	end
	local raw = file:read("*a")
	file:close()
	local args = {}
	for arg in raw:gmatch("([^%z]*)%z") do
		args[#args + 1] = arg
	end
	return args
end

local function option(args, name)
	for i, arg in ipairs(args) do
		if arg:sub(1, #name + 3) == "--" .. name .. "=" then
			return arg:sub(#name + 4)
		elseif arg == "--" .. name then
			return args[i + 1]
		end
	end
end

hl.on("window.open", function(win)
	if not win or win.initial_class ~= AGENT_CLASS then
		return
	end
	local title, body = "An app is asking for root", "See the password prompt for what it's for"
	local args = asker_args()
	if args and #args > 0 then
		local unit = option(args, "unit")
		if unit and unit:match("^claude%-") then
			title = "Claude is asking for root"
		end
		body = option(args, "description") or table.concat(args, " ", 2)
	end
	hl.exec_cmd("caelestia shell ipc toaster info " .. quote(title) .. " " .. quote(body)
		.. " admin_panel_settings || notify-send -a Polkit -i admin_panel_settings "
		.. quote(title) .. " " .. quote(body))
end)
