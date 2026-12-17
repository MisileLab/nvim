return {
  {
    -- Cursor line and its number colored by mode (normal blue, insert green,
    -- visual mauve, ...). Colors come from the *Moody groups in
    -- lua/plugins/colorscheme.lua. Red is kept free for macro recording:
    -- lua/recording.lua paints moody's per-mode namespaces red while a
    -- macro records, and moody adds its own "@a" mark at the end of the line.
    "svampkorg/moody.nvim",
    config = function()
      local function setup()
        require("moody").setup({
          extend = { line_number = true },
          recording = { enabled = true, prefix = "REC @", suffix = "" },
        })
      end
      -- moody's plugin/moody.vim calls setup() with defaults, and plugin/
      -- files are sourced after init.lua, so it would undo these options.
      -- VimEnter comes after that.
      if vim.v.vim_did_enter == 1 then
        setup()
      else
        vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = setup })
      end
    end,
  },

  {
    -- The border of the window you are in gets a color (ColorfulWinSep,
    -- set by catppuccin's colorful_winsep integration).
    "nvim-zh/colorful-winsep.nvim",
    config = function()
      require("colorful-winsep").setup({
        border = "rounded",
        excluded_ft = { "TelescopePrompt", "minifiles", "pi-chat-prompt" },
      })
    end,
  },
}
