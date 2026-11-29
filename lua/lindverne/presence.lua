-- Lindverne in Discord Rich Presence (cord.nvim, lua/plugins/discord.lua).
--
-- Shows that you are talking to Lindverne and whether a run is going, never
-- what is said: no prompt text, replies or session names leave Neovim.
--
--   chat focused     "Chatting with Lindverne"  /  "Lindverne is working"
--   idle             "Waiting on Lindverne" instead of "Idling" during a run
--
-- Runs are counted from pi's agent_start / agent_end events, seen through the
-- bridge's rpc.map_event hook. map_event can run outside the main loop, so
-- Cord is poked through vim.schedule.

local M = {}

-- pi.nvim's chat and dialog buffers (pi.filetypes).
M.filetypes = { "pi-chat-history", "pi-chat-prompt", "pi-chat-attachments", "pi-dialog" }

local running = 0

local function refresh()
  vim.schedule(function()
    local ok, server = pcall(require, "cord.server")
    if ok and server.manager then
      -- Forced: Cord skips updates when its own options are unchanged.
      server.manager:queue_update(true)
    end
  end)
end

local function any_connection()
  local ok, pi = pcall(require, "pi")
  if not ok then
    return false
  end
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    if pi.connection(tab) then
      return true
    end
  end
  return false
end

--- Whether Lindverne is working in any tab.
function M.working()
  -- :PiStop mid-run sends no agent_end; drop the count once nothing runs.
  if running > 0 and not any_connection() then
    running = 0
  end
  return running > 0
end

-- Pi's logo (pi.dev/logo-auto.svg, MIT) redrawn in Catppuccin Mocha (maroon,
-- sapphire, yellow) on the tile of Cord's catppuccin/accent icons. Discord
-- fetches icons by URL, so this is the copy pushed to GitHub; the file is
-- assets/discord/pi.png in this config.
M.icon = "https://raw.githubusercontent.com/MisileLab/nvim/master/assets/discord/pi.png"

--- Cord asset for the chat buffers: replaces the "Editing prompt" line.
function M.asset()
  return {
    name = "Lindverne",
    icon = M.icon,
    tooltip = "Lindverne",
    text = function()
      return M.working() and "Lindverne is working" or "Chatting with Lindverne"
    end,
  }
end

local installed = false

---@param Bridge table lua/lindverne/bridge.lua
function M.install(Bridge)
  if installed then
    return
  end
  installed = true
  Bridge.on_event(function(msg)
    if msg.type == "agent_start" then
      running = running + 1
      refresh()
    elseif msg.type == "agent_end" then
      running = math.max(running - 1, 0)
      refresh()
    end
  end)
end

return M
