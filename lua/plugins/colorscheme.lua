return {
  "catppuccin/nvim",
  name = "catppuccin",
  priority = 1000, -- before anything that reads highlight groups
  opts = {
    flavour = "mocha",
    integrations = {
      blink_cmp = true,
      mini = { enabled = true },
      native_lsp = { enabled = true, underlines = { errors = { "undercurl" } } },
      treesitter = true,
      rainbow_delimiters = true,
      colorful_winsep = { enabled = true, color = "mauve" },
      flash = true,
      grug_far = true,
      neogit = true,
      octo = true,
      dap = true,
      dap_ui = true,
      neotest = true,
    },
    -- More color than stock mocha. Two layers:
    --   code:   LSP semantic tokens that catppuccin leaves blank (ty sends
    --           self/cls, builtin constants, decorators, readonly), so they
    --           stop rendering as plain text
    --   chrome: separators, line numbers, indent scope and the cursor line
    --           number get palette colors instead of near-invisible grays
    -- Check any spot with :Inspect.
    custom_highlights = function(C)
      return {
        -- code
        ["@lsp.type.selfParameter"] = { link = "@variable.builtin" },
        ["@lsp.type.clsParameter"] = { link = "@variable.builtin" },
        ["@lsp.type.builtinConstant"] = { link = "@constant.builtin" },
        ["@lsp.type.decorator"] = { fg = C.pink },
        ["@lsp.type.typeParameter"] = { fg = C.yellow, italic = true },
        ["@lsp.typemod.variable.readonly"] = { fg = C.peach },
        ["@lsp.typemod.property.readonly"] = { fg = C.peach },
        ["@lsp.mod.async"] = { italic = true },
        ["@variable.member"] = { fg = C.teal },
        ["@property"] = { fg = C.teal },
        ["@lsp.type.property"] = { fg = C.teal },
        ["@punctuation.bracket"] = { fg = C.overlay2 },

        -- chrome
        WinSeparator = { fg = C.surface2 },
        LineNr = { fg = C.overlay0 },
        CursorLineNr = { fg = C.peach, bold = true },
        MiniIndentscopeSymbol = { fg = C.mauve },
        FloatBorder = { fg = C.lavender, bg = C.mantle },
        FloatTitle = { fg = C.mauve, bg = C.mantle, bold = true },

        -- moody.nvim reads each mode's color from these foregrounds.
        -- No red here: red means "a macro is recording" (lua/recording.lua).
        NormalMoody = { fg = C.blue },
        InsertMoody = { fg = C.green },
        VisualMoody = { fg = C.mauve },
        CommandMoody = { fg = C.peach },
        OperatorMoody = { fg = C.yellow },
        ReplaceMoody = { fg = C.maroon },
        SelectMoody = { fg = C.pink },
        TerminalMoody = { fg = C.teal },
        TerminalNormalMoody = { fg = C.sky },
      }
    end,
  },
  config = function(_, opts)
    require("catppuccin").setup(opts)
    vim.cmd.colorscheme("catppuccin")
  end,
}
