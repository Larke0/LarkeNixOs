-- Reads Caelestia's current colour scheme and follows it while Neovim is open
local M = {}

local scheme_file = (vim.env.XDG_STATE_HOME or vim.fn.expand("~/.local/state")) .. "/caelestia/scheme.json"

local roles = {
  base00 = "surface",
  base01 = "surfaceContainerLow",
  base02 = "surfaceContainer",
  base03 = "outline",
  base04 = "outlineVariant",
  base05 = "onSurface",
  base06 = "onSurfaceVariant",
  base07 = "surfaceContainerHighest",
  base08 = "error",
  base09 = "tertiary",
  base0A = "secondary",
  base0B = "tertiaryFixed",
  base0C = "primaryFixed",
  base0D = "primary",
  base0E = "tertiary",
  base0F = "onSurfaceVariant",
}

-- Used when Caelestia has not written a scheme yet
local fallback = {
  base00 = "#111318", base01 = "#1a1b20", base02 = "#1e1f25", base03 = "#8e9099",
  base04 = "#44474f", base05 = "#e2e2e9", base06 = "#c4c6d0", base07 = "#33353a",
  base08 = "#ffb4ab", base09 = "#debcdf", base0A = "#bfc6dc", base0B = "#fbd7fc",
  base0C = "#d8e2ff", base0D = "#adc6ff", base0E = "#debcdf", base0F = "#c4c6d0",
}

local function read()
  local file = io.open(scheme_file, "r")
  if not file then
    return nil
  end
  local text = file:read("*a")
  file:close()
  local ok, scheme = pcall(vim.json.decode, text)
  if not ok or type(scheme) ~= "table" or type(scheme.colours) ~= "table" then
    return nil
  end
  local palette = {}
  for base, role in pairs(roles) do
    local colour = scheme.colours[role]
    if type(colour) ~= "string" or not colour:match("^%x%x%x%x%x%x$") then
      return nil
    end
    palette[base] = "#" .. colour
  end
  return palette, scheme.mode
end

function M.apply()
  local palette, mode = read()
  vim.o.background = mode == "light" and "light" or "dark"
  require("mini.base16").setup({ palette = palette or fallback, use_cterm = false })
  for _, group in ipairs({ "Normal", "NormalFloat", "NormalNC" }) do
    vim.api.nvim_set_hl(0, group, { bg = "none" })
  end
end

function M.watch()
  if M.poll then
    return
  end
  M.poll = vim.uv.new_fs_poll()
  M.poll:start(scheme_file, 1000, vim.schedule_wrap(function(err)
    -- Skip a missing or half-written file and keep the current colours
    if err or not read() then
      return
    end
    M.apply()
    -- Lets the statusline and other plugins pick up the new colours
    vim.api.nvim_exec_autocmds("ColorScheme", { modeline = false })
  end))
end

return M
