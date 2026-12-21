vim.opt.rtp:prepend(vim.fn.getcwd())
vim.o.columns = 80
local tabline = require("vimrc.plugins.lualine").default_option.tabline

for _, columns in ipairs({ 80, 240, 61, 240 }) do
  vim.o.columns = columns
  assert(tabline.lualine_a[1].max_length() == math.floor(columns * 2 / 3))
  assert(tabline.lualine_z[1].max_length() == math.floor(columns / 3))
end
