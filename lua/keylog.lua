-- Records keys typed in normal, visual and operator-pending mode so the habits
-- can be reviewed later. Insert and replace mode are never recorded, so typed
-- text stays out of the log. For : commands only the command name is kept
-- (":s", ":w"), and for / and ? searches only the pattern length.
--
-- Log: stdpath("state")/keylog.tsv, one line per key:
--   epoch_ms <TAB> pid <TAB> mode <TAB> key <TAB> filetype
-- pid separates interleaved Neovim instances. :Keylog start|stop|status

local M = {}

local path = vim.fn.stdpath("state") .. "/keylog.tsv"
local ns = vim.api.nvim_create_namespace("cfg_keylog")
local pid = vim.fn.getpid()
local pending = {}
local active = false

local function now_ms()
  local sec, usec = vim.uv.gettimeofday()
  return sec * 1000 + math.floor(usec / 1000)
end

local function flush()
  if #pending == 0 then
    return
  end
  local f = io.open(path, "a")
  if f then
    f:write(table.concat(pending, "\n"), "\n")
    f:close()
  end
  pending = {}
end

local function record(mode, key)
  pending[#pending + 1] = table.concat({ now_ms(), pid, mode, key, vim.bo.filetype }, "\t")
  if #pending >= 200 then
    flush()
  end
end

-- n* covers operator-pending (no, nov, ...); \22 is blockwise visual.
local function recorded_mode(mode)
  local c = mode:sub(1, 1)
  return c == "n" or c == "v" or c == "V" or c == "\22"
end

local function on_key(_, typed)
  if typed == nil or typed == "" then
    return
  end
  local mode = vim.api.nvim_get_mode().mode
  if recorded_mode(mode) then
    record(mode, vim.fn.keytrans(typed))
  end
end

local function on_cmdline_leave()
  if vim.v.event.abort then
    return
  end
  local kind = vim.fn.getcmdtype()
  local line = vim.fn.getcmdline()
  if kind == ":" then
    local ok, parsed = pcall(vim.api.nvim_parse_cmd, line, {})
    record("c", ":" .. (ok and parsed.cmd or "?"))
  elseif kind == "/" or kind == "?" then
    record("c", kind .. "#" .. #line)
  end
end

function M.start()
  if active then
    return
  end
  active = true
  vim.on_key(function(key, typed)
    pcall(on_key, key, typed)
  end, ns)
  local group = vim.api.nvim_create_augroup("cfg_keylog", { clear = true })
  vim.api.nvim_create_autocmd("CmdlineLeave", {
    group = group,
    callback = function()
      pcall(on_cmdline_leave)
    end,
  })
  vim.api.nvim_create_autocmd({ "VimLeavePre", "FocusLost" }, { group = group, callback = flush })
end

function M.stop()
  if not active then
    return
  end
  active = false
  vim.on_key(nil, ns)
  vim.api.nvim_create_augroup("cfg_keylog", { clear = true })
  flush()
end

vim.api.nvim_create_user_command("Keylog", function(args)
  local sub = args.args
  if sub == "start" then
    M.start()
  elseif sub == "stop" then
    M.stop()
  else
    flush()
    vim.notify(("keylog %s, %s"):format(active and "on" or "off", path))
  end
end, {
  nargs = "?",
  complete = function()
    return { "start", "stop", "status" }
  end,
  desc = "Key habit log",
})

M.start()

return M
