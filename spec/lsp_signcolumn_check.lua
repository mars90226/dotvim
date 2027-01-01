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

-- Buffer handles need not start at 1 or be contiguous.
local stopped = {}
local function server(name, buffers)
  return {
    attached_buffers = buffers,
    stop = function()
      table.insert(stopped, name)
    end,
  }
end
local get_clients = vim.lsp.get_clients
vim.lsp.get_clients = function()
  return { server("idle", {}), server("first", { [1] = "lua" }), server("sparse", { [42] = "lua" }) }
end
require("vimrc.lsp").setup_commands()
vim.cmd.LspStopIdleServers()
vim.lsp.get_clients = get_clients
assert(vim.deep_equal(stopped, { "idle" }), vim.inspect(stopped))
print("LSP idle server check passed")
