-- Pixi environments for Python. No dedicated pixi plugin exists, but
-- venv-selector's built-in "pixi" search already finds .pixi/envs/*, and
-- activating one points ty/ruff, :terminal, dap and neotest at its python.
--
-- On top of the picker: opening a Python file inside a pixi workspace
-- activates .pixi/envs/default automatically, unless something (a cached
-- pick, uv) already activated an env for it.
local function auto_activate(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= "" then
    return
  end
  local root = vim.fs.root(bufnr, { "pixi.toml", "pixi.lock" })
  if not root then
    return
  end
  local python = root .. "/.pixi/envs/default/bin/python"
  if vim.fn.executable(python) == 0 then
    return
  end
  -- Let venv-selector finish its own startup restore first.
  vim.defer_fn(function()
    if not vim.api.nvim_buf_is_valid(bufnr) or bufnr ~= vim.api.nvim_get_current_buf() then
      return
    end
    if vim.b[bufnr].venv_selector_disabled or require("venv-selector.uv2").is_uv_buffer(bufnr) then
      return
    end
    local vs = require("venv-selector")
    local active = vs.venv()
    if active and vim.startswith(active, root .. "/") then
      return -- already on one of this workspace's envs
    end
    -- A cached pick for this project wins; otherwise use the default env.
    -- venv() is global, so a leftover env from another workspace doesn't count.
    require("venv-selector.cached_venv").retrieve(bufnr, function(restored)
      if not restored then
        vs.activate_from_path(python, "anaconda")
      end
    end)
  end, 1500)
end

return {
  "linux-cultist/venv-selector.nvim",
  ft = "python",
  keys = { { "<leader>v", "<cmd>VenvSelect<cr>", desc = "Select Python env (pixi/venv)" } },
  opts = {
    options = {
      picker = "mini-pick",
      notify_user_on_venv_activation = true,
    },
  },
  config = function(_, opts)
    require("venv-selector").setup(opts)

    vim.api.nvim_create_autocmd("FileType", {
      group = vim.api.nvim_create_augroup("PixiAutoActivate", { clear = true }),
      pattern = "python",
      callback = function(args)
        auto_activate(args.buf)
      end,
    })
    -- The plugin loads on the first python FileType, after that event fired.
    if vim.bo.filetype == "python" then
      auto_activate(vim.api.nvim_get_current_buf())
    end
  end,
}
