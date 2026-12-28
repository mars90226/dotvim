local utils = require("vimrc.utils")

local obsidian = {}

local function get_workspaces()
  local workspaces = { { name = "notes", path = "~/notes" } }
  local ok, secret_obsidian = pcall(require, "secret.obsidian")
  if ok then
    utils.table_concat(workspaces, secret_obsidian.workspaces)
  end
  return workspaces
end

-- Mirror Obsidian's Workspace.new without loading the plugin for unrelated Markdown.
local function get_workspace_root(workspace)
  local path = workspace.path
  if type(path) == "function" then
    path = path()
  end
  if not path then
    return
  end

  local root = vim.uv.fs_realpath(vim.fs.normalize(tostring(path)))
  if root and not workspace.strict then
    local marker = vim.fs.find(".obsidian", { path = root, upward = true, type = "directory", follow = true })[1]
    if marker then
      return vim.fs.dirname(marker)
    end
  end
  return root
end

local function load_note(ev)
  if require("vimrc.plugins.lazy").is_loaded("obsidian.nvim") then
    return true
  end

  -- resolve() also follows symlinked parents of notes that have not been saved yet.
  local file = vim.fn.resolve(vim.api.nvim_buf_get_name(ev.buf))
  for _, workspace in ipairs(get_workspaces()) do
    local root = get_workspace_root(workspace)
    if root and vim.fs.relpath(root, file) then
      require("lazy").load({ plugins = { "obsidian.nvim" } })
      -- Obsidian registers its buffer handlers during FileType, which is already in progress.
      vim.api.nvim_exec_autocmds("FileType", { group = "obsidian_setup", buffer = ev.buf })
      return true
    end
  end
end

obsidian.pre_setup = function()
  vim.api.nvim_create_autocmd("FileType", { pattern = "markdown", callback = load_note })
end

obsidian.setup = function()
  vim.opt.conceallevel = 2
  require("obsidian").setup({
    workspaces = get_workspaces(),
    notes_subdir = "pages",
    daily_notes = {
      folder = "journals",
      template = "pages/templates/daily.md",
    },
    legacy_commands = false,
  })
end

return obsidian
