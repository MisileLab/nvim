return {
  "stevearc/conform.nvim",
  event = "BufWritePre",
  cmd = "ConformInfo",
  keys = {
    {
      "<leader>cf",
      function() require("conform").format({ async = true, lsp_format = "fallback" }) end,
      mode = { "n", "x" },
      desc = "Format",
    },
  },
  opts = {
    -- Format-on-save stays OFF, matching your old vim.g.autoformat = false.
    -- Explicit <leader>cf instead. Override per project in .nvim.lua.
    -- One exception: python saves run ruff's lint fixes and import sorting
    -- (not ruff_format), which the key log (2026-12-06) showed picked by hand
    -- through gra -> f 22 times. Uses the project's ruff config; note that
    -- ruff's fixes include removing unused imports (F401).
    format_on_save = function(bufnr)
      if vim.bo[bufnr].filetype == "python" then
        return { formatters = { "ruff_fix", "ruff_organize_imports" }, timeout_ms = 1000 }
      end
    end,
    formatters_by_ft = {
      lua = { "stylua" },
      python = { "ruff_format" },
      rust = { "rustfmt" },
      c = { "clang_format" },
      cpp = { "clang_format" },
      go = { "gofmt" },
      zig = { "zigfmt" },
      nix = { "nixfmt" },
      sh = { "shfmt" },
      javascript = { "oxfmt" },
      javascriptreact = { "oxfmt" },
      typescript = { "oxfmt" },
      typescriptreact = { "oxfmt" },
      svelte = { "oxfmt" },
      astro = { "oxfmt" },
      json = { "oxfmt" },
      jsonc = { "oxfmt" },
      yaml = { "oxfmt" },
      markdown = { "oxfmt" },
    },
  },
}
