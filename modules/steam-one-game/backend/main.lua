-- Lets the frontend see and close the windows on Hyprland's games workspace.
-- Steam's sandbox hides Hyprland's socket, so hyprctl runs outside of it,
-- through the user's systemd.

local millennium = require("millennium")
local json = require("json")

local BIN = "/run/current-system/sw/bin/"
-- Steam's own libraries would break programs from outside the sandbox
local HYPRCTL = "env -u LD_LIBRARY_PATH -u LD_PRELOAD "
    .. BIN .. "systemd-run --user --pipe --wait --quiet --collect -p RuntimeMaxSec=3 "
    .. BIN .. "hyprctl "

local function hyprctl(args)
    local pipe = io.popen(HYPRCTL .. args .. " 2>/dev/null")
    if not pipe then
        return ""
    end
    local output = pipe:read("*a")
    pipe:close()
    return output or ""
end

-- The titles of the windows on the games workspace, one per line. Empty if
-- there are none, or if Hyprland can't be reached.
---@ffi
---@return string
function OpenGames()
    local ok, clients = pcall(json.decode, hyprctl("clients -j"))
    if not ok or type(clients) ~= "table" then
        return ""
    end
    local titles = {}
    for _, client in ipairs(clients) do
        if type(client.workspace) == "table" and client.workspace.name == "games" then
            local title = client.title
            if type(title) ~= "string" or title == "" then
                title = client.class or ""
            end
            title = title:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
            titles[#titles + 1] = title ~= "" and title or "a game"
        end
    end
    return table.concat(titles, "\n")
end

-- close_games is in dots/hypr/hyprland/gameworkspace.lua
---@ffi
---@param force string
---@return string
function CloseGames(force)
    hyprctl("eval 'close_games(" .. (force == "force" and "true" or "false") .. ")'")
    return "ok"
end

return {
    on_load = function()
        millennium.ready()
    end,
    on_unload = function() end,
    on_frontend_loaded = function() end,
}
