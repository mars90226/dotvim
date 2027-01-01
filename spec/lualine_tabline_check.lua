vim.opt.rtp:prepend(vim.fn.getcwd())
vim.o.columns = 80
local check = require("vimrc.check")
check.is_resource_limited = function()
  return false
end
local lualine = require("vimrc.plugins.lualine")
local tabline = lualine.default_option.tabline

for _, columns in ipairs({ 80, 240, 61, 240 }) do
  vim.o.columns = columns
  assert(tabline.lualine_a[1].max_length() == math.floor(columns * 2 / 3))
  assert(tabline.lualine_z[1].max_length() == math.floor(columns / 3))
end

local refresh
local refreshes = {}
package.loaded.lualine = {
  refresh = function(opts)
    table.insert(refreshes, opts)
  end,
  setup = function(config)
    assert(config.tabline.lualine_a[1].tabs_color.active == "lualine_a_normal")
    assert(config.tabline.lualine_z[1].windows_color.active == "lualine_a_normal")
    refresh = config.options.refresh
  end,
}
lualine.setup()
assert(refresh.refresh_time == 16 and refresh.statusline == 100 and refresh.tabline == 100)
for _, events in ipairs({ { "FocusLost", "FocusGained" }, { "VimSuspend", "VimResume" } }) do
  vim.api.nvim_exec_autocmds(events[1], { group = "lualine_settings" })
  assert(refresh.refresh_time == 1000 and refresh.statusline == 60000)
  vim.api.nvim_exec_autocmds(events[2], { group = "lualine_settings" })
  assert(refresh.refresh_time == 16 and refresh.statusline == lualine.default_refresh_interval)
end

vim.go.statusline = "%#lualine_transparent#"
vim.cmd("tabnew")
vim.api.nvim_exec_autocmds("FocusLost", { group = "lualine_settings" })
vim.cmd("vnew")
assert(#refreshes == 2)
for _, opts in ipairs(refreshes) do
  assert(opts.force and opts.scope == "tabpage" and vim.deep_equal(opts.place, { "statusline" }))
end
assert(refresh.refresh_time == 1000 and refresh.statusline == 60000)

vim.wo.statusline = "Already populated"
vim.api.nvim_exec_autocmds("BufWinEnter", { group = "lualine_settings" })
vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, {
  relative = "editor",
  row = 0,
  col = 0,
  width = 10,
  height = 1,
})
vim.wo.statusline = vim.go.statusline
vim.api.nvim_exec_autocmds("BufWinEnter", { group = "lualine_settings" })
assert(#refreshes == 2)

-- Resource-limited hosts use a slower event queue even while focused.
check.is_resource_limited = function()
  return true
end
package.loaded["vimrc.plugins.lualine"] = nil
local limited = require("vimrc.plugins.lualine")
limited.setup()
assert(refresh.refresh_time == 50 and refresh.statusline == 1000 and refresh.tabline == 10000)
vim.api.nvim_exec_autocmds("FocusLost", { group = "lualine_settings" })
assert(refresh.refresh_time == 1000 and refresh.statusline == 60000)
vim.api.nvim_exec_autocmds("FocusGained", { group = "lualine_settings" })
assert(refresh.refresh_time == 50 and refresh.statusline == 1000 and refresh.tabline == 10000)
