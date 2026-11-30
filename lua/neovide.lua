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

-- Start in the last working directory. Launched from the Dock, Neovide
-- always starts in ~ (or /), and the key log showed :cd typed right after
-- startup. Neovide's own `chdir` (config.toml) is a fixed path, and upstream
-- calls remembering one a Neovim matter (neovide#2037), so: remember the
-- directory on every :cd / :tcd / :lcd and on quit, and go back to it only
-- when started with no files from ~ or /. `neovide` run from a project
-- directory, or with files, is left alone. Runs before plugins load, so they
-- see the restored directory.
local last_cwd_file = vim.fn.stdpath("state") .. "/neovide-last-cwd"
do
  local start = vim.fn.getcwd()
  if vim.fn.argc() == 0 and (start == vim.env.HOME or start == "/") then
    local ok, lines = pcall(vim.fn.readfile, last_cwd_file)
    local dir = ok and lines[1]
    if dir and dir ~= "" and vim.fn.isdirectory(dir) == 1 then
      vim.api.nvim_set_current_dir(dir)
    end
  end
end
vim.api.nvim_create_autocmd({ "DirChanged", "VimLeavePre" }, {
  group = vim.api.nvim_create_augroup("neovide_last_cwd", { clear = true }),
  callback = function()
    pcall(vim.fn.writefile, { vim.fn.getcwd() }, last_cwd_file)
  end,
})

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
-- ⌃ ⌥ ⌘ aren't in Fira Mono; the fallback Sarasa Mono CL draws them two
-- cells wide, but Neovim gives them one, so they ran into the next letter
-- (the chat title's key hints). Give them two cells. Neovide only: a
-- terminal decides cell widths itself and the two must agree.
vim.fn.setcellwidths({ { 0x2303, 0x2303, 2 }, { 0x2318, 0x2318, 2 }, { 0x2325, 0x2325, 2 } })
-- Half the default 0.3 s, so a scroll step in the chat (<M-j>/<M-k>) lands
-- before the next one.
g.neovide_scroll_animation_length = 0.15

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

-- ⌘-click opens the link under the mouse, in any buffer (Lindverne's chat,
-- :terminal, code). A terminal emulator finds links on screen itself;
-- Neovide doesn't (neovide#1492, #3500), so it is done here.
--   1. a bare scheme://… URL around the click, read from the line. gx's own
--      fallback (<cfile>) stops at ? and &, so a click inside a query string
--      would open only part of it. This works in terminal mode too.
--   2. otherwise gx's lookup at the clicked spot: markdown [text](url) links
--      (the text of a concealed link too), url extmarks, LSP document links.
-- Only URLs are opened: ⌘-clicking a plain word does nothing.
local function url_on_line(buf, row, col)
  local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  local from = 1
  while true do
    local s, e = line:find("%a[%w+.-]*://[^%s<>\"'`]+", from)
    if not s then
      return nil
    end
    if col + 1 >= s and col + 1 <= e then
      -- Sentence punctuation and a markdown link's closing paren.
      return (line:sub(s, e):gsub("[.,;:!?)%]]+$", ""))
    end
    from = e + 1
  end
end

local function open_clicked_link()
  local pos = vim.fn.getmousepos()
  if pos.winid == 0 or pos.line == 0 or pos.column == 0 then
    return -- outside a window, or past the end of the line
  end
  local buf = vim.api.nvim_win_get_buf(pos.winid)
  local col = pos.column - 1
  local url = url_on_line(buf, pos.line, col)
  if not url and vim.fn.mode() ~= "t" then
    if vim.fn.mode():match("^[vV\22]") then
      vim.cmd("normal! \27") -- gx in Visual mode opens the selection instead
    end
    vim.api.nvim_set_current_win(pos.winid)
    vim.api.nvim_win_set_cursor(pos.winid, { pos.line, col })
    -- What the built-in gx uses (internal, hence pcall).
    local ok, urls = pcall(function() return require("vim.ui")._get_urls() end)
    for _, u in ipairs(ok and urls or {}) do
      if u:match("^%a[%w+.-]*://") or u:match("^mailto:") then
        url = u
        break
      end
    end
  end
  if url then
    local _, err = vim.ui.open(url)
    if err then
      vim.notify(err, vim.log.levels.ERROR)
    end
  end
end
map({ "n", "i", "v", "t" }, "<D-LeftMouse>", open_clicked_link, { desc = "Open link under mouse" })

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
-- ⌘T / ⌘W: Neovim tabs (each gets its own Lindverne). ⌘W leaves the last
-- tab alone; ⌘Q quits. ⌘L (chat ↔ code) lives in lua/plugins/pi.lua.
local tab_modes = { "n", "i", "v", "t" }
map(tab_modes, "<D-t>", "<Cmd>tabnew<CR>", { desc = "New tab" })
map(tab_modes, "<D-w>", function()
  if #vim.api.nvim_list_tabpages() > 1 then
    vim.cmd("tabclose")
  end
end, { desc = "Close tab" })

local function zoom(factor)
  g.neovide_scale_factor = factor and g.neovide_scale_factor * factor or 1.0
end
map(all, "<D-=>", function() zoom(1.1) end, { desc = "Zoom in" })
map(all, "<D-->", function() zoom(1 / 1.1) end, { desc = "Zoom out" })
map(all, "<D-0>", function() zoom() end, { desc = "Reset zoom" })
map(all, "<D-C-f>", function() g.neovide_fullscreen = not g.neovide_fullscreen end, { desc = "Toggle fullscreen" })
