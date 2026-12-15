-- Lindverne (the local Pi research tutor) in a chat panel, via pi.nvim.
--
-- pi.nvim runs `lindverne --mode rpc` per tab, in the tab's working directory
-- (Lindverne only changes files under the directory it starts in), and draws
-- the chat from Neovim buffers. Extension dialogs (quiz, ask_user_question,
-- /account, /reviewer) open as pi.nvim dialogs; the quiz and
-- ask_user_question extensions fall back to dialogs outside Pi's terminal UI.
--
--   <leader>ll  open / hide the chat (side)    <leader>lF  float layout
--   <leader>lc  continue last session          <leader>lr  resume a session
--   <leader>lm  mention file / selection       <leader>la  next pending dialog
--   <leader>lx  stop Lindverne for this tab
--   <leader>lt  session tree (also /tree)      <leader>lu  undo last message (/undo)
--   <leader>lA  advisor settings (/advisor)    /fork  new session from a message
-- Tree, native dialogs and advisor rendering: lua/lindverne/.
--   ⌘L          chat ↔ code: from the chat back to the last code window,
--               from code to the prompt (opens the chat if hidden)
--   ⌘J/⌘K       scroll the chat history from any window (6 lines)
-- In the chat: <C-q> hide, <M-c> or <C-c> abort, <C-o> expand/collapse blocks,
--   prompt and history: scroll history with <M-k>/<M-j> (6 lines),
--   <M-u>/<M-d> (15 lines), <M-g> bottom, <M-r> start of the latest reply
--   (the prompt's status line shows Alt-j/k and Cmd-L while idle, the
--   history's title lists the scroll keys),
--   prompt: <S-Up>/<S-Down> history/attachments,
--   <M-m>/<M-M> model, <M-t>/<M-T> thinking, <M-n> new session.

-- Through an interactive login zsh: Neovide started from the Dock has neither
-- ~/.local/bin nor pnpm's bin (where `pi` lives) on PATH, and the launcher
-- falls back to the shell's EXA_API_KEY. zsh prints nothing to stdout here,
-- which matters because stdout is the RPC channel.
local cmd = { "/bin/zsh", "-ilc", "exec lindverne --mode rpc" }

-- pi.nvim's generic tool block shows "the first one-line string argument"
-- while a tool runs, and Lua table order is arbitrary, so for `quiz` that can
-- be correctAnswer or the explanation, i.e. the answer before you answer.
-- Show only the question. The result block (verdict, explanation) is
-- rendered after you answer, as intended. pi.nvim has no renderer config, so
-- this wraps its lookup; drop it if pi.nvim gains a quiz renderer.
local function guard_quiz_renderer()
  local Tools = require("pi.ui.chat.tools")
  if Tools._quiz_guarded then
    return
  end
  local get = Tools.get_renderer
  local base = get("quiz")
  local quiz = vim.tbl_extend("force", {}, base, {
    output_visible = 8, -- verdict + correct answer + explanation, collapsed
    on_start = function(history, args)
      if base.on_start then
        base.on_start(history, args and { question = args.question } or nil)
      end
    end,
  })
  Tools.get_renderer = function(name)
    if name == "quiz" then
      return quiz
    end
    return get(name)
  end
  Tools._quiz_guarded = true
end

local function chat_keymaps(pi)
  local group = vim.api.nvim_create_augroup("pi-keymaps", { clear = true })
  local function map(buf, key, action, modes)
    vim.keymap.set(modes or { "n", "i", "v" }, key, action, { buffer = buf })
  end

  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = { "pi-chat-history", "pi-chat-prompt", "pi-chat-attachments" },
    callback = function(ev)
      map(ev.buf, "<C-q>", "<Cmd>PiToggleChat<CR>")
      map(ev.buf, "<M-c>", "<Cmd>PiAbort<CR>")
      map(ev.buf, "<C-o>", pi.toggle_history_blocks)
    end,
  })
  -- Scroll history from the prompt or the history itself. Not
  -- <C-Up>/<C-Down>: macOS gives those to Mission Control. Left Option is
  -- Meta in Neovide. 6 lines a step: at 2, the key log showed <M-k>/<M-j>
  -- held in runs of 6-8 and <M-u>/<M-d> never used.
  local function scroll_keys(buf)
    map(buf, "<M-k>", function() pi.scroll_chat_history("up", 6) end)
    map(buf, "<M-j>", function() pi.scroll_chat_history("down", 6) end)
    map(buf, "<M-u>", function() pi.scroll_chat_history("up") end)
    map(buf, "<M-d>", function() pi.scroll_chat_history("down") end)
    map(buf, "<M-g>", pi.scroll_chat_history_to_bottom)
    map(buf, "<M-r>", pi.scroll_chat_history_to_first_agent_response)
  end

  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "pi-chat-history",
    callback = function(ev)
      map(ev.buf, "<S-Down>", pi.focus_chat_prompt)
      scroll_keys(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "pi-chat-prompt",
    callback = function(ev)
      map(ev.buf, "<S-Up>", pi.focus_chat_history)
      map(ev.buf, "<S-Down>", pi.focus_chat_attachments)
      scroll_keys(ev.buf)
      map(ev.buf, "<M-m>", pi.cycle_model)
      map(ev.buf, "<M-M>", pi.select_model)
      map(ev.buf, "<M-t>", pi.cycle_thinking_level)
      map(ev.buf, "<M-T>", pi.select_thinking_level)
      map(ev.buf, "<M-n>", pi.new_session)
    end,
  })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "pi-chat-attachments",
    callback = function(ev)
      map(ev.buf, "<S-Up>", pi.focus_chat_prompt)
    end,
  })
end

-- The prompt's status line is pi.nvim's hint line. Its `controls` item shows
-- "/ commands · @ files" while idle, which the chat's welcome text already
-- says; show the reading keys there instead. While Lindverne works, the same
-- hints as pi.nvim's `controls` (builtin.controls in
-- lua/pi/ui/chat/statusline.lua, not exported, so copied; re-check on update).
-- Plain "Alt-"/"Cmd-" like pi's own "Alt-Enter": ⌥/⌘ come from the fallback
-- font. A separate item doesn't fit: the panel is 80 columns and the model
-- name would be cut.
local function key_hint(...)
  local chunks = {}
  for i, pair in ipairs({ ... }) do
    chunks[#chunks + 1] = { pair[1], "PiStatusLineKey" }
    chunks[#chunks + 1] = { " " .. pair[2] .. (i < select("#", ...) and " · " or ""), "PiStatusLine" }
  end
  return chunks
end

local function controls_with_keys(state)
  if state.can_steer then
    return key_hint({ "Enter", "steer" }, { "Alt-Enter", "queue" }, { "Ctrl-C", "abort" })
  elseif state.activity then
    return key_hint({ "Ctrl-C", "abort" })
  end
  return key_hint({ "Alt-j/k", "scroll" }, { "Cmd-L", "code" })
end

-- ⌘L: chat ↔ code. pi.nvim ships focus functions but no toggle, and
-- <C-w>p doesn't work from the prompt's Insert mode (<C-w> deletes a word
-- there). The last code window is kept per tab, since each tab has its own
-- chat.
local chat_fts = { ["pi-chat-history"] = true, ["pi-chat-prompt"] = true, ["pi-chat-attachments"] = true }

local function is_code_win(win)
  return vim.api.nvim_win_is_valid(win)
    and vim.api.nvim_win_get_config(win).relative == ""
    and not chat_fts[vim.bo[vim.api.nvim_win_get_buf(win)].filetype]
end

local function chat_code_toggle(pi)
  local cur = vim.api.nvim_get_current_win()
  if not chat_fts[vim.bo.filetype] then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "pi-chat-prompt" then
        return pi.focus_chat_prompt()
      end
    end
    return vim.cmd("Pi layout=side") -- hidden or not started: open it
  end
  local target = vim.t.lindverne_code_win
  if not (target and is_code_win(target)) then
    target = nil
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if win ~= cur and is_code_win(win) then
        target = win
        break
      end
    end
  end
  if target then
    vim.cmd("stopinsert")
    vim.api.nvim_set_current_win(target)
  end
end

return {
  "alex35mil/pi.nvim",
  lazy = false,
  config = function()
    local pi = require("pi")
    local lindverne = require("lindverne")
    pi.setup(vim.tbl_extend("force", lindverne.setup_options(), {
      process = { cmd = cmd },
      -- Lindverne's model scope (settings.json enabledModels), for cycling.
      -- Use the gateway ids (family/model, as in ~/.pi/agent/model-list.json):
      -- pi.nvim matches on the model id alone, and a bare "claude-opus-5-5"
      -- picks Pi's built-in `anthropic` provider, which bypasses OmniRoute and
      -- fails with 401 "invalid x-api-key".
      models = {
        { match = "claude/claude-fable-5-2", exact = true },
        { match = "claude/claude-opus-5-5", exact = true },
        { match = "claude/claude-sonnet-5-5", exact = true },
        { match = "codex/gpt-6.1-sol", exact = true },
        { match = "codex/gpt-6-luna", exact = true },
      },
      -- The title lists the scroll keys: the key log showed <M-u>/<M-d>,
      -- <M-r> and <M-g> never pressed and <M-k> held in runs up to 43.
      panels = { history = { title = "Lindverne  ⌥K/J ⌥U/D ⌥R reply ⌥G end · ⌘J/K from code" } },
      statusline = {
        layout = {
          left = { "queue", "  ", "context", "  ", "attention" },
          right = { controls_with_keys, "   ", "model", "   ", "thinking" },
        },
      },
    }))
    lindverne.install()
    guard_quiz_renderer()
    chat_keymaps(pi)

    local map = vim.keymap.set
    vim.api.nvim_create_autocmd("WinLeave", {
      group = vim.api.nvim_create_augroup("lindverne-code-win", { clear = true }),
      callback = function()
        local win = vim.api.nvim_get_current_win()
        if is_code_win(win) then
          vim.t.lindverne_code_win = win
        end
      end,
    })
    map({ "n", "i", "v" }, "<D-l>", function() chat_code_toggle(pi) end, { desc = "Lindverne: chat ↔ code" })
    -- Scroll the chat without leaving code: the key log showed <M-j>/<M-k>
    -- (mini.move in code) held right after an unbound ⌘J. pi.nvim scrolls
    -- the history window itself (nvim_win_call), so this works from anywhere.
    map({ "n", "i", "v" }, "<D-j>", function() pi.scroll_chat_history("down", 6) end, { desc = "Lindverne: scroll chat down" })
    map({ "n", "i", "v" }, "<D-k>", function() pi.scroll_chat_history("up", 6) end, { desc = "Lindverne: scroll chat up" })
    map({ "n", "v" }, "<leader>ll", "<Cmd>Pi layout=side<CR>", { desc = "Lindverne: open / hide chat" })
    map({ "n", "v" }, "<leader>lF", "<Cmd>Pi layout=float<CR>", { desc = "Lindverne: chat in a float" })
    map({ "n", "v" }, "<leader>lc", "<Cmd>PiContinue<CR>", { desc = "Lindverne: continue last session" })
    map({ "n", "v" }, "<leader>lr", "<Cmd>PiResume<CR>", { desc = "Lindverne: resume a session" })
    map({ "n", "v" }, "<leader>lm", "<Cmd>PiSendMention<CR>", { desc = "Lindverne: mention file / selection" })
    map({ "n", "v" }, "<leader>la", "<Cmd>PiAttention<CR>", { desc = "Lindverne: open pending dialog" })
    map("n", "<leader>lx", "<Cmd>PiStop<CR>", { desc = "Lindverne: stop for this tab" })
    map("n", "<leader>lt", function() require("lindverne.tree").open() end, { desc = "Lindverne: session tree" })
    map("n", "<leader>lu", function() require("lindverne.tree").undo() end, { desc = "Lindverne: undo last message" })
    map("n", "<leader>lA", function() require("lindverne.advisor").menu() end, { desc = "Lindverne: advisor settings" })
  end,
}
