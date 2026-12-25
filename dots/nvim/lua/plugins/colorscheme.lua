return {
  {
    "nvim-mini/mini.base16",
    version = false,
    priority = 1000,
    config = function()
      local caelestia = require("caelestia_colors")
      caelestia.apply()
      caelestia.watch()
    end,
  },
}
