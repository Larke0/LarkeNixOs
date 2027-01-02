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

	-- Keep Nautilus loaded in the background, so the first window opens quickly too.
	-- Without NAUTILUS_PERSIST it quits after 12 seconds with no windows.
	-- Off while Luciole is the default file manager: uncomment to bring it back
	-- hl.exec_cmd(
	-- 	"until systemctl --user -q is-active graphical-session.target; do sleep 1; done; "
	-- 		.. "NAUTILUS_PERSIST=1 exec nautilus --gapplication-service"
	-- )

	-- Read Zen's biggest files into memory, so its first launch doesn't wait for the disk.
	-- Zen itself isn't started, and Linux drops them again if something needs the memory
	hl.exec_cmd(
		'sleep 5; cd "$(dirname "$(readlink -f "$(command -v zen-twilight)")")"/../lib/zen-bin-* '
			.. "&& cat libxul.so omni.ja browser/omni.ja > /dev/null"
	)

	-- Proton VPN, hidden in the tray. It only starts hidden if the tray is already there,
	-- so wait for Caelestia, up to 30 seconds
	hl.exec_cmd(
		"for _ in $(seq 30); do busctl --user status org.kde.StatusNotifierWatcher > /dev/null 2>&1 && break; sleep 1; done; "
			.. "exec protonvpn-app --start-minimized"
	)
end)
