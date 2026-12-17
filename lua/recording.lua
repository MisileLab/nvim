-- Make macro recording impossible to miss.
--
-- With ui2 and cmdheight=0 (lua/experimental.lua) Neovim's own
-- "recording @a" message has nowhere to show, and an accidental `qa` also
-- silently turns blink.cmp off. While a macro is recording this:
--   * tints the cursor line and its line number red, so the change is in
--     front of your eyes and not only down in the statusline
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

local function tint()
  for _, g in ipairs(tinted) do
    saved[g] = vim.api.nvim_get_hl(0, { name = g })
    vim.api.nvim_set_hl(0, g, { link = "Macro" .. g })
  end
end

local function untint()
  for _, g in ipairs(tinted) do
    if saved[g] then vim.api.nvim_set_hl(0, g, saved[g]) end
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
    -- A colorscheme change resets CursorLine; keep the tint while recording.
    if reg then tint() end
  end,
  desc = "Re-create macro recording highlights for the new colorscheme",
})

define_groups()

return M
