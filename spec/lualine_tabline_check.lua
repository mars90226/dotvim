vim.opt.rtp:prepend(vim.fn.getcwd())
vim.o.columns = 80
local lualine = require("vimrc.plugins.lualine")
local tabline = lualine.default_option.tabline

for _, columns in ipairs({ 80, 240, 61, 240 }) do
  vim.o.columns = columns
  assert(tabline.lualine_a[1].max_length() == math.floor(columns * 2 / 3))
  assert(tabline.lualine_z[1].max_length() == math.floor(columns / 3))
end

local refresh
package.loaded.lualine = {
  setup = function(config)
    assert(config.tabline.lualine_a[1].tabs_color.active == "lualine_a_normal")
    assert(config.tabline.lualine_z[1].windows_color.active == "lualine_a_normal")
    refresh = config.options.refresh
  end,
}
lualine.setup()
assert(refresh.refresh_time == 16)
for _, events in ipairs({ { "FocusLost", "FocusGained" }, { "VimSuspend", "VimResume" } }) do
  vim.api.nvim_exec_autocmds(events[1], { group = "lualine_settings" })
  assert(refresh.refresh_time == 1000 and refresh.statusline == 60000)
  vim.api.nvim_exec_autocmds(events[2], { group = "lualine_settings" })
  assert(refresh.refresh_time == 16 and refresh.statusline == lualine.default_refresh_interval)
end
