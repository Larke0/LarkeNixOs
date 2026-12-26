-- /etc/nixos/dots/hypr/hyprland/specialWorkspaces.lua
-- Apps with their own special workspace, shown and hidden with SUPER + key.
--
-- To add one, copy a line below and change:
--   name     what to call the workspace
--   key      the shortcut, used with SUPER
--   open     the command that starts the app
--   class    the app's window class, or several: { "one", "two" }. With the app
--            open, this lists them:  hyprctl clients | grep class
--   title    (optional) also match windows that open with this exact title
--   preload  (optional) true opens it hidden after login

local apps = {
	{ name = "mixer", key = "M", open = "pwvucontrol", class = "com.saivert.pwvucontrol", preload = true },
	{ name = "discord", key = "D", open = "discord", class = "discord", title = "Discord" },
	{ name = "spotify", key = "S", open = "spotify", class = { "spotify", "Spotify" } },
	{
		name = "Whatsapp",
		key = "R",
		open = "flatpak run com.rtosta.zapzap",
		class = { "com.rtosta.zapzap", "org.telegram.desktop" },
	},
}

-- -----------------------------------------------------------------------------
-- Nothing below needs changing to add an app
-- -----------------------------------------------------------------------------

-- Matches exactly this text
local function exactly(text)
	return "^(" .. text:gsub("[%^%$%(%)%.%[%]%*%+%?{}|\\]", "\\%0") .. ")$"
end

local by_workspace = {}

for _, app in ipairs(apps) do
	local workspace = "special:" .. app.name
	by_workspace[workspace] = app

	hl.bind("SUPER + " .. app.key, hl.dsp.workspace.toggle_special(app.name))

	local classes = type(app.class) == "table" and app.class or { app.class }
	for _, class in ipairs(classes) do
		hl.window_rule({ match = { class = exactly(class) }, workspace = workspace })
		hl.window_rule({ match = { initial_class = exactly(class) }, workspace = workspace })
	end
	if app.title then
		hl.window_rule({ match = { initial_title = exactly(app.title) }, workspace = workspace })
	end
end

-- Start the app when its workspace is opened empty
hl.on("workspace.created", function(ws)
	local app = by_workspace[ws.name]
	if app and app.preloading then
		app.preloading = false -- Its window is already on the way
	elseif app and ws.is_empty then
		hl.exec_cmd(app.open)
	end
end)

-- Open the preloaded ones in the background. WirePlumber starts 5 seconds after
-- login (configuration.nix), and the mixer needs it.
hl.on("hyprland.start", function()
	hl.timer(function()
		for workspace, app in pairs(by_workspace) do
			if app.preload and not hl.get_workspace(workspace) then
				app.preloading = true
				hl.exec_cmd(app.open, { workspace = workspace .. " silent" })
			end
		end
	end, { timeout = 10000, type = "oneshot" })
end)
