-- Nothing to do here: it's all in the frontend

local millennium = require("millennium")

return {
    on_load = function()
        millennium.ready()
    end,
    on_unload = function() end,
    on_frontend_loaded = function() end,
}
