-- Lindverne's session tree in a Neovim float, like Pi's terminal /tree.
--
-- Pi keeps every branch of a conversation. This lists them, with the branch
-- you're on in full colour and the others dimmed, and moves you to any entry:
-- choosing one of your messages goes back to just before it and puts its text
-- in the prompt to edit and resend; choosing a reply continues after it. The
-- branch you leave stays in the session.
--
--   <CR>  go here              S  go here, summarizing the branch you leave
--   F     fork into a new session from this message (keeps this one as is)
--   m     label / unlabel      K  show the whole entry
--   f     filter: default → your messages → everything
--   gh    jump to where you are    r  reload    q / <Esc>  close
--   zc/zo/za fold branches; / searches as usual.
--
-- Data: `get_entries` (a flat list; `get_tree` nests one level per entry and
-- overflows vim.json's depth limit on long sessions). Moves go through the
-- `/nvim-tree` command of ~/.pi/agent/extensions/nvim-tree.ts.

local Bridge = require("lindverne.bridge")

local M = {}

local ns = vim.api.nvim_create_namespace("lindverne-tree")
local views = {} ---@type table<integer, table> buf -> view

local FILTERS = { "default", "user", "all" }
local FILTER_NAME = { default = "conversation", user = "your messages", all = "everything" }
local SHOW = {
  default = { user = true, assistant = true, error = true, summary = true, compaction = true, notice = true, bash = true },
  user = { user = true },
  all = {
    user = true, assistant = true, error = true, summary = true, compaction = true, notice = true,
    bash = true, toolcall = true, tool = true, meta = true, system = true,
  },
}
local ICON = {
  user = "", assistant = "󰚩", toolcall = "", tool = "↳", error = "", summary = "",
  compaction = "", notice = "", bash = "", meta = "•", system = "",
}
local HL = {
  user = "LindverneTreeUser", assistant = "LindverneTreeAssistant", toolcall = "LindverneTreeTool",
  tool = "LindverneTreeTool", error = "LindverneTreeError", summary = "LindverneTreeSummary",
  compaction = "LindverneTreeSummary", notice = "LindverneTreeNotice", bash = "LindverneTreeTool",
  meta = "LindverneTreeMeta", system = "LindverneTreeMeta",
}

local function set_highlights()
  local links = {
    LindverneTreeGuide = "NonText", LindverneTreeUser = "Title", LindverneTreeAssistant = "Normal",
    LindverneTreeTool = "Comment", LindverneTreeError = "DiagnosticError", LindverneTreeSummary = "Special",
    LindverneTreeNotice = "DiagnosticInfo", LindverneTreeMeta = "Comment", LindverneTreeOff = "Comment",
    LindverneTreeHere = "DiagnosticOk", LindverneTreeLabel = "DiagnosticHint", LindverneTreeTime = "Comment",
  }
  for name, link in pairs(links) do
    vim.api.nvim_set_hl(0, name, { link = link, default = true })
  end
end
set_highlights()
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("lindverne-tree-hl", { clear = true }),
  callback = set_highlights,
})

---------------------------------------------------------------------------
-- Entries

local function one_line(s)
  return vim.trim((tostring(s or "")):gsub("%s+", " "))
end

local function str(v)
  return type(v) == "string" and v or nil
end

--- Kind and one-line text of an entry.
---@return string kind, string text
local function describe(e)
  local t = e.type
  if t == "message" and type(e.message) == "table" then
    local m = e.message
    local role = m.role
    if role == "user" then
      return "user", Bridge.content_text(m.content)
    elseif role == "assistant" then
      if m.stopReason == "error" then
        return "error", str(m.errorMessage) or "error"
      end
      local text, tools = {}, {}
      for _, p in ipairs(type(m.content) == "table" and m.content or {}) do
        if type(p) == "table" and p.type == "text" then
          text[#text + 1] = p.text
        elseif type(p) == "table" and p.type == "toolCall" then
          tools[#tools + 1] = p.name or p.toolName or "tool"
        end
      end
      local s = vim.trim(table.concat(text, " "))
      local calls = #tools > 0 and ("→ " .. table.concat(tools, ", ")) or nil
      if s == "" then
        if m.stopReason == "aborted" then
          return "error", "aborted"
        end
        return "toolcall", calls or "(empty reply)"
      end
      return "assistant", calls and (s .. "  " .. calls) or s
    elseif role == "toolResult" then
      return "tool", (m.toolName or "tool") .. ": " .. Bridge.content_text(m.content)
    elseif role == "bashExecution" then
      return "bash", "!" .. (str(m.command) or "")
    elseif role == "system" then
      return "system", "system prompt"
    end
    return "meta", role or "message"
  elseif t == "custom_message" then
    return "notice", (e.customType or "message") .. ": " .. Bridge.content_text(e.content)
  elseif t == "branch_summary" then
    return "summary", "branch summary: " .. (e.summary or "")
  elseif t == "compaction" then
    return "compaction", ("compacted (%s tokens): %s"):format(e.tokensBefore or "?", e.summary or "")
  elseif t == "model_change" then
    return "meta", ("model → %s/%s"):format(e.provider or "?", e.modelId or "?")
  elseif t == "thinking_level_change" then
    return "meta", "thinking → " .. (e.thinkingLevel or "?")
  elseif t == "session_info" then
    return "meta", "name → " .. (str(e.name) or "(cleared)")
  elseif t == "custom" then
    if e.customType == "nvim-tree:moved" then
      return "marker", ""
    end
    return "meta", "[" .. (e.customType or "custom") .. "]"
  elseif t == "label" then
    return "label", ""
  end
  return "meta", t or "entry"
end

--- Full text of an entry, as Markdown, for K.
local function full_text(e)
  local t = e.type
  local m = type(e.message) == "table" and e.message or nil
  if m and m.role == "assistant" then
    local out = {}
    for _, p in ipairs(type(m.content) == "table" and m.content or {}) do
      if type(p) == "table" and p.type == "text" then
        out[#out + 1] = p.text
      elseif type(p) == "table" and p.type == "toolCall" then
        local ok, args = pcall(vim.json.encode, p.arguments or p.args or {})
        out[#out + 1] = ("**→ %s** `%s`"):format(p.name or "tool", ok and args or "")
      end
    end
    if m.errorMessage then
      out[#out + 1] = "**error:** " .. tostring(m.errorMessage)
    end
    return "## 󰚩 Lindverne\n\n" .. table.concat(out, "\n\n")
  elseif m and m.role == "user" then
    return "##  You\n\n" .. Bridge.content_text(m.content)
  elseif m and m.role == "toolResult" then
    return ("## ↳ %s\n\n```\n%s\n```"):format(m.toolName or "tool", Bridge.content_text(m.content))
  elseif m then
    return Bridge.content_text(m.content)
  elseif t == "custom_message" then
    return ("## %s\n\n%s"):format(e.customType or "message", Bridge.content_text(e.content))
  elseif t == "branch_summary" or t == "compaction" then
    return ("## %s\n\n%s"):format(t == "compaction" and "Compaction summary" or "Branch summary", e.summary or "")
  end
  local _, text = describe(e)
  return text
end

local function local_time(iso)
  local y, mo, d, h, mi, s = (iso or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
  if not y then
    return ""
  end
  local now = os.time()
  local offset = now - os.time(os.date("!*t", now) --[[@as osdateparam]])
  local t = os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = s }) + offset
  return os.date(os.date("%Y%m%d", t) == os.date("%Y%m%d", now) and "%H:%M" or "%b %d %H:%M", t) --[[@as string]]
end

---------------------------------------------------------------------------
-- Layout: entries → lines

local function build(view, width)
  local entries = view.entries
  local by_id, info, labels = {}, {}, {}
  for _, e in ipairs(entries) do
    by_id[e.id] = e
    local kind, text = describe(e)
    info[e.id] = { kind = kind, text = text }
    if e.type == "label" and type(e.targetId) == "string" then
      labels[e.targetId] = str(e.label)
    end
  end

  local on_path = {}
  local cur = view.leaf and by_id[view.leaf]
  while cur and not on_path[cur.id] do
    on_path[cur.id] = true
    cur = type(cur.parentId) == "string" and by_id[cur.parentId] or nil
  end

  -- Hidden entries pass their children up to the nearest shown ancestor.
  -- Session files are append-only, so a parent always comes before its children.
  local show = SHOW[view.filter]
  local visible, vparent = {}, {}
  local ROOT = {}
  local kids = { [ROOT] = {} }
  for _, e in ipairs(entries) do
    local p = type(e.parentId) == "string" and by_id[e.parentId] or nil
    local vp = p and (visible[p.id] and p.id or vparent[p.id]) or nil
    vparent[e.id] = vp
    local kind = info[e.id].kind
    local labeled = labels[e.id] and kind ~= "marker" and kind ~= "label" and view.filter ~= "user"
    if show[kind] or labeled then
      visible[e.id] = true
      local key = vp or ROOT
      kids[key] = kids[key] or {}
      table.insert(kids[key], e.id)
    end
  end
  local here = view.leaf and (visible[view.leaf] and view.leaf or vparent[view.leaf]) or nil

  local lines, rows = {}, {}
  local function emit(id, lead, depth, start)
    local e, i = by_id[id], info[id]
    local icon = ICON[i.kind] or "•"
    local time = local_time(e.timestamp)
    local room = math.max(10, width - vim.fn.strdisplaywidth(lead) - 3 - #time - 2 - (labels[id] and #labels[id] + 4 or 0) - (id == here and 8 or 0))
    local text = one_line(i.text)
    if vim.fn.strchars(text) > room then
      text = vim.fn.strcharpart(text, 0, room - 1) .. "…"
    end
    lines[#lines + 1] = lead .. icon .. " " .. text
    rows[#rows + 1] = {
      id = id, lead = #lead, icon = #icon, kind = i.kind, on_path = on_path[id] or false,
      here = id == here, label = labels[id], time = time,
      fold = (start and ">" or "") .. depth,
    }
  end

  local stack = {}
  local roots = kids[ROOT]
  for i = #roots, 1, -1 do
    stack[#stack + 1] = { id = roots[i], first = "", rest = "", depth = 0, start = false }
  end
  while #stack > 0 do
    local item = table.remove(stack)
    local id, lead, start = item.id, item.first, item.start
    while true do
      emit(id, lead, item.depth, start)
      start, lead = false, item.rest
      local ch = kids[id]
      if not ch or #ch == 0 then
        break
      elseif #ch == 1 then
        id = ch[1]
      else
        for i = #ch, 1, -1 do
          local last = i == #ch
          stack[#stack + 1] = {
            id = ch[i],
            first = item.rest .. (last and "└─ " or "├─ "),
            rest = item.rest .. (last and "   " or "│  "),
            depth = item.depth + 1,
            start = true,
          }
        end
        break
      end
    end
  end
  return lines, rows, by_id, here
end

---------------------------------------------------------------------------
-- View

function M.foldexpr()
  local view = views[vim.api.nvim_get_current_buf()]
  local row = view and view.rows and view.rows[vim.v.lnum]
  return row and row.fold or "0"
end

local function title(view)
  local t = " Session tree · " .. FILTER_NAME[view.filter] .. " "
  return view.mode == "fork" and (t .. "· fork ") or t
end

local function footer(view)
  local go = view.mode == "fork" and "⏎ fork" or "⏎ go"
  return (" %s  S summarize+go  F fork  m label  K show  f filter  gh here  q close "):format(go)
end

local function current_row(view)
  if not (view.win and vim.api.nvim_win_is_valid(view.win)) then
    return nil
  end
  return view.rows[vim.api.nvim_win_get_cursor(view.win)[1]]
end

local function render(view, keep_id)
  local width = vim.api.nvim_win_get_width(view.win) - 3
  local lines, rows, by_id, here = build(view, width)
  view.rows, view.by_id, view.here = rows, by_id, here
  local buf = view.buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, #lines > 0 and lines or { "  (empty session)" })
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)

  local target = 1
  for i, row in ipairs(rows) do
    local r = i - 1
    if row.lead > 0 then
      vim.api.nvim_buf_set_extmark(buf, ns, r, 0, { end_col = row.lead, hl_group = "LindverneTreeGuide" })
    end
    vim.api.nvim_buf_set_extmark(buf, ns, r, row.lead, {
      end_row = r + 1, end_col = 0, hl_eol = false,
      hl_group = row.on_path and (HL[row.kind] or "Normal") or "LindverneTreeOff",
    })
    local eol = {}
    if row.label then
      eol[#eol + 1] = { "  ◆ " .. row.label, "LindverneTreeLabel" }
    end
    if row.here then
      eol[#eol + 1] = { "  ← here", "LindverneTreeHere" }
    end
    vim.api.nvim_buf_set_extmark(buf, ns, r, 0, {
      virt_text = #eol > 0 and eol or nil,
      virt_text_pos = "eol",
      sign_text = row.here and "▶" or nil,
      sign_hl_group = row.here and "LindverneTreeHere" or nil,
    })
    if row.time ~= "" then
      vim.api.nvim_buf_set_extmark(buf, ns, r, 0, { virt_text = { { row.time, "LindverneTreeTime" } }, virt_text_pos = "right_align" })
    end
    if (keep_id and row.id == keep_id) or (not keep_id and row.here) then
      target = i
    end
  end
  if not keep_id and not here then
    target = #rows
  end

  vim.api.nvim_win_set_config(view.win, { title = title(view), title_pos = "center", footer = footer(view), footer_pos = "center" })
  vim.wo[view.win].foldmethod = "expr" -- re-evaluates folds for the new lines
  pcall(vim.api.nvim_win_set_cursor, view.win, { math.max(1, target), 0 })
  vim.api.nvim_win_call(view.win, function()
    vim.cmd("normal! zvzz")
  end)
end

local function close(view)
  if view.win and vim.api.nvim_win_is_valid(view.win) then
    vim.api.nvim_win_close(view.win, true)
  end
end

--- Fetch entries and redraw, keeping the cursor on `keep_id` if given.
local function load(view, keep_id)
  Bridge.request(view.session, { type = "get_entries" }, function(res)
    if not (view.win and vim.api.nvim_win_is_valid(view.win)) then
      return
    end
    if not res.success then
      Bridge.notify(res.error or "Couldn't read the session", vim.log.levels.ERROR)
      return
    end
    local data = res.data or {}
    view.entries = data.entries or {}
    view.leaf = str(data.leafId)
    render(view, keep_id)
  end)
end

local function ensure_idle(view)
  if Bridge.busy(view.session) then
    Bridge.notify("Lindverne is still working; wait or abort (<M-c>) first", vim.log.levels.WARN)
    return false
  end
  return true
end

local function is_user(e)
  return e and e.type == "message" and type(e.message) == "table" and e.message.role == "user"
end

--- Move to `e`; afterwards check that Pi moved, then redraw the chat.
local function go(view, e, summarize, instructions)
  local session = view.session
  if not ensure_idle(view) then
    return
  end
  local user_text = is_user(e) and Bridge.content_text(e.message.content) or nil
  local expected = is_user(e) and str(e.parentId) or e.id
  if expected == view.leaf then
    close(view)
    if user_text then
      Bridge.set_prompt(session, user_text)
    else
      Bridge.notify("Already there")
    end
    return
  end
  close(view)
  local cmd = "/nvim-tree goto " .. e.id
  if summarize then
    cmd = cmd .. " summarize" .. (instructions and instructions ~= "" and (" " .. one_line(instructions)) or "")
    Bridge.notify("Summarizing the branch you're leaving…")
  end
  Bridge.command(session, cmd, function(res)
    if not res.success then
      return
    end
    Bridge.request(session, { type = "get_entries" }, function(after)
      local data = after.success and after.data or {}
      local leaf = str(data.leafId)
      local moved = false
      for i = #(data.entries or {}), 1, -1 do
        local x = data.entries[i]
        if x.id == leaf then
          moved = x.type == "custom" and x.customType == "nvim-tree:moved" and type(x.data) == "table" and x.data.target == e.id
          break
        end
      end
      if not moved then
        return -- the extension already said why
      end
      Bridge.rebuild_chat(session)
      if user_text then
        Bridge.set_prompt(session, user_text)
        Bridge.notify("Back before that message; edit it and send to branch off")
      else
        session.chat:ensure_shown_and_focus_prompt()
        Bridge.notify("Continuing from there")
      end
    end)
  end)
end

local function fork(view, e)
  local session = view.session
  if not is_user(e) then
    Bridge.notify("A fork starts from one of your messages (lines marked )", vim.log.levels.WARN)
    return
  end
  if not ensure_idle(view) then
    return
  end
  close(view)
  Bridge.request(session, { type = "fork", entryId = e.id }, function(res)
    if not res.success then
      Bridge.notify(res.error or "Fork failed", vim.log.levels.ERROR)
      return
    end
    local data = res.data or {}
    if data.cancelled then
      Bridge.notify("Fork was cancelled", vim.log.levels.WARN)
      return
    end
    Bridge.request(session, { type = "get_state" }, function(state)
      local file = state.success and state.data and str(state.data.sessionFile)
      local Manager = require("pi.sessions.manager")
      if file and Manager._load_session then
        Manager._load_session(session, file)
      else
        Bridge.rebuild_chat(session)
      end
      Bridge.set_prompt(session, str(data.text) or Bridge.content_text(e.message.content))
      Bridge.notify("Forked into a new session; the old one is in <leader>lr")
    end)
  end)
end

local function label(view, e)
  local current = nil
  for _, row in ipairs(view.rows) do
    if row.id == e.id then
      current = row.label
    end
  end
  vim.ui.input({ prompt = "Label (empty clears): ", default = current or "" }, function(text)
    if text == nil then
      return
    end
    Bridge.command(view.session, ("/nvim-tree label %s %s"):format(e.id, one_line(text)), function(res)
      if res.success then
        load(view, e.id)
      end
    end)
  end)
end

local function show(view, e)
  local lines = vim.split(full_text(e), "\n", { plain = true })
  vim.lsp.util.open_floating_preview(lines, "markdown", {
    border = "rounded",
    focus_id = "lindverne-tree-entry",
    max_width = math.floor(vim.o.columns * 0.6),
    max_height = math.floor(vim.o.lines * 0.6),
    wrap = true,
  })
end

local function map(view, key, fn, desc)
  vim.keymap.set("n", key, function()
    local row = current_row(view)
    local e = row and view.by_id[row.id]
    if e or not desc:match("^entry") then
      fn(e)
    end
  end, { buffer = view.buf, nowait = true, desc = desc })
end

--- Undo your last message: go back to just before it and put its text in the
--- prompt (what choosing it in the tree does). The reply stays in the tree.
function M.undo()
  local session = Bridge.require_session()
  if not session then
    return
  end
  Bridge.request(session, { type = "get_entries" }, function(res)
    if not res.success then
      Bridge.notify(res.error or "Couldn't read the session", vim.log.levels.ERROR)
      return
    end
    local by_id = {}
    for _, e in ipairs(res.data.entries or {}) do
      by_id[e.id] = e
    end
    local leaf = str(res.data.leafId)
    local e = leaf and by_id[leaf]
    while e and not is_user(e) do
      e = type(e.parentId) == "string" and by_id[e.parentId] or nil
    end
    if not e then
      Bridge.notify("Nothing to undo")
      return
    end
    go({ session = session, leaf = leaf }, e, false)
  end)
end

---@param opts? { mode?: "tree"|"fork" }
function M.open(opts)
  opts = opts or {}
  local session = Bridge.require_session()
  if not session then
    return
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "lindverne-tree"
  local width = math.floor(vim.o.columns * 0.85)
  local height = math.floor((vim.o.lines - vim.o.cmdheight) * 0.8)
  local border = "rounded"
  pcall(function()
    border = require("pi.config").options.dialog.border or border
  end)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - vim.o.cmdheight - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = border,
    title = " Session tree ",
    title_pos = "center",
  })
  local wo = vim.wo[win]
  wo.wrap = false
  wo.cursorline = true
  wo.signcolumn = "yes:1"
  wo.foldexpr = "v:lua.require'lindverne.tree'.foldexpr()"
  wo.foldmethod = "expr"
  wo.foldlevel = 99
  wo.foldtext = ""
  wo.fillchars = "fold: ,eob: "
  pcall(function()
    wo.winhighlight = require("pi.ui.highlights").DIALOG_WINHIGHLIGHT
  end)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "  Loading…" })
  vim.bo[buf].modifiable = false

  local view = {
    session = session, buf = buf, win = win, rows = {}, by_id = {}, entries = {},
    filter = opts.mode == "fork" and "user" or "default", mode = opts.mode or "tree",
  }
  views[buf] = view
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    once = true,
    callback = function()
      views[buf] = nil
    end,
  })
  vim.api.nvim_create_autocmd("WinLeave", {
    buffer = buf,
    callback = function()
      -- Leaving for the K preview is fine; leaving elsewhere closes the tree.
      vim.schedule(function()
        local cur = vim.api.nvim_get_current_win()
        if cur ~= win and vim.api.nvim_win_get_config(cur).relative == "" then
          close(view)
        end
      end)
    end,
  })

  map(view, "<CR>", function(e)
    if view.mode == "fork" then
      fork(view, e)
    else
      go(view, e, false)
    end
  end, "entry: go here")
  map(view, "S", function(e)
    vim.ui.input({ prompt = "Summary focus (optional, <Esc> cancels): " }, function(text)
      if text ~= nil then
        go(view, e, true, text)
      end
    end)
  end, "entry: go here, summarizing the branch you leave")
  map(view, "F", function(e)
    fork(view, e)
  end, "entry: fork a new session from this message")
  map(view, "m", function(e)
    label(view, e)
  end, "entry: label")
  map(view, "K", function(e)
    show(view, e)
  end, "entry: show in full")
  map(view, "f", function()
    local row = current_row(view)
    local i = 1
    for k, name in ipairs(FILTERS) do
      if name == view.filter then
        i = k % #FILTERS + 1
      end
    end
    view.filter = FILTERS[i]
    render(view, row and row.id)
  end, "cycle filter")
  map(view, "r", function()
    local row = current_row(view)
    load(view, row and row.id)
  end, "reload")
  map(view, "gh", function()
    render(view, view.here)
  end, "jump to where you are")
  map(view, "q", function()
    close(view)
  end, "close")
  map(view, "<Esc>", function()
    close(view)
  end, "close")

  load(view)
end

return M
