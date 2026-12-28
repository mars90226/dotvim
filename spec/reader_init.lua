-- Configure lazy before the checkout's init.lua can install or build shared plugins.
local data = vim.fn.stdpath("data")
vim.opt.rtp:prepend(data .. "/lazy/lazy.nvim")
local defaults = require("lazy.core.config").defaults
defaults.install.missing = false
defaults.lockfile = vim.env.HOME .. "/lazy-lock.json"

-- Blink manages its own binaries. Select the offline matcher before any plugin can trigger setup.
local blink = data .. "/lazy/blink.cmp"
vim.opt.rtp:prepend(blink)
require("blink.cmp.config.fuzzy").default.implementation = "lua"
vim.opt.rtp:remove(blink)

if vim.startswith(vim.env.READER_CASE, "limited-") then
  require("vimrc.check").has_linux_build_env = function()
    return false
  end
end

dofile(vim.fn.stdpath("config") .. "/init.lua")
