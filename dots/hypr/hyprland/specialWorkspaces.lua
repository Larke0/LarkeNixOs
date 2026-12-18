-- ~/Larke-shell/.config/hypr/hyprland/specialWorkspaces.lua
-- Special Workspace Assignment and Auto-Spawning Hooks

local special_workspaces = {
	["special:Whatsapp"] = {
		spawn = "flatpak run com.rtosta.zapzap",
		rules = {
			{ class = "^(com.rtosta.zapzap)$" },
			{ class = "^(org.telegram.desktop)$" },
		},
	},
	["special:discord"] = {
		spawn = "discord",
		rules = {
			{ class = "^(discord)$" },
			{ initial_class = "^(discord)$" },
			{ initial_title = "^(Discord)$" },
		},
	},
	["special:mixer"] = {
		spawn = "pwvucontrol",
		rules = {
			{ class = "^(com.saivert.pwvucontrol)$" },
		},
	},
	["special:spotify"] = {
		spawn = "spotify",
		rules = {
			{ class = "^([sS]potify)$" },
		},
	},
}

-- 1. Register window rules for each special workspace
for workspace_name, cfg in pairs(special_workspaces) do
	for _, match_rule in ipairs(cfg.rules) do
		hl.window_rule({
			match = match_rule,
			workspace = workspace_name,
		})
	end
end

-- 2. Auto-spawn when an empty special workspace is created
hl.on("workspace.created", function(ws)
	local cfg = special_workspaces[ws.name]
	if cfg and cfg.spawn and ws.is_empty then
		hl.exec_cmd(cfg.spawn)
	end
end)
