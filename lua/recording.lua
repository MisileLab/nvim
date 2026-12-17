-- Make macro recording impossible to miss.
--
-- With ui2 and cmdheight=0 (lua/experimental.lua) Neovim's own
-- "recording @a" message has nowhere to show, and an accidental `qa` also
-- silently turns blink.cmp off. While a macro is recording this:
--   * tints the cursor line and its line number red, so the change is in
--     front of your eyes and not only down in the statusline (also inside
--     moody.nvim's mode colors, lua/plugins/ui.lua)
--   * gives mini.statusline a loud "REC @a" block (see lua/plugins/mini.lua)
--
-- State comes from the events, not from reg_recording(): during
-- RecordingLeave the register is still reported as recording.

local M = {}

local reg = nil
local saved = {}
local tinted = { "CursorLine", "CursorLineNr" }

--- The register being recorded into, or nil.
function M.reg()
  return reg
end

local function define_groups()
  local ok, palettes = pcall(require, "catppuccin.palettes")
  local c = ok and palettes.get_palette() or {}
  local red, base = c.red or "#f38ba8", c.base or "#1e1e2e"
  -- Red blended about 22% into the background: clearly red, text still readable.
  local function blend(fg, bg, a)
    local function ch(hex, i) return tonumber(hex:sub(i, i + 1), 16) end
    local out = "#"
    for i = 2, 6, 2 do
      out = out .. string.format("%02x", math.floor(ch(fg, i) * a + ch(bg, i) * (1 - a) + 0.5))
    end
    return out
  end
  vim.api.nvim_set_hl(0, "MacroRecording", { fg = base, bg = red, bold = true })
  vim.api.nvim_set_hl(0, "MacroCursorLine", { bg = blend(red, base, 0.22) })
  vim.api.nvim_set_hl(0, "MacroCursorLineNr", { fg = red, bg = blend(red, base, 0.22), bold = true })
end

-- The global namespace plus moody.nvim's per-mode ones: moody switches each
-- window to its own namespace, which would hide a global-only tint.
local function namespaces()
  local list = { 0 }
  local ok, moody = pcall(require, "moody.config")
  if ok and moody.modes then
    for _, mode in ipairs(moody.modes) do
      local ns = moody["ns_" .. mode]
      if ns then list[#list + 1] = ns end
    end
  end
  return list
end

local function tint()
  saved = {}
  for _, ns in ipairs(namespaces()) do
    saved[ns] = {}
    for _, g in ipairs(tinted) do
      saved[ns][g] = vim.api.nvim_get_hl(ns, { name = g })
      vim.api.nvim_set_hl(ns, g, vim.api.nvim_get_hl(0, { name = "Macro" .. g, link = false }))
    end
  end
end

local function untint()
  for ns, groups in pairs(saved) do
    for g, attrs in pairs(groups) do
      vim.api.nvim_set_hl(ns, g, attrs)
    end
  end
  saved = {}
end

local group = vim.api.nvim_create_augroup("cfg_macro_recording", { clear = true })

vim.api.nvim_create_autocmd("RecordingEnter", {
  group = group,
  callback = function()
    reg = vim.fn.reg_recording()
    tint()
    vim.cmd.redrawstatus()
  end,
  desc = "Show macro recording in the cursor line and statusline",
})

vim.api.nvim_create_autocmd("RecordingLeave", {
  group = group,
  callback = function()
    reg = nil
    untint()
    vim.schedule(function() vim.cmd.redrawstatus() end)
  end,
  desc = "Clear the macro recording indicator",
})

vim.api.nvim_create_autocmd("ColorScheme", {
  group = group,
  callback = function()
    define_groups()
    -- A colorscheme change resets CursorLine (and moody rebuilds its
    -- namespaces in its own handler, which runs after this one), so tint
    -- again once they are done.
    if reg then vim.schedule(tint) end
  end,
  desc = "Re-create macro recording highlights for the new colorscheme",
})

define_groups()

return M
