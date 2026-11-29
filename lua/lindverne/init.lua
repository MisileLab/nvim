-- Lindverne (Pi via pi.nvim) beyond what pi.nvim does on its own:
--   tree.lua     session tree (/tree, /fork, /undo; <leader>lt, <leader>lu)
--   dialogs.lua  native select / input / editor for extension prompts
--   advisor.lua  advisor status, findings and settings menu (/advisor)
--   bridge.lua   the pi.nvim internals all of the above rely on
--
-- Pi side: ~/.pi/agent/extensions/nvim-tree.ts (tree moves and labels).

local M = {}

--- Options to merge into require("pi").setup().
function M.setup_options()
  local Bridge = require("lindverne.bridge")
  return {
    rpc = { map_event = Bridge.map_event },
    entry_renderers = require("lindverne.advisor").renderers,
  }
end

--- Install the hooks; call after require("pi").setup().
function M.install()
  local Bridge = require("lindverne.bridge")
  local Tree = require("lindverne.tree")
  Bridge.install()
  require("lindverne.dialogs").install(Bridge)
  require("lindverne.advisor").install()
  require("lindverne.presence").install(Bridge)

  Bridge.slash("tree", "Browse the session tree and go back to any point", function()
    Tree.open()
  end)
  Bridge.slash("fork", "Start a new session from one of your earlier messages", function()
    Tree.open({ mode = "fork" })
  end)
  Bridge.slash("undo", "Take back your last message (its text returns to the prompt)", function()
    Tree.undo()
  end)
end

return M
