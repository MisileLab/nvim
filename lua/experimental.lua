-- Neovim 0.12 features that are new, experimental, or not on by default.
-- Everything here is guarded: these are the parts of core most likely to move
-- under you, and none of them should be able to break startup.

-- ui2: experimental redesign of the messages and cmdline UI. The closest thing
-- core has to noice.nvim. Delete this block if it misbehaves.
local ok, ui2 = pcall(require, "vim._core.ui2")
if ok and pcall(ui2.enable) then
  vim.o.cmdheight = 0

  -- A normal-mode mapping that runs through ":" (matchit's % g% ]% [%, the
  -- Python ftplugin's ]] ]m ]M, markdown's ]]) ends with ui2 redrawing the
  -- cursor into its cmdline window, so Neovide animated the cursor to the
  -- bottom and back on every jump. Re-map ":call ...<CR>" as "<Cmd>call
  -- ...<CR>", which never enters the cmdline. Normal mode only: the x/o ones
  -- rely on ":" leaving Visual mode. Count still works (v:count1 is set).
  local function cmdify(buf)
    local maps = buf and vim.api.nvim_buf_get_keymap(buf, "n") or vim.api.nvim_get_keymap("n")
    for _, m in ipairs(maps) do
      local ex = m.rhs and m.expr == 0 and m.rhs:match("^:<[Cc]%-[Uu]>(call .*)<[Cc][Rr]>$")
        or m.rhs and m.expr == 0 and m.rhs:match("^:(call .*)<[Cc][Rr]>$")
      if ex and not ex:find("<[Cc][Rr]>") then
        vim.keymap.set("n", m.lhs, "<Cmd>" .. ex .. "<CR>", {
          buffer = buf,
          remap = m.noremap == 0,
          silent = m.silent == 1,
          nowait = m.nowait == 1,
          desc = m.desc,
        })
      end
    end
  end
  local g = vim.api.nvim_create_augroup("ui2_cmd_maps", { clear = true })
  vim.api.nvim_create_autocmd("VimEnter", { group = g, once = true, callback = function() cmdify() end })
  -- Scheduled: ftplugins set their maps in a FileType handler that runs after this one.
  vim.api.nvim_create_autocmd("FileType", {
    group = g,
    callback = function(ev)
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(ev.buf) then cmdify(ev.buf) end
      end)
    end,
  })
end

-- Built-in plugins shipped with 0.12. Guarded on the command existing.
local function if_command(name, fn)
  vim.api.nvim_create_autocmd("VimEnter", {
    once = true,
    callback = function()
      if vim.fn.exists(":" .. name) == 2 then
        fn()
      end
    end,
  })
end

if_command("Undotree", function()
  vim.keymap.set("n", "<leader>u", "<cmd>Undotree<CR>", { desc = "Undo tree" })
end)

if_command("Diff", function()
  vim.keymap.set("n", "<leader>gd", "<cmd>Diff<CR>", { desc = "Diff" })
end)

vim.keymap.set("n", "<leader>R", "<cmd>restart<CR>", { desc = "Restart Neovim" })
