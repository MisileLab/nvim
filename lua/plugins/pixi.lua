-- Pixi environments for Python.
--
-- ty gets its environment per workspace when it starts: a root with
-- pixi.toml uses .pixi/envs/default, set through ty's environment.python
-- setting. Nothing global changes, so two pixi workspaces each get their own
-- env, and opening a file never restarts a server.
--
-- <leader>v (venv-selector) picks another env for the current workspace.
-- That needs a ty restart. venv-selector's own restart stops the old client
-- before starting the new one, and an edit typed in that gap permanently
-- disconnects the buffer from LSP change tracking (Neovim 0.12 drops its
-- on_lines callback when no client is attached, but keeps the buffer marked
-- as attached). So the hook below starts the new client first and stops the
-- old one after.

---@type table<string, string> workspace root -> python env prefix picked with <leader>v
local picked = {}

---@param root string
---@return string|nil
local function env_for(root)
  if picked[root] then
    return picked[root]
  end
  local prefix = root .. "/.pixi/envs/default"
  if vim.fn.executable(prefix .. "/bin/python") == 1 then
    return prefix
  end
end

-- :terminal, dap and neotest read Neovim's own environment, so entering a
-- Python buffer in a pixi workspace also points CONDA_PREFIX and PATH at its
-- env. This restarts nothing; ty already got the same env through settings.
local active_bin
local function apply_env(bufnr)
  local root = vim.fs.root(bufnr, { "pixi.toml", "pixi.lock" })
  if not root or picked[root] then
    return -- no pixi workspace, or venv-selector owns the env after a pick
  end
  local prefix = env_for(root)
  if not prefix or vim.env.CONDA_PREFIX == prefix then
    return
  end
  local path = vim.env.PATH or ""
  if active_bin then
    path = path:gsub(vim.pesc(active_bin .. ":"), "", 1)
  end
  active_bin = prefix .. "/bin"
  vim.env.PATH = active_bin .. ":" .. path
  vim.env.CONDA_PREFIX = prefix
end

vim.api.nvim_create_autocmd({ "FileType", "BufEnter" }, {
  group = vim.api.nvim_create_augroup("PixiEnv", { clear = true }),
  callback = function(args)
    if vim.bo[args.buf].filetype == "python" and vim.bo[args.buf].buftype == "" then
      apply_env(args.buf)
    end
  end,
})

vim.lsp.config("ty", {
  root_markers = { "pixi.toml", "ty.toml", "pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", ".git" },
  settings = { ty = {} },
  before_init = function(_, config)
    local prefix = config.root_dir and env_for(config.root_dir)
    if prefix then
      -- Mutate in place: the client's settings table is this same table.
      local ty = config.settings.ty
      ty.configuration = vim.tbl_deep_extend("force", ty.configuration or {}, {
        environment = { python = prefix },
      })
    end
  end,
})

---@param venv_python string|nil  nil means deactivate
---@param bufnr integer|nil
local function restart_ty(venv_python, _, bufnr)
  bufnr = (bufnr and bufnr ~= 0) and bufnr or vim.api.nvim_get_current_buf()
  for _, old in ipairs(vim.lsp.get_clients({ bufnr = bufnr, name = "ty" })) do
    local root = old.root_dir
    if root then
      picked[root] = venv_python and vim.fn.fnamemodify(venv_python, ":h:h") or nil
      local bufs = vim.tbl_keys(old.attached_buffers)
      local cfg = vim.lsp.config.ty
      cfg.root_dir = root
      cfg.settings = { ty = {} }
      local new_id = vim.lsp.start(cfg, {
        bufnr = bufs[1],
        reuse_client = function()
          return false
        end,
      })
      if new_id then
        for i = 2, #bufs do
          vim.lsp.buf_attach_client(bufs[i], new_id)
        end
        old:stop()
      end
    end
  end
  return 1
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
    -- Replaces venv-selector's default stop-then-start LSP restart.
    hooks = { restart_ty },
  },
}
