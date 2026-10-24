-- Chat panel for the opencode agent. Needs the `opencode` CLI on PATH with a
-- provider connected; it starts or reuses the local server itself. Global
-- keys live under <leader>o (<leader>oi opens the prompt). Prompt completion
-- comes from the plugin's in-process LSP, which blink's `lsp` source picks up.

vim.keymap.set('n', '<leader>of', '<cmd>Opencode toggle_focus<cr>', {
  desc = 'Toggle focus between code and OpenCode',
})

return {
  "sudo-tee/opencode.nvim",
  dependencies = {
    "nvim-mini/mini.nvim",
    {
      "MeanderingProgrammer/render-markdown.nvim",
      ft = { "markdown", "opencode_output" },
      opts = {
        anti_conceal = { enabled = false },
        file_types = { "markdown", "opencode_output" },
      },
    },
  },
  opts = {
    -- telescope is also installed (octo, platformio) and would win auto-detect
    preferred_picker = "mini.pick",
    -- read-only teaching agent from ~/.config/opencode/opencode.jsonc
    default_mode = "tutor",
  },
}
