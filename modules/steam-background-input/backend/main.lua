-- Tells the frontend whether one of Steam's windows has the focus. Hyprland
-- writes that to a file (dots/hypr/hyprland/gameworkspace.lua).

local millennium = require("millennium")

local FILE = (os.getenv("XDG_RUNTIME_DIR") or "/run/user/1000") .. "/steam-focused"

-- "no" only if Hyprland says so, for the controller to keep working otherwise
---@ffi
---@return string
function SteamFocused()
    local file = io.open(FILE, "r")
    if not file then
        return "yes"
    end
    local focused = file:read("*l")
    file:close()
    return focused == "no" and "no" or "yes"
end

return {
    on_load = function()
        millennium.ready()
    end,
    on_unload = function() end,
    on_frontend_loaded = function() end,
}
