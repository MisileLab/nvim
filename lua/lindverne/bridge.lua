-- Glue between this config and pi.nvim's internals, kept in one place so a
-- pi.nvim update that moves them breaks here, loudly, and nowhere else.
--
-- What it touches in pi.nvim, beyond its documented setup options:
--   session.rpc:send / session.rpc._handler   requests, and the chat rebuild
--   require("pi.commands").SlashCommands      Neovim-side /tree, /fork, /advisor
--   require("pi.ui.extension").handle         set_editor_text
--   require("pi.ui.chat").on_message_end      extension messages (role "custom")

local M = {}

local Notify = function(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "Lindverne" })
end
M.notify = Notify

---@return table? session the current tab's running pi.nvim session
function M.session()
  local ok, Manager = pcall(require, "pi.sessions.manager")
  local session = ok and Manager.get() or nil
  if session and session.rpc and session.rpc:is_running() then
    return session
  end
end

--- The current session, or nil after telling the user why there is none.
function M.require_session()
  local session = M.session()
  if not session then
    Notify("Lindverne isn't running in this tab (<leader>ll starts it)", vim.log.levels.WARN)
  end
  return session
end

--- Whether Lindverne is busy; tree moves and forks must wait for it.
function M.busy(session)
  local chat = session.chat
  return chat:is_streaming() or (chat.is_compacting and chat:is_compacting())
end

local seq = 0
local PREFIX = "lindverne:"

--- Send an RPC command; `cb(response)` runs on the main loop. Our ids carry a
--- prefix so `map_event` can leave our own responses untouched.
function M.request(session, cmd, cb)
  seq = seq + 1
  cmd.id = PREFIX .. seq
  local sent = session.rpc:send(cmd, function(res)
    vim.schedule(function()
      cb(res)
    end)
  end)
  if not sent then
    vim.schedule(function()
      cb({ success = false, error = "Lindverne isn't running" })
    end)
  end
end

--- Run an extension command (e.g. "/nvim-tree goto <id>") without echoing it
--- in the chat. Pi answers once the command's handler has finished.
function M.command(session, text, cb)
  M.request(session, { type = "prompt", message = text }, function(res)
    if not res.success then
      Notify(res.error or ("Failed: " .. text), vim.log.levels.ERROR)
    end
    if cb then
      cb(res)
    end
  end)
end

--- Redraw the chat from what pi reports now. pi.nvim has no public call for
--- this; a compaction boundary triggers exactly that rebuild (clear history,
--- `get_entries`, replay), so feed it one.
function M.rebuild_chat(session)
  local handler = session.rpc._handler
  if type(handler) ~= "function" then
    Notify("Couldn't redraw the chat (pi.nvim changed); <leader>lx then <leader>lc reloads it", vim.log.levels.WARN)
    return
  end
  handler({ type = "entry_appended", entry = { type = "compaction" } })
end

--- Put text in the chat prompt (keeps anything already typed below it).
function M.set_prompt(session, text)
  if text and text ~= "" then
    session.chat:restore_draft({ text = text, attachments = {} })
  end
  session.chat:ensure_shown_and_focus_prompt()
end

---------------------------------------------------------------------------
-- Text helpers shared by the tree view and the renderers.

--- Plain text of a message `content` (string or list of parts).
function M.content_text(content)
  if type(content) == "string" then
    return content
  end
  local parts = {}
  if type(content) == "table" then
    for _, part in ipairs(content) do
      if type(part) == "string" then
        parts[#parts + 1] = part
      elseif type(part) == "table" and part.type == "text" and type(part.text) == "string" then
        parts[#parts + 1] = part.text
      elseif type(part) == "table" and part.type == "image" then
        parts[#parts + 1] = "[image]"
      end
    end
  end
  return table.concat(parts, "\n")
end

--- Lines → { { { text, hl } } } for pi.nvim's entry_renderers.
function M.styled(lines, hl, prefix, prefix_hl)
  local out = {}
  for _, line in ipairs(lines) do
    local row = {}
    if prefix then
      row[#row + 1] = { prefix, prefix_hl or hl }
    end
    row[#row + 1] = { line, hl }
    out[#out + 1] = row
  end
  return out
end

---------------------------------------------------------------------------
-- RPC event mapping (pi.nvim's `rpc.map_event` hook).

local event_hooks = {} ---@type fun(msg: table)[]

--- Run `fn(msg)` on every incoming event, before pi.nvim sees it. It may
--- change `msg` in place.
function M.on_event(fn)
  event_hooks[#event_hooks + 1] = fn
end

-- pi.nvim renders only `custom` entries (through entry_renderers). Extension
-- messages (pi.sendMessage, e.g. advisor findings) and branch summaries are
-- other entry types it skips when it rebuilds a chat, so present them as
-- custom entries there. Live, messages are handled in `install()` below.
local function adapt_entries(entries)
  for _, entry in ipairs(entries) do
    if entry.type == "custom_message" and entry.display ~= false then
      entry.type = "custom"
      entry.data = { customType = entry.customType, content = entry.content, details = entry.details }
      entry.customType = "lindverne:message"
    elseif entry.type == "branch_summary" then
      entry.type = "custom"
      entry.data = { summary = entry.summary, fromId = entry.fromId }
      entry.customType = "lindverne:branch-summary"
    end
  end
end

---@param msg table
---@return table
function M.map_event(msg)
  if msg.type == "response" and not (type(msg.id) == "string" and vim.startswith(msg.id, PREFIX)) then
    local data = type(msg.data) == "table" and msg.data or nil
    if data and msg.command == "get_entries" and type(data.entries) == "table" then
      adapt_entries(data.entries)
    elseif data and msg.command == "get_commands" and type(data.commands) == "table" then
      -- The tree bridge isn't for typing; Neovim offers /tree instead.
      data.commands = vim.tbl_filter(function(c)
        return c.name ~= "nvim-tree"
      end, data.commands)
    end
  end
  for _, fn in ipairs(event_hooks) do
    local ok, err = pcall(fn, msg)
    if not ok then
      vim.schedule(function()
        Notify("event hook: " .. tostring(err), vim.log.levels.ERROR)
      end)
    end
  end
  return msg
end

---------------------------------------------------------------------------
-- Slash commands handled in Neovim (typed in the chat prompt).

local slash = {} ---@type table<string, { description: string, run: fun(args: string): boolean? }>

--- Register `/name`. `run(args)` returns false to pass the text on to pi
--- instead (e.g. `/advisor on` goes to the extension; bare `/advisor` doesn't).
--- `listed = false` keeps it out of completion (pi lists it already).
function M.slash(name, description, run, listed)
  slash[name] = { description = description, run = run, listed = listed ~= false }
end

local installed = false

function M.install()
  if installed then
    return
  end
  installed = true

  local SlashCommands = require("pi.commands").SlashCommands
  local list, execute = SlashCommands.list, SlashCommands.execute
  SlashCommands.list = function()
    local result = list()
    for name, cmd in pairs(slash) do
      if cmd.listed then
        result[#result + 1] = { name = name, description = cmd.description, source = "pi.nvim" }
      end
    end
    return result
  end
  SlashCommands.execute = function(text)
    local name, args = text:match("^/([^%s]+)%s*(.*)$")
    local cmd = name and slash[name]
    if cmd and not text:find("\n", 1, true) and cmd.run(vim.trim(args)) ~= false then
      return true
    end
    return execute(text)
  end

  -- set_editor_text (an extension filling the prompt) only warns in pi.nvim.
  local Extension = require("pi.ui.extension")
  local handle = Extension.handle
  Extension.handle = function(session, msg)
    if msg.method == "set_editor_text" then
      if type(msg.text) == "string" then
        session.chat:restore_draft({ text = msg.text, attachments = {} })
      end
      return
    end
    if msg.method == "setTitle" then
      return
    end
    return handle(session, msg)
  end

  -- Live extension messages: pi.nvim drops role "custom" messages.
  local Chat = require("pi.ui.chat")
  local on_message_end = Chat.on_message_end
  local live = 0
  Chat.on_message_end = function(self, msg)
    local m = msg and msg.message
    if type(m) == "table" and m.role == "custom" and m.display ~= false then
      live = live + 1
      self:append_custom_entry({
        type = "custom",
        id = "lindverne-live-" .. live,
        customType = "lindverne:message",
        data = { customType = m.customType, content = m.content, details = m.details },
        timestamp = m.timestamp,
      })
    end
    return on_message_end(self, msg)
  end
end

return M
