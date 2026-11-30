-- Leaving Insert mode switches macOS to ABC; entering it restores the input
-- source used last (한글 included), via im-select.nvim and `macism`
-- (brew tap laishulu/homebrew && brew install macism).
--
-- Why: with 한글 on, Normal mode got jamo instead of commands (<Space>ㅈㅈ
-- for <Space>ww, ㅏ/ㅓ for k/j), also after the neovide_input_ime guard in
-- lua/neovide.lua: that stops composition, not the Korean layout's keys.
-- langmap can't help either, since it doesn't apply inside mappings.
local macism = vim.fn.exepath("macism")

return {
  "keaising/im-select.nvim",
  cond = vim.fn.has("mac") == 1,
  opts = {
    default_im_select = "com.apple.keylayout.ABC",
    -- Absolute path: Neovide started from the Dock may not have Homebrew on PATH.
    default_command = macism ~= "" and macism or "/opt/homebrew/bin/macism",
  },
  config = function(_, opts)
    require("im_select").setup(opts) -- module name differs from the repo's
  end,
}
