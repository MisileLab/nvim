-- Neovide-only runtime settings. Does nothing in a terminal nvim.
-- Startup settings (font, frame) live in ~/.config/neovide/config.toml.
-- Docs: https://neovide.dev/configuration.html

if not vim.g.neovide then
  return
end

local g = vim.g
local map = vim.keymap.set

-- Session --------------------------------------------------------------------
g.neovide_remember_window_size = true

-- Look -----------------------------------------------------------------------
g.neovide_theme = "auto" -- follow macOS light/dark
g.neovide_normal_opacity = 0.92
g.neovide_window_blurred = true
g.neovide_padding_top = 6
g.neovide_padding_bottom = 6
g.neovide_padding_left = 8
g.neovide_padding_right = 8
g.neovide_floating_corner_radius = 0.3
g.neovide_hide_mouse_when_typing = true
g.neovide_scale_factor = 1.0

-- Cursor: quick and subtle. Try "railgun" / "pixiedust" / "ripple" for particles.
g.neovide_cursor_animation_length = 0.10
g.neovide_cursor_short_animation_length = 0.04
g.neovide_cursor_trail_size = 0.6
g.neovide_cursor_animate_command_line = false
g.neovide_cursor_smooth_blink = true
g.neovide_cursor_vfx_mode = ""

-- Input ----------------------------------------------------------------------
-- Left Option = Meta (<M-x>); right Option still types special characters.
g.neovide_input_macos_option_key_is_meta = "only_left"

-- Korean IME only while inserting text (Lindverne's prompt included),
-- searching, or typing into a terminal, so normal-mode commands work even
-- when the macOS input source is left on 한글.
local function set_ime(ev)
  g.neovide_input_ime = ev.event:match("Enter$") ~= nil
end
local ime = vim.api.nvim_create_augroup("neovide_ime", { clear = true })
vim.api.nvim_create_autocmd({ "InsertEnter", "InsertLeave", "TermEnter", "TermLeave" }, {
  group = ime,
  callback = set_ime,
})
vim.api.nvim_create_autocmd({ "CmdlineEnter", "CmdlineLeave" }, {
  group = ime,
  pattern = "[/\\?]",
  callback = set_ime,
})
g.neovide_input_ime = false

-- macOS Cmd keys (the "+" register is the Mac clipboard).
local all = { "n", "i", "v", "c", "t" }
map({ "n", "i", "v" }, "<D-s>", "<Cmd>write<CR>", { desc = "Save" })
map("v", "<D-c>", '"+y', { desc = "Copy" })
map("v", "<D-x>", '"+d', { desc = "Cut" })
map({ "n", "v" }, "<D-v>", '"+P', { desc = "Paste" })
map("i", "<D-v>", "<C-R><C-O>+", { desc = "Paste" })
map("c", "<D-v>", "<C-R>+", { desc = "Paste" })
map("t", "<D-v>", [[<C-\><C-N>"+pi]], { desc = "Paste" })
map("n", "<D-a>", "ggVG", { desc = "Select all" })

local function zoom(factor)
  g.neovide_scale_factor = factor and g.neovide_scale_factor * factor or 1.0
end
map(all, "<D-=>", function() zoom(1.1) end, { desc = "Zoom in" })
map(all, "<D-->", function() zoom(1 / 1.1) end, { desc = "Zoom out" })
map(all, "<D-0>", function() zoom() end, { desc = "Reset zoom" })
map(all, "<D-C-f>", function() g.neovide_fullscreen = not g.neovide_fullscreen end, { desc = "Toggle fullscreen" })
