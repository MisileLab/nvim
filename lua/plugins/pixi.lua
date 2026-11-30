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

---@type table<integer, true> ty clients already being replaced
local replacing = {}

-- Starts a new ty for old's root and moves old's buffers to it before
-- stopping old (see the header for why the order matters). The new client's
-- before_init picks the env again.
---@param old vim.lsp.Client
local function respawn_ty(old)
  if replacing[old.id] or not old.root_dir then
    return
  end
  replacing[old.id] = true
  local bufs = vim.tbl_keys(old.attached_buffers)
  local cfg = vim.lsp.config.ty
  cfg.root_dir = old.root_dir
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
    -- Neovim 0.12 keeps a stopped client's pull diagnostics (namespace
    -- "nvim.lsp.ty.<id>.<identifier>"), so stale errors would stay on screen.
    local prefix = "nvim.lsp.ty." .. old.id
    for ns, meta in pairs(vim.diagnostic.get_namespaces()) do
      if meta.name == prefix or vim.startswith(meta.name, prefix .. ".") then
        vim.diagnostic.reset(ns)
      end
    end
  else
    replacing[old.id] = nil
  end
end

-- :terminal, dap and neotest read Neovim's own environment, so entering a
-- Python buffer in a pixi workspace also points CONDA_PREFIX and PATH at its
-- env. ty normally got the same env through settings and is left alone. If ty
-- started before the env existed (file opened before `pixi install`), it runs
-- without one, so it is restarted here once the env shows up.
local active_bin
local function apply_env(bufnr)
  local root = vim.fs.root(bufnr, { "pixi.toml", "pixi.lock" })
  if not root or picked[root] then
    return -- no pixi workspace, or venv-selector owns the env after a pick
  end
  local prefix = env_for(root)
  if not prefix then
    return
  end
  for _, c in ipairs(vim.lsp.get_clients({ bufnr = bufnr, name = "ty" })) do
    if c.root_dir == root and vim.tbl_get(c.settings, "ty", "configuration", "environment", "python") ~= prefix then
      respawn_ty(c)
    end
  end
  if vim.env.CONDA_PREFIX == prefix then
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

-- FocusGained covers running `pixi install` in another terminal and coming back.
vim.api.nvim_create_autocmd({ "FileType", "BufEnter", "FocusGained" }, {
  group = vim.api.nvim_create_augroup("PixiEnv", { clear = true }),
  callback = function(args)
    local buf = args.event == "FocusGained" and vim.api.nvim_get_current_buf() or args.buf
    if vim.bo[buf].filetype == "python" and vim.bo[buf].buftype == "" then
      apply_env(buf)
    end
  end,
})

vim.lsp.config("ty", {
  root_markers = { "pixi.toml", "ty.toml", "pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", ".git" },
  settings = { ty = {} },
  before_init = function(_, config)
    local prefix = config.root_dir and env_for(config.root_dir)
    -- Mutate in place: the client's settings table is this same table.
    if prefix then
      local ty = config.settings.ty
      ty.configuration = vim.tbl_deep_extend("force", ty.configuration or {}, {
        environment = { python = prefix },
      })
    elseif next(config.settings.ty) == nil then
      -- An empty Lua table goes out as JSON [], which ty rejects
      -- ("expected struct ClientOptions"); send {} instead.
      config.settings.ty = vim.empty_dict()
    end
  end,
})

---@param venv_python string|nil  nil means deactivate
---@param bufnr integer|nil
local function restart_ty(venv_python, _, bufnr)
  bufnr = (bufnr and bufnr ~= 0) and bufnr or vim.api.nvim_get_current_buf()
  for _, old in ipairs(vim.lsp.get_clients({ bufnr = bufnr, name = "ty" })) do
    if old.root_dir then
      picked[old.root_dir] = venv_python and vim.fn.fnamemodify(venv_python, ":h:h") or nil
      respawn_ty(old)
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
