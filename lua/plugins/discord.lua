-- Discord Rich Presence via cord.nvim. Cord does not need Rust: on first start
-- it fetches a prebuilt server binary for this platform with curl
-- (advanced.server.update = 'fetch'), and that one server holds a single
-- Discord connection for every Neovim instance. Nothing shows while Discord
-- is closed.
--
-- Presence shows the file name and the name of the current directory
-- (getcwd(), so :tcd / :lcd count) instead of Cord's repo-root workspace;
-- in a monorepo subproject that is the subproject. No repository button: it
-- would publish remote URLs of private repos too.
--
-- Lindverne (pi.nvim) shows as "Chatting with Lindverne", plus whether a run
-- is going; see lua/lindverne/presence.lua.
--
--   :Cord toggle              hide / show presence
--   :Cord presence suppress   hide it for this Neovim session only
--   :Cord idle force          go idle now
--   :Cord status              connection status
--   :Cord update              re-fetch the server binary
local lindverne = require("lindverne.presence")

local assets = {}
for _, ft in ipairs(lindverne.filetypes) do
  assets[ft] = lindverne.asset()
end

return {
  "vyfor/cord.nvim",
  config = function(_, opts)
    require("cord").setup(opts)
    -- Cord only re-renders when its own options change, and the repo-root
    -- workspace stays the same across a :cd inside a repo, so force it.
    vim.api.nvim_create_autocmd("DirChanged", {
      group = vim.api.nvim_create_augroup("cord-cwd", { clear = true }),
      callback = function()
        local manager = require("cord.server").manager
        if manager then
          manager:queue_update(true)
        end
      end,
    })
  end,
  opts = {
    editor = { tooltip = "Neovim" },
    -- Matches the catppuccin colorscheme: "accent" draws icons in Catppuccin
    -- pastels on a dark blue tile ("dark" is plain blue on near-black).
    display = { theme = "catppuccin", flavor = "accent" },
    text = {
      workspace = function()
        return "In " .. vim.fn.fnamemodify(vim.fn.getcwd(), ":t")
      end,
    },
    assets = assets,
    idle = {
      details = function()
        return lindverne.working() and "Waiting on Lindverne" or "Idling"
      end,
    },
    advanced = {
      discord = {
        -- Pick Discord up when it starts after Neovim, or after it restarts.
        reconnect = { enabled = true, interval = 5000, initial = true },
      },
    },
  },
}
