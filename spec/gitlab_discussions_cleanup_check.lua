local plugins = vim.env.NVIM_TEST_PLUGIN_DIR or vim.fn.stdpath("data") .. "/lazy"
vim.opt.runtimepath:prepend(".")
for _, plugin in ipairs({ "gitlab.nvim", "nui.nvim", "diffview.nvim", "plenary.nvim", "nvim-web-devicons" }) do
  vim.opt.runtimepath:append(plugins .. "/" .. plugin)
end

require("core.mapping").setup_command()
require("gitlab.actions.draft_notes").rebuild_view = function() end
local discussions = require("gitlab.actions.discussions")
discussions.open()
vim.api.nvim_set_current_win(discussions.split.winid)

local function clean_and_switch(expected_view, expected_buf)
  local scratch = vim.api.nvim_create_buf(false, true)
  vim.cmd.Bds()
  assert(not vim.api.nvim_buf_is_valid(scratch), ":Bds should still delete unrelated hidden scratch buffers")
  assert(vim.api.nvim_buf_is_valid(expected_buf), ":Bds deleted the hidden GitLab view")
  vim.fn.maparg("c", "n", false, true).callback()
  assert(discussions.current_view_type == expected_view)
  assert(vim.api.nvim_get_current_buf() == expected_buf)
end

clean_and_switch("notes", discussions.unlinked_bufnr)
clean_and_switch("discussions", discussions.linked_bufnr)
discussions.close()
print("GitLab Discussions and Notes can switch both ways after :Bds")
