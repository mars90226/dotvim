vim.opt.runtimepath:prepend(vim.fn.getcwd())

package.loaded["blink.cmp"] = {
  get_lsp_capabilities = function()
    return {}
  end,
}
local on_attach = require("vimrc.lsp").servers["*"].on_attach
local client = { server_capabilities = {} }

local source_buf = vim.api.nvim_get_current_buf()
vim.cmd.vsplit()
vim.cmd.tabnew()
vim.bo.buftype = "nofile"
vim.bo.filetype = "floggraph"
vim.wo.signcolumn = "no"

local source_wins = vim.fn.win_findbuf(source_buf)
assert(#source_wins == 2, "Expected two windows for the LSP buffer in the other tab")
for _, winid in ipairs(source_wins) do
  vim.wo[winid][0].signcolumn = "auto"
end

on_attach(client, source_buf)
assert(vim.wo.signcolumn == "no", "LSP attach changed the active Flog window")
for _, winid in ipairs(source_wins) do
  assert(vim.wo[winid].signcolumn == "yes", "LSP attach missed a window showing its buffer")
end
print("LSP signcolumn window scope check passed")
