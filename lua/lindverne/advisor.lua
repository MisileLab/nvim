-- The advisor (npm:@ian-pascoe/pi-advisor) in pi.nvim.
--
-- In Pi's terminal UI the advisor draws its own widgets; pi.nvim draws none of
-- them, so `/advisor` and its findings showed nothing here. This renders:
--   * its status entries (`/advisor`, `/advisor status`, after each change)
--   * its findings and other extension messages (via bridge.lua)
-- and turns a bare `/advisor` into a settings menu (the terminal UI's menu is
-- a TUI component that RPC mode can't show). `/advisor on`, `/advisor set …`
-- and the rest still go to the extension as typed.

local Bridge = require("lindverne.bridge")

local M = {}

local SEVERITY_HL = { blocker = "DiagnosticError", concern = "DiagnosticWarn", nit = "DiagnosticHint" }
local STATE = {
  armed = { "watching", "DiagnosticOk" },
  reviewing = { "reviewing", "DiagnosticInfo" },
  idle = { "watching", "DiagnosticOk" },
  disabled = { "off", "Comment" },
  paused = { "paused", "DiagnosticWarn" },
  private = { "not available in an advisor session", "Comment" },
}

local function val(v)
  if v == nil or v == vim.NIL then
    return nil
  end
  return v
end

local function show_value(v)
  v = val(v)
  if v == nil then
    return "—"
  elseif type(v) == "table" then
    return table.concat(vim.tbl_map(tostring, v), ", ")
  end
  return tostring(v)
end

local function one_line(s)
  return vim.trim((tostring(s):gsub("%s+", " ")))
end

local function tokens(n)
  n = tonumber(n) or 0
  return n >= 1e6 and ("%.1fM tok"):format(n / 1e6) or n >= 1e3 and ("%dk tok"):format(n / 1e3) or (n .. " tok")
end

---------------------------------------------------------------------------
-- Renderers (pi.nvim `entry_renderers`)

function M.render_status(entry)
  local d = type(entry.data) == "table" and entry.data or {}
  local s = type(d.settings) == "table" and d.settings or {}
  local state = STATE[d.state] or { tostring(d.state or "?"), "Comment" }
  local head = { { "  ⚖ Advisor ", "Title" }, { state[1], state[2] } }
  local model = val(d.effectiveModel) or val(s.model) or "follows the agent's model"
  local info = { model }
  local think = val(d.effectiveThinkingLevel) or val(s.thinkingLevel)
  if think then
    info[#info + 1] = think
  end
  if (tonumber(d.backlog) or 0) > 0 then
    info[#info + 1] = d.backlog .. " queued"
  end
  if type(d.usage) == "table" and val(d.usage.total) then
    info[#info + 1] = tokens(d.usage.total)
  end
  if val(d.cost) then
    info[#info + 1] = ("$%.2f"):format(d.cost)
  end
  head[#head + 1] = { "  " .. table.concat(info, " · "), "Comment" }
  local lines = { head }
  for _, change in ipairs(type(d.changes) == "table" and d.changes or {}) do
    local opts = type(change.options) == "table" and change.options or {}
    local value = val(opts[change.key])
    local text = value == nil and "inherited" or show_value(value)
    if change.key == "prompt" and value ~= nil then
      text = "(edited)"
    end
    lines[#lines + 1] = {
      { "    " .. tostring(change.key) .. " → ", "Comment" },
      { text, "Special" },
      { "  (" .. tostring(change.scope or "session") .. ")", "Comment" },
    }
  end
  local err = val(d.error)
  if err then
    lines[#lines + 1] = { { "    ✗ " .. tostring(err), "DiagnosticError" } }
  end
  return lines
end

--- Extension messages (role "custom"); advisor findings get their own look.
function M.render_message(entry)
  local d = type(entry.data) == "table" and entry.data or {}
  local details = type(d.details) == "table" and d.details or nil
  if d.customType == "pi-advisor" and details and details.message then
    local sev = tostring(details.severity or "note")
    local lines = { { { "  ⚖ Advisor ", "Title" }, { sev, SEVERITY_HL[sev] or "Comment" } } }
    for _, line in ipairs(vim.split(tostring(details.message), "\n", { plain = true })) do
      lines[#lines + 1] = { { "    " .. line, "Normal" } }
    end
    local ev = type(details.evidence) == "table" and details.evidence or {}
    if val(ev.quote) then
      lines[#lines + 1] = { { "    ❝ " .. one_line(ev.quote) .. " ❞", "Comment" } }
    end
    return lines
  end
  local text = Bridge.content_text(d.content)
  if vim.trim(text) == "" then
    return nil
  end
  local lines = { { { "  ● ", "DiagnosticInfo" }, { tostring(d.customType or "extension"), "Title" } } }
  for _, line in ipairs(vim.split(text, "\n", { plain = true })) do
    lines[#lines + 1] = { { "    " .. line, "Normal" } }
  end
  return lines
end

function M.render_branch_summary(entry)
  local d = type(entry.data) == "table" and entry.data or {}
  local lines = { { { "   ", "Special" }, { "Summary of the branch you left", "Title" } } }
  local body = vim.split(vim.trim(tostring(d.summary or "")), "\n", { plain = true })
  for i, line in ipairs(body) do
    if i > 12 then
      lines[#lines + 1] = { { ("    … %d more lines (K on it in the tree shows all)"):format(#body - 12), "Comment" } }
      break
    end
    lines[#lines + 1] = { { "    " .. line, "Comment" } }
  end
  return lines
end

function M.render_moved()
  return { { { "  ↶ continued from an earlier point (session tree)", "Comment" } } }
end

---------------------------------------------------------------------------
-- /advisor menu

local latest ---@type table? data of the last pi-advisor-status entry seen

local ORDER = {
  "model", "thinkingLevel", "reviewEvery", "includeSubagents", "allowedTools", "catchUpThreshold",
  "maxFindingsPerReview", "maxNitsPerRequest", "maxToolCalls", "maxCorrectiveTurns", "reviewTimeoutMs",
  "seedBudgetTokens", "maxSessionTokens", "maxToolResultChars", "anthropicLongCache", "prompt",
}
local LEVELS = { "off", "minimal", "low", "medium", "high", "xhigh", "max" }
local BOOL = { includeSubagents = true, anthropicLongCache = true }
local INT = {
  maxFindingsPerReview = true, maxNitsPerRequest = true, maxToolCalls = true,
  maxCorrectiveTurns = true, reviewTimeoutMs = true, maxToolResultChars = true,
}
local SCOPES = {
  { label = "This session only", flag = "" },
  { label = "This project", flag = " --project" },
  { label = "Everywhere (global)", flag = " --global" },
}

local function select(items, prompt, format, cb)
  vim.ui.select(items, { prompt = prompt, format_item = format }, function(choice)
    if choice ~= nil then
      cb(choice)
    end
  end)
end

local function input(prompt, default, cb)
  vim.ui.input({ prompt = prompt, default = default }, function(text)
    if text ~= nil and vim.trim(text) ~= "" then
      cb(vim.trim(text))
    end
  end)
end

local function run(session, text)
  Bridge.command(session, text)
end

local function with_scope(session, build)
  select(SCOPES, "Apply to", function(s)
    return s.label
  end, function(scope)
    run(session, build(scope.flag))
  end)
end

local INHERIT = "↺ inherit (remove this override)"

--- Ask for a value of `key`, then `done(json)`; INHERIT clears it instead.
local function ask_value(session, key, current, done, inherit)
  local function number(prompt, extra)
    input(prompt, current ~= nil and tostring(current) or "", function(text)
      if extra and text == extra then
        return done(vim.json.encode(extra))
      end
      local n = tonumber(text)
      if not n then
        return Bridge.notify("Not a number: " .. text, vim.log.levels.WARN)
      end
      done(tostring(math.floor(n)))
    end)
  end
  local function choose(options, prompt, cb)
    local items = vim.list_extend({ INHERIT }, options)
    select(items, prompt, nil, function(choice)
      if choice == INHERIT then
        return inherit()
      end
      cb(choice)
    end)
  end

  if key == "model" then
    Bridge.request(session, { type = "get_available_models" }, function(res)
      local refs = {}
      for _, m in ipairs(res.success and res.data and res.data.models or {}) do
        refs[#refs + 1] = m.provider .. "/" .. m.id
      end
      choose(refs, "Advisor model (inherit = follow the agent)", function(ref)
        done(vim.json.encode(ref))
      end)
    end)
  elseif key == "thinkingLevel" then
    choose(LEVELS, "Advisor thinking level", function(l)
      done(vim.json.encode(l))
    end)
  elseif BOOL[key] then
    choose({ "true", "false" }, key, done)
  elseif key == "reviewEvery" then
    choose({ "turn", "request", "every N turns…" }, "Review every", function(c)
      if c == "every N turns…" then
        number("Review every N turns: ")
      else
        done(vim.json.encode(c))
      end
    end)
  elseif key == "catchUpThreshold" then
    choose({ "off", "number…" }, key, function(c)
      if c == "off" then
        done(vim.json.encode("off"))
      else
        number(key .. ": ")
      end
    end)
  elseif key == "seedBudgetTokens" or key == "maxSessionTokens" then
    choose({ "auto", "number…" }, key, function(c)
      if c == "auto" then
        done(vim.json.encode("auto"))
      else
        number(key .. ": ")
      end
    end)
  elseif key == "allowedTools" then
    choose({ "edit the list…" }, "Allowed tools", function()
      input("Allowed tools (comma-separated): ", show_value(current), function(text)
        local tools = vim.tbl_filter(function(t)
          return t ~= ""
        end, vim.tbl_map(vim.trim, vim.split(text, ",", { plain = true })))
        done(vim.json.encode(tools))
      end)
    end)
  elseif INT[key] then
    choose({ "number…" }, key, function()
      number(key .. ": ")
    end)
  end
end

local function open_menu(session, status)
  local s = type(status.settings) == "table" and status.settings or {}
  local src = type(status.sources) == "table" and status.sources or {}
  local on = s.enabled == true
  local items = {
    { label = on and "● Advisor is on — turn off" or "○ Advisor is off — turn on", key = "enabled" },
  }
  for _, key in ipairs(ORDER) do
    local shown = key == "prompt" and "(edit in a buffer)" or show_value(s[key])
    if key == "model" and val(s.model) == nil then
      shown = "follows the agent"
    end
    if vim.fn.strchars(shown) > 40 then
      shown = vim.fn.strcharpart(shown, 0, 39) .. "…"
    end
    items[#items + 1] = {
      label = ("%-21s %-41s %s"):format(key, shown, src[key] and src[key] ~= "default" and ("[" .. src[key] .. "]") or ""),
      key = key,
    }
  end

  select(items, "Advisor settings", function(item)
    return item.label
  end, function(item)
    local key = item.key
    if key == "enabled" then
      return with_scope(session, function(flag)
        return "/advisor " .. (on and "off" or "on") .. flag
      end)
    end
    if key == "prompt" then
      return with_scope(session, function(flag)
        return "/advisor prompt" .. flag
      end)
    end
    ask_value(session, key, val(s[key]), function(json)
      with_scope(session, function(flag)
        return ("/advisor set %s %s%s"):format(key, json, flag)
      end)
    end, function()
      with_scope(session, function(flag)
        return ("/advisor inherit %s%s"):format(key, flag)
      end)
    end)
  end)
end

function M.menu()
  local session = Bridge.require_session()
  if not session then
    return
  end
  latest = nil
  Bridge.command(session, "/advisor status", function(res)
    if not res.success then
      return
    end
    -- The status entry arrives before the command's response.
    if not latest then
      Bridge.notify("The advisor didn't answer; is npm:@ian-pascoe/pi-advisor loaded?", vim.log.levels.WARN)
      return
    end
    if latest.state == "private" then
      return
    end
    open_menu(session, latest)
  end)
end

function M.install()
  Bridge.on_event(function(msg)
    local e = msg.type == "entry_appended" and msg.entry or nil
    if e and e.type == "custom" and e.customType == "pi-advisor-status" and type(e.data) == "table" then
      latest = e.data
    end
  end)
  Bridge.slash("advisor", "Advisor settings menu, or on, off, status, set …", function(args)
    if args ~= "" then
      return false -- `/advisor on`, `/advisor set …` etc. go to the extension
    end
    M.menu()
  end, false)
end

M.renderers = {
  ["pi-advisor-status"] = M.render_status,
  ["lindverne:message"] = M.render_message,
  ["lindverne:branch-summary"] = M.render_branch_summary,
  ["nvim-tree:moved"] = M.render_moved,
}

return M
