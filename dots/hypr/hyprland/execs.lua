-- /etc/nixos/dots/hypr/hyprland/execs.lua

hl.on("hyprland.start", function()
	-- Security & Authentication
	hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")

	-- Clipboard History
	hl.exec_cmd("wl-paste --type text --watch cliphist store")
	hl.exec_cmd("wl-paste --type image --watch cliphist store")

	-- Theming and State Sync
	hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
	hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")

	-- GPU screen recorder daemon
	hl.exec_cmd("gsr-ui launch-daemon")
end)
