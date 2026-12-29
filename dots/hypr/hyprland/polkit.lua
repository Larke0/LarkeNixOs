-- /etc/nixos/dots/hypr/hyprland/polkit.lua
-- When a polkit password prompt opens, a toast says what is asking for root. It
-- reads the newest run0 or pkexec process: run0's --description, or else its
-- command. The title names the app that started it, found by walking up its
-- parents past shells and wrappers (a terminal, if you typed it yourself).
-- Claude's run0 calls have a unit named claude-..., and a description listing
-- what they do.

local AGENT_CLASS = "polkit-gnome-authentication-agent-1"

local function quote(s)
	return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function read_file(path)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	local data = file:read("*a")
	file:close()
	return data
end

local function cmdline(pid)
	local raw = read_file("/proc/" .. pid .. "/cmdline")
	if not raw then
		return nil
	end
	local args = {}
	for arg in raw:gmatch("([^%z]*)%z") do
		args[#args + 1] = arg
	end
	return args
end

local function parent(pid)
	local stat = read_file("/proc/" .. pid .. "/stat")
	-- The name in brackets can hold spaces, so read after its closing bracket
	return stat and tonumber(stat:match("%) %S+ (%d+)"))
end

-- The pid of the newest run0 or pkexec, or nil
local function asker_pid()
	local p = io.popen("pgrep -n -x 'run0|pkexec'")
	if not p then
		return nil
	end
	local pid = tonumber(p:read("*l"))
	p:close()
	return pid
end

-- Processes that only pass the request on, so the app is further up
local SKIP = {
	run0 = true, pkexec = true, sudo = true, doas = true, env = true,
	bash = true, sh = true, dash = true, zsh = true, fish = true, nu = true,
	timeout = true, nohup = true, setsid = true, xargs = true, script = true,
	["systemd-run"] = true, rebuild = true, nixgit = true, npush = true,
}
local INTERPRETERS = { node = true, bun = true, deno = true, perl = true, ruby = true }
-- Where to stop: the session itself, not an app
local STOP = { Hyprland = true, ["start-hyprland"] = true, systemd = true, sddm = true, ["sddm-helper"] = true }

-- "/nix/store/...-foo/bin/.foo-wrapped" -> "foo"
local function clean(name)
	name = name:match("[^/]*$"):gsub("^%.", ""):gsub("%-wrapped$", "")
	return name
end

local function name_of(pid)
	local args = cmdline(pid)
	if not args or not args[1] or args[1] == "" then
		return nil
	end
	local name = clean(args[1])
	-- For a script, name the script, not node or python
	if (INTERPRETERS[name] or name:match("^python")) and args[2] and args[2]:sub(1, 1) ~= "-" then
		name = clean(args[2]):gsub("%.[%a]+$", "")
	end
	return name
end

-- The app the run0 or pkexec came from, or nil
local function asker_app(pid)
	for _ = 1, 32 do
		pid = parent(pid)
		if not pid or pid <= 1 then
			return nil
		end
		local name = name_of(pid)
		if not name or STOP[name] then
			return nil
		end
		if not SKIP[name] then
			return name:sub(1, 1):upper() .. name:sub(2)
		end
	end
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
	local pid = asker_pid()
	local args = pid and cmdline(pid)
	if args and #args > 0 then
		local unit = option(args, "unit")
		local app = asker_app(pid)
		if unit and unit:match("^claude%-") then
			title = "Claude is asking for root"
		elseif app then
			title = app .. " is asking for root"
		end
		body = option(args, "description") or table.concat(args, " ", 2)
	end
	hl.exec_cmd("caelestia shell ipc toaster info " .. quote(title) .. " " .. quote(body)
		.. " admin_panel_settings || notify-send -a Polkit -i admin_panel_settings "
		.. quote(title) .. " " .. quote(body))
end)
