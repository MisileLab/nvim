-- Blocks repeated hjkl and other lazy motions so you reach for counts, words,
-- and flash instead. Nags by design -- :Hardtime toggle when you're fighting
-- it rather than learning from it.
--
-- Extra hints for moves the key log (2026-12-06 distillation) showed done the
-- long way. hardtime's hint log shows hints alone change habits slowly (its
-- ved -> de hint fired 133 times in a year), so keep these few and specific.
--   4j/4k in bursts (630x) to reach a line on screen: flash's s
--     (lua/plugins/editing.lua, used 8 times).
--   e/E held in runs of 8-20, mostly to reach the end of a function or a list
--     (user): matchit's ]% (closing bracket you're inside, any kind) and the
--     Python ftplugin's ]M (end of function).
--   insert, <Esc>, la (231x): stepping past a closer mini.pairs typed; typing
--     the closer steps over it. hardtime skips Insert keys and the <Esc> that
--     ends Insert, so this shows up as "ala"/"ila".
--   v + word motions + d/c/y (111x: vbd, vBd, vbbbd, veeeehhd): operator +
--     motion or textobject. hardtime's own hints cover only single ve/vE/vf.
-- Fixed-length patterns and the leading [^...] fire once per run; the
-- variable-length ones end in $ so they don't fire again on later keys.
local flash_hint = function() return "s + 2 letters (flash) jumps straight there" end
local end_hint = function() return "end of list ]% · end of function ]M · anywhere s+2" end
local closer_hint = function() return "type the closing ) ] \" to step over it, no <Esc> la" end
local visual_hint = function(keys)
  return "skip v: d/c/y + motion or textobject (db, d3b, diw, dt<char>) instead of " .. keys
end

return {
  "m4xshen/hardtime.nvim",
  dependencies = { "MunifTanjim/nui.nvim" },
  event = "BufReadPost",
  opts = {
    disabled_filetypes = {
      "qf", "netrw", "help", "checkhealth", "grug-far",
      "dapui_scopes", "dapui_breakpoints", "dapui_stacks", "dapui_watches",
      "dap-repl", "neotest-summary", "neotest-output-panel",
      "minifiles", "ministarter",
    },
    hints = {
      ["[^eE][eE][eE][eE][eE]"] = { message = end_hint, length = 5 },
      ["[^%djk]4[jk]4[jk]4[jk]"] = { message = flash_hint, length = 7 },
      ["[^dcyvg][ai]la"] = { message = closer_hint, length = 4 },
      ["v[bBwW][bBwWeEhl]*[dcy]$"] = { message = visual_hint, length = 12 },
      ["v[eE][bBwWeEhl]+[dcy]$"] = { message = visual_hint, length = 12 },
    },
  },
}
