local augroup = vim.api.nvim_create_augroup
local autocmd = vim.api.nvim_create_autocmd

local M = {}

local function setup_input_method()
  autocmd({ "InsertEnter", "InsertLeave" }, {
    group = augroup("input_method_settings", {}),
    desc = "Toggle language mappings on InsertEnter and InsertLeave",
    callback = function(ev)
      vim.bo.iminsert = ev.event == "InsertEnter" and 1 or 0
    end,
  })
end

local function setup_cmdline_window()
  autocmd("CmdwinEnter", {
    group = augroup("cmdline_window_settings", {}),
    desc = "Configure command-line window mappings and surrounds",
    callback = function()
      require("vimrc.cmdwin").setup()
    end,
  })
end

local function setup_yank_highlight()
  autocmd("TextYankPost", {
    group = augroup("highlight_yank", {}),
    desc = "Briefly highlight yanked text",
    callback = function()
      vim.highlight.on_yank({ timeout = 200 })
    end,
  })
end

local function setup_project_settings()
  if vim.fn.exists("*VimSecretProjectLocalSettings") ~= 0 then
    vim.fn.VimSecretProjectLocalSettings()
  end

  if vim.fn.exists("*VimLocalProjectLocalSettings") ~= 0 then
    vim.fn.VimLocalProjectLocalSettings()
  end
end

local function setup_diff_cursorline()
  -- Redrawing cursorline on large folds is expensive in diff mode.
  local default_cursorline = vim.opt.cursorline:get()
  autocmd("OptionSet", {
    group = augroup("disable_cursorline_on_diff_augroup_id", {}),
    pattern = "diff",
    desc = "Disable cursorline in diff mode and restore the project default on exit",
    callback = function()
      vim.opt.cursorline = not vim.wo.diff and default_cursorline
    end,
  })
end

M.setup = function()
  setup_input_method()
  setup_cmdline_window()
  setup_yank_highlight()
  setup_project_settings()
  setup_diff_cursorline()
end

return M
