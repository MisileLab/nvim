-- Native dialogs for Lindverne's extension prompts (pi.nvim's Dialog module).
--
-- select   The question (Markdown, highlighted) above numbered choices.
--          j/k or arrows move, 1-9 pick at once, <CR> picks, / fuzzy-filters
--          the choices in mini.pick. Cancelling takes q / <Esc> twice (the
--          first press only arms it for 2 s). h, or moving to another window,
--          hides the question without answering it; <leader>lq shows it again.
--          Long lists open in mini.pick directly.
-- input    One line. A long or multi-line question gets its own pane above
--          the field; the extension's placeholder shows as a grey hint
--          instead of text you'd have to delete first.
-- editor   A real buffer (Markdown) for multi-line answers, e.g. /advisor
--          prompt or ask_user_question's free-text answer. <C-s> or :w sends,
--          q cancels (asks first if you changed something). You can leave
--          the window and come back; closing it cancels.
--
-- pi.nvim's own pickers (model, thinking, confirm) use the same select.
-- Its input dialog stays for its own prompts (session name, diff notes).

local M = {}

local ns = vim.api.nvim_create_namespace("lindverne-dialog")
local ns_sel = vim.api.nvim_create_namespace("lindverne-dialog-selection")

local function pi_config()
  local ok, config = pcall(require, "pi.config")
  return ok and config.options.dialog or {}
end

local function winhighlight()
  local ok, hl = pcall(require, "pi.ui.highlights")
  return ok and hl.DIALOG_WINHIGHLIGHT or "NormalFloat:NormalFloat,FloatBorder:FloatBorder"
end

local function editor_size()
  return vim.o.columns, vim.o.lines - vim.o.cmdheight
end

local function is_insert()
  return vim.fn.mode():match("^i") ~= nil
end

local function start_timeout(timeout, fn)
  if type(timeout) ~= "number" or timeout <= 0 then
    return nil
  end
  return vim.fn.timer_start(timeout, function()
    vim.schedule(fn)
  end)
end

local function stop_timeout(timer)
  if timer then
    pcall(vim.fn.timer_stop, timer)
  end
end

local function highlight_markdown(buf)
  pcall(vim.treesitter.start, buf, "markdown")
end

local function lines_of(text)
  return vim.split(vim.trim(text or ""), "\n", { plain = true })
end

local function width_of(lines, min, max)
  local w = min
  for _, line in ipairs(lines) do
    w = math.max(w, vim.fn.strdisplaywidth(line))
  end
  return math.min(w, max)
end

--- Height a window needs to show `lines` wrapped at `width`.
local function wrapped_height(lines, width)
  local h = 0
  for _, line in ipairs(lines) do
    h = h + math.max(1, math.ceil(vim.fn.strdisplaywidth(line) / math.max(1, width)))
  end
  return h
end

local function float(buf, cfg)
  local win = vim.api.nvim_open_win(buf, cfg.enter ~= false, {
    relative = "editor",
    row = cfg.row,
    col = cfg.col,
    width = cfg.width,
    height = cfg.height,
    style = "minimal",
    border = pi_config().border or "rounded",
    title = cfg.title,
    title_pos = cfg.title and "center" or nil,
    footer = cfg.footer,
    footer_pos = cfg.footer and "center" or nil,
    focusable = cfg.focusable,
    zindex = cfg.zindex,
  })
  vim.wo[win].winhighlight = winhighlight()
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  return win
end

local function scratch(lines, ft)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  if ft then
    vim.bo[buf].filetype = ft
  end
  return buf
end

--- Title for the border: short single-line text, else nil (shown in the body).
local function short_title(text)
  if text and not text:find("\n", 1, true) and vim.fn.strdisplaywidth(text) <= 70 then
    return text
  end
end

---------------------------------------------------------------------------
-- select

local function pick_select(opts, callback)
  local prompt = short_title(opts.message) or short_title(opts.title) or "Choose"
  vim.ui.select(opts.options, { prompt = prompt, kind = "lindverne" }, function(choice)
    callback(choice)
  end)
  return function()
    if _G.MiniPick and MiniPick.get_picker_state() then
      pcall(MiniPick.stop)
    end
  end
end

---@param opts { title?: string, message?: string, options: string[], shortcuts?: table<string, string>, initial_index?: integer, timeout?: integer, on_timeout?: fun() }
---@param callback fun(choice: string?)
function M.select(opts, callback)
  local options = opts.options or {}
  if #options == 0 then
    callback(nil)
    return nil
  end
  if #options > 15 and _G.MiniPick then
    return pick_select(opts, callback)
  end

  local message = opts.message and opts.message ~= "" and opts.message or nil
  local title = opts.title ~= "Select" and opts.title or nil
  if not title and short_title(message) then
    title, message = message, nil
  end

  local cols, rows = editor_size()
  local max_w = math.floor(cols * 0.7)
  local lines = message and lines_of(message) or {}
  local first = #lines > 0 and #lines + 2 or 1 -- 1-based row of the first choice
  local option_lines = {}
  for i, opt in ipairs(options) do
    -- Some extensions number their options already (ask_user_question's
    -- "1. Read …", then an unnumbered "Other…"); number only the rest.
    local numbered = opt:match("^%s*" .. i .. "[.)]%s") ~= nil
    option_lines[i] = (numbered and "" or i <= 9 and (i .. ". ") or "   ") .. opt
  end
  local width = width_of(vim.list_extend(vim.deepcopy(lines), option_lines), math.max(40, title and #title + 4 or 0), max_w)
  if #lines > 0 then
    lines[#lines + 1] = string.rep("─", width)
  end
  vim.list_extend(lines, option_lines)

  local buf = scratch(lines, "lindverne-dialog")
  highlight_markdown(buf)
  vim.bo[buf].modifiable = false
  local height = math.min(wrapped_height(lines, width), math.floor(rows * 0.8))
  local was_insert = is_insert()
  vim.cmd("stopinsert")
  local prev_win = vim.api.nvim_get_current_win()
  local hint = (" ⏎ choose%s  / filter  h hide  q q cancel "):format(#options > 1 and "  1-9 pick" or "")
  local win = float(buf, {
    row = math.floor((rows - height) / 2),
    col = math.floor((cols - width) / 2),
    width = width,
    height = height,
    title = title and (" " .. title .. " ") or " Choose ",
    footer = hint,
  })
  vim.wo[win].cursorline = true
  vim.wo[win].signcolumn = "yes:1"
  -- Wrapped lines of a long choice line up under its text, not its number.
  vim.bo[buf].formatlistpat = [[^\s*\d\+[.)]\s\+]]
  vim.wo[win].breakindent = true
  vim.wo[win].breakindentopt = "list:-1"
  local drawn = math.min(vim.api.nvim_win_text_height(win, {}).all, math.floor(rows * 0.8))
  if drawn ~= height then
    vim.api.nvim_win_set_config(win, { relative = "editor", height = drawn, row = math.floor((rows - drawn) / 2), col = math.floor((cols - width) / 2) })
  end
  if #lines > #options then
    vim.api.nvim_buf_set_extmark(buf, ns, first - 2, 0, { line_hl_group = "FloatBorder" })
  end

  local selected = math.max(1, math.min(#options, opts.initial_index or 1))
  local done, timer = false, nil
  local sign = pi_config().indicator or "▶"

  local function show()
    vim.api.nvim_buf_clear_namespace(buf, ns_sel, 0, -1)
    vim.api.nvim_buf_set_extmark(buf, ns_sel, first + selected - 2, 0, { sign_text = sign, sign_hl_group = "PiDialogSelected" })
    pcall(vim.api.nvim_win_set_cursor, win, { first + selected - 1, 0 })
  end

  -- Cancelling takes q / <Esc> / <C-c> twice; the first press only arms it.
  local armed, arm_timer = false, nil
  local function disarm()
    armed = false
    stop_timeout(arm_timer)
    arm_timer = nil
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_set_config(win, { footer = hint, footer_pos = "center" })
    end
  end

  local function close()
    stop_timeout(timer)
    stop_timeout(arm_timer)
    if M.active and M.active.win == win then
      M.active = nil
    end
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end

  -- Hiding keeps the question pending: Pi still waits for an answer.
  local hidden = false
  local function hide()
    if done or hidden or not vim.api.nvim_win_is_valid(win) then
      return
    end
    hidden = true
    disarm()
    if vim.api.nvim_get_current_win() == win then
      if vim.api.nvim_win_is_valid(prev_win) then
        vim.api.nvim_set_current_win(prev_win)
      else
        vim.cmd("wincmd p")
      end
    end
    vim.api.nvim_win_set_config(win, { hide = true })
    vim.notify("Question hidden, still waiting for your answer: <leader>lq shows it", vim.log.levels.INFO)
  end

  local function finish(choice, fn)
    if done then
      return
    end
    done = true
    close()
    vim.schedule(function()
      if was_insert then
        vim.cmd("startinsert")
      end
      fn(choice)
    end)
  end

  timer = start_timeout(opts.timeout, function()
    finish(nil, function()
      if opts.on_timeout then
        opts.on_timeout()
      end
    end)
  end)

  local function map(keys, fn)
    for _, key in ipairs(type(keys) == "table" and keys or { keys }) do
      vim.keymap.set("n", key, fn, { buffer = buf, nowait = true })
    end
  end
  map({ "j", "<Down>", "<C-n>", "<Tab>" }, function()
    selected = selected % #options + 1
    show()
  end)
  map({ "k", "<Up>", "<C-p>", "<S-Tab>" }, function()
    selected = (selected - 2) % #options + 1
    show()
  end)
  map({ "gg", "<Home>" }, function()
    selected = 1
    show()
  end)
  map({ "G", "<End>" }, function()
    selected = #options
    show()
  end)
  map("<CR>", function()
    finish(options[selected], callback)
  end)
  map({ "q", "<Esc>", "<C-c>" }, function()
    if armed then
      finish(nil, callback)
      return
    end
    armed = true
    vim.api.nvim_win_set_config(win, { footer = " press q / Esc again to cancel   h hide ", footer_pos = "center" })
    arm_timer = start_timeout(2000, disarm)
  end)
  map("h", hide)
  for i = 1, math.min(9, #options) do
    map(tostring(i), function()
      finish(options[i], callback)
    end)
  end
  for key, value in pairs(opts.shortcuts or {}) do
    map(key, function()
      finish(value, callback)
    end)
  end
  map("/", function()
    if done then
      return
    end
    done = true
    close()
    vim.schedule(function()
      pick_select(opts, callback)
    end)
  end)
  -- Keep the cursor on a choice whatever moved it (mouse, search, ...).
  vim.api.nvim_create_autocmd("CursorMoved", {
    buffer = buf,
    callback = function()
      local row = vim.api.nvim_win_get_cursor(win)[1]
      local i = math.max(1, math.min(#options, row - first + 1))
      if i ~= selected or row ~= first + i - 1 then
        selected = i
        show()
      end
    end,
  })
  -- Leaving the window (e.g. to read the chat) hides the question instead of cancelling it.
  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = buf,
    callback = function()
      vim.schedule(hide)
    end,
  })
  M.active = {
    win = win,
    show = function()
      if done or not vim.api.nvim_win_is_valid(win) then
        return
      end
      hidden = false
      vim.api.nvim_win_set_config(win, { hide = false })
      vim.api.nvim_set_current_win(win)
      vim.cmd("stopinsert")
      show()
    end,
  }
  show()

  return function()
    if not done then
      done = true
      close()
    end
  end
end

--- Bring back a question hidden with `h` or by leaving its window.
function M.show_hidden()
  if M.active then
    M.active.show()
  else
    vim.notify("No pending question", vim.log.levels.INFO)
  end
end

---------------------------------------------------------------------------
-- input (one line)

---@param opts { title: string, default?: string, placeholder?: string, timeout?: integer, on_timeout?: fun() }
---@param callback fun(value: string?)
function M.input(opts, callback)
  local cols, rows = editor_size()
  local max_w = math.floor(cols * 0.6)
  local title = short_title(opts.title)
  local question = not title and opts.title or nil
  local qlines = question and lines_of(question) or {}
  local width = width_of(qlines, 50, max_w)
  local qheight = #qlines > 0 and math.min(wrapped_height(qlines, width), math.floor(rows * 0.5)) or 0
  local total = (qheight > 0 and qheight + 2 or 0) + 1
  local top = math.floor((rows - total) / 2) - 1

  local qwin
  if qheight > 0 then
    local qbuf = scratch(qlines, "lindverne-dialog")
    highlight_markdown(qbuf)
    vim.bo[qbuf].modifiable = false
    qwin = float(qbuf, {
      enter = false, focusable = false,
      row = top, col = math.floor((cols - width) / 2),
      width = width, height = qheight, title = " Question ",
    })
    top = top + qheight + 2
  end

  local buf = scratch({ opts.default or "" })
  local was_insert = is_insert()
  local win = float(buf, {
    row = top, col = math.floor((cols - width) / 2),
    width = width, height = 1,
    title = " " .. (title or "Answer") .. " ",
    footer = " ⏎ send  <Esc><Esc> cancel ",
  })
  vim.wo[win].wrap = false

  local function placeholder()
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    local line = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
    if line == "" and opts.placeholder and opts.placeholder ~= "" then
      vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { virt_text = { { opts.placeholder, "Comment" } }, virt_text_pos = "overlay" })
    end
  end
  placeholder()
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, { buffer = buf, callback = placeholder })

  local done, timer = false, nil
  local function close()
    stop_timeout(timer)
    vim.cmd("stopinsert")
    for _, w in ipairs({ win, qwin }) do
      if w and vim.api.nvim_win_is_valid(w) then
        vim.api.nvim_win_close(w, true)
      end
    end
  end
  local function finish(value, fn)
    if done then
      return
    end
    done = true
    close()
    vim.schedule(function()
      if was_insert then
        vim.cmd("startinsert")
      end
      fn(value)
    end)
  end
  timer = start_timeout(opts.timeout, function()
    finish(nil, function()
      if opts.on_timeout then
        opts.on_timeout()
      end
    end)
  end)

  local function send()
    finish(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or "", callback)
  end
  vim.keymap.set({ "n", "i" }, "<CR>", send, { buffer = buf, nowait = true })
  vim.keymap.set("n", "<Esc>", function()
    finish(nil, callback)
  end, { buffer = buf, nowait = true })
  vim.keymap.set("n", "q", function()
    finish(nil, callback)
  end, { buffer = buf, nowait = true })
  vim.keymap.set({ "n", "i" }, "<C-c>", function()
    finish(nil, callback)
  end, { buffer = buf, nowait = true })
  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = buf,
    once = true,
    callback = function()
      finish(nil, callback)
    end,
  })

  vim.api.nvim_win_set_cursor(win, { 1, #(opts.default or "") })
  vim.defer_fn(function()
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_get_current_win() == win then
      vim.cmd("startinsert!")
    end
  end, 10)

  return function()
    if not done then
      done = true
      close()
    end
  end
end

---------------------------------------------------------------------------
-- editor (multi-line)

local editors = 0

---@param opts { title: string, text?: string, timeout?: integer, on_timeout?: fun() }
---@param callback fun(value: string?)
function M.editor(opts, callback)
  local cols, rows = editor_size()
  local width = math.floor(cols * 0.7)
  local height = math.floor(rows * 0.6)
  local title = short_title(opts.title)
  local initial = vim.split(opts.text or "", "\n", { plain = true })

  editors = editors + 1
  local buf = vim.api.nvim_create_buf(false, false)
  vim.api.nvim_buf_set_name(buf, ("lindverne://answer/%d"):format(editors))
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, initial)
  vim.bo[buf].filetype = "markdown"
  vim.bo[buf].modified = false

  -- A long or multi-line question goes above the text as virtual lines.
  if not title and opts.title and opts.title ~= "" then
    local virt = {}
    for _, line in ipairs(lines_of(opts.title)) do
      virt[#virt + 1] = { { line, "Comment" } }
    end
    virt[#virt + 1] = { { string.rep("─", width), "FloatBorder" } }
    vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { virt_lines = virt, virt_lines_above = true })
  end

  local was_insert = is_insert()
  vim.cmd("stopinsert")
  local win = float(buf, {
    row = math.floor((rows - height) / 2),
    col = math.floor((cols - width) / 2),
    width = width,
    height = height,
    title = " " .. (title or "Answer") .. " ",
    footer = " <C-s> or :w send   q cancel ",
  })
  vim.wo[win].number = false
  vim.wo[win].signcolumn = "no"
  vim.fn.winrestview({ topfill = 100 })

  local done, timer = false, nil
  local function finish(value, fn)
    if done then
      return
    end
    done = true
    stop_timeout(timer)
    vim.schedule(function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
      if vim.api.nvim_buf_is_valid(buf) then
        vim.api.nvim_buf_delete(buf, { force = true })
      end
      if was_insert then
        vim.cmd("startinsert")
      end
      fn(value)
    end)
  end
  local function send()
    finish(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"), callback)
  end
  local function cancel()
    if vim.bo[buf].modified and vim.fn.confirm("Discard this answer?", "&Discard\n&Keep editing", 2) ~= 1 then
      return
    end
    finish(nil, callback)
  end

  timer = start_timeout(opts.timeout, function()
    finish(nil, function()
      if opts.on_timeout then
        opts.on_timeout()
      end
    end)
  end)
  vim.api.nvim_create_autocmd("BufWriteCmd", { buffer = buf, callback = send })
  vim.keymap.set({ "n", "i" }, "<C-s>", send, { buffer = buf, desc = "Send answer" })
  vim.keymap.set("n", "q", cancel, { buffer = buf, nowait = true, desc = "Cancel answer" })
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function()
      finish(nil, callback)
    end,
  })

  return function()
    if not done then
      done = true
      stop_timeout(timer)
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end
  end
end

---------------------------------------------------------------------------
-- Wiring into pi.nvim

-- pi.nvim passes an extension's input/editor request on as Dialog.input
-- { title, default = prefill or placeholder }, so the method and which of the
-- two `default` is are lost. Remember them per title from the raw request.
local requests = {} ---@type table<string, { method: string, prefill?: string, placeholder?: string }>
local order = {}

function M.remember(msg)
  if msg.type ~= "extension_ui_request" or (msg.method ~= "input" and msg.method ~= "editor") then
    return
  end
  local title = msg.title or "Input"
  requests[title] = {
    method = msg.method,
    prefill = type(msg.prefill) == "string" and msg.prefill or nil,
    placeholder = type(msg.placeholder) == "string" and msg.placeholder or nil,
  }
  order[#order + 1] = title
  if #order > 50 then
    requests[table.remove(order, 1)] = nil
  end
end

function M.install(bridge)
  bridge.on_event(M.remember)
  vim.keymap.set("n", "<leader>lq", M.show_hidden, { desc = "Lindverne: show hidden question" })
  local Dialog = require("pi.ui.dialog")
  local input = Dialog.input
  Dialog.select = M.select
  Dialog.input = function(opts, callback)
    local req = requests[opts.title]
    if not req or opts.multiline then
      return input(opts, callback)
    end
    local common = { title = opts.title, timeout = opts.timeout, on_timeout = opts.on_timeout }
    if req.method == "editor" then
      common.text = req.prefill or ""
      return M.editor(common, callback)
    end
    common.default = req.prefill or ""
    common.placeholder = req.placeholder
    return M.input(common, callback)
  end
end

return M
