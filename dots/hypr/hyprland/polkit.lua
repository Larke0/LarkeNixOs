-- /etc/nixos/dots/hypr/hyprland/polkit.lua
-- Polkit password prompts. Caelestia's (modules/caelestia-polkit.patch) is the
-- one in use: at the end is the submap it switches to while it's open.
-- The rest is for when GNOME's prompt is started by hand instead: when it
-- opens, a toast says what is asking for root.
-- The title names the app asking: polkitd tells the prompt agent which process
-- asks, and the polkit-asker service (system/desktop.nix) writes it down, so
-- this walks up from that process past shells and wrappers (a terminal, if you
-- typed it yourself). Without it, it starts from the newest run0 or pkexec.
-- The text is run0's --description, else the prompt's message, else the command.
-- Claude's run0 calls have a unit named claude-..., and a description listing
-- what they do.

local AGENT_CLASS = "polkit-gnome-authentication-agent-1"
local ASKER_FILE = "/run/polkit-asker/asker"
-- How long to give polkit-asker to write the file, and how old it can be
local WAIT_MS, FRESH_S = 200, 10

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

-- The pid and message polkit-asker wrote, if it wrote them just now
local function recorded_asker()
	local raw = read_file(ASKER_FILE)
	if not raw then
		return nil
	end
	local time, pid, message = raw:match("^(%d+)\n(%d*)\n([^\n]*)\n")
	if not time or os.time() - tonumber(time) > FRESH_S then
		return nil
	end
	-- jq's @tsv escapes these
	message = message:gsub("\\t", "\t"):gsub("\\n", " "):gsub("\\\\", "\\")
	pid = tonumber(pid)
	return pid ~= 0 and pid or nil, message ~= "" and message or nil
end

-- The pid of the newest run0 or pkexec, or nil
local function newest_run0()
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
local STOP = {
	Hyprland = true, ["start-hyprland"] = true, systemd = true, sddm = true,
	["sddm-helper"] = true,
}

-- "/nix/store/...-foo/bin/.foo-wrapped" -> "foo"
local function clean(name)
	name = name:match("[^/]*$"):gsub("^%.", ""):gsub("%-wrapped$", "")
	return name
end

local function name_of(args)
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

-- Walks up from pid: the app, and the arguments of a run0 or pkexec on the way
local function walk(pid)
	local via
	for _ = 1, 32 do
		if not pid or pid <= 1 then
			return nil, via
		end
		local args = cmdline(pid)
		local name = name_of(args)
		if not name or STOP[name] then
			return nil, via
		end
		if (name == "run0" or name == "pkexec") and not via then
			via = args
		end
		if not SKIP[name] then
			return name:sub(1, 1):upper() .. name:sub(2), via
		end
		pid = parent(pid)
	end
	return nil, via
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

local function toast()
	local pid, message = recorded_asker()
	local run0 = newest_run0()
	pid = pid or run0
	local app, via = walk(pid)
	-- pkexec asks for its parent, so it isn't on the way up: take it if it's a child
	if not via and run0 and (run0 == pid or parent(run0) == pid) then
		via = cmdline(run0)
	end

	local title = app and (app .. " is asking for root") or "An app is asking for root"
	local unit = via and option(via, "unit")
	if unit and unit:match("^claude%-") then
		title = "Claude is asking for root"
	end
	local body = via and option(via, "description") or message
		or (via and #via > 1 and table.concat(via, " ", 2))
		or "See the password prompt for what it's for"

	hl.exec_cmd("caelestia shell ipc toaster info " .. quote(title) .. " " .. quote(body)
		.. " admin_panel_settings || notify-send -a Polkit -i admin_panel_settings "
		.. quote(title) .. " " .. quote(body))
end

hl.on("window.open", function(win)
	if not win or win.initial_class ~= AGENT_CLASS then
		return
	end
	-- polkit-asker writes the file as the prompt opens: give it a moment
	hl.timer(toast, { timeout = WAIT_MS, type = "oneshot" })
end)

-- Caelestia's prompt switches to this submap while it's open, so keybinds can't
-- move workspaces or open apps behind it. Escape leaves it, in case the shell
-- stops with the prompt open. It still reaches the prompt, which it cancels.
hl.define_submap("polkit", function()
	hl.bind("Escape", hl.dsp.submap("reset"), { non_consuming = true })
end)
