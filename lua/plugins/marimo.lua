-- marimo notebooks (.py files with @app.cell) shown as `# +` cells, like a
-- jupytext/ipynb view. The real buffer holds the projected text, so ty and
-- ruff analyse cells at module scope: cross-cell names keep their types, and
-- marimo's `def _(x): ... return (x,)` wrappers stop causing false lints.
-- :w converts back to marimo format through marimo's own serializer.
--
-- Chosen over nkugler2/neo-marimo, whose notebook view shows no diagnostics
-- at all (LSP runs on a hidden shadow buffer for hover/goto only).
--
-- Must load before the first *.py buffer is read: it projects notebooks from
-- a BufReadPost autocmd.
return {
  "hermabr/marimo.nvim",
  event = { "BufReadPre *.py", "BufNewFile *.py" },
  opts = {
    -- Eager mode runs cells as you edit. Lazy only runs on :MarimoRunCell /
    -- :MarimoRunAll (<leader>mr / <leader>mR).
    execution = { mode = "lazy" },
  },
  config = function(_, opts)
    require("marimo").setup(opts)
  end,
}
