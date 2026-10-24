-- OpenCode integration: sends editor context to the opencode TUI. Needs the
-- `opencode` CLI (v2, matching the plugin's main branch) on PATH. It finds a
-- running opencode, or opens one in a vsplit terminal. Global keys live under
-- <leader>o; <C-a>/<C-x> from the README stay with dial.nvim.

---@type opencode.Opts
vim.g.opencode_opts = {}

vim.keymap.set({ 'n', 'x' }, '<leader>oi', function() require('opencode').ask('@this: ') end, {
  desc = 'Ask OpenCode',
})
vim.keymap.set({ 'n', 'x' }, '<leader>os', function() require('opencode').select() end, {
  desc = 'Select OpenCode action',
})
vim.keymap.set({ 'n', 'x' }, 'go', function() return require('opencode').operator('@this') end, {
  desc = 'Send range to OpenCode', expr = true,
})
vim.keymap.set('n', 'goo', function() return require('opencode').operator('@this') .. '_' end, {
  desc = 'Send line to OpenCode', expr = true,
})

-- The plugin has no focus command; jump to the opencode terminal in this tab
-- and back.
vim.keymap.set('n', '<leader>of', function()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))
    if name:match('^term://') and name:match(':opencode') then
      if win == vim.api.nvim_get_current_win() then
        vim.cmd('wincmd p')
      else
        vim.api.nvim_set_current_win(win)
      end
      return
    end
  end
  vim.notify('No OpenCode terminal in this tab', vim.log.levels.INFO)
end, {
  desc = 'Toggle focus between code and OpenCode',
})

return {
  "nickjvandyke/opencode.nvim",
}
