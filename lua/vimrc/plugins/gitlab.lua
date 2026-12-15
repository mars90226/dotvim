local gitlab = require("gitlab")
local gitlab_server = require("gitlab.server")
local gitlab_utils = require("gitlab.utils")

local check = require("vimrc.check")
local my_copilot = require("vimrc.plugins.copilot")
local open_in_system_browser = gitlab_utils.open_in_browser

local my_gitlab = {}

my_gitlab.panel_height = 12

my_gitlab.is_comment_popup = function(buf)
  local comment_popup = require("gitlab.actions.comment").comment_popup
  return comment_popup and comment_popup.bufnr == buf
end

my_gitlab.minimize_discussion = function()
  vim.cmd([[resize 1]])
end

my_gitlab.reset_discussion = function()
  vim.cmd([[resize ]] .. my_gitlab.panel_height)
end

my_gitlab.setup_config = function()
  gitlab_utils.open_in_browser = function(url)
    if not check.has_ssh_host_client() or vim.env.OPEN_URL_FORCE_LOCAL == "1" then
      return open_in_system_browser(url)
    end

    -- SSH passes this command to the client shell, which must see the URL as one argument.
    local quoted_url = "'" .. url:gsub("'", [['"'"']]) .. "'"
    vim.fn.jobstart({ "ssh", "--", vim.env.SSH_CLIENT_HOST, "firefox " .. quoted_url })
  end

  gitlab.setup({
    debug = { go_request = false, go_response = false },
    popup = { temp_registers = { "g" } },
  })
end

my_gitlab.setup_mapping = function()
  vim.keymap.set("n", "glb", function()
    gitlab_server.restart(function()
      vim.cmd.tabclose()
      gitlab.review() -- Reopen the reviewer after the server restarts
    end)
  end, { desc = "Restart gitlab.nvim server & review" })
  vim.keymap.set("n", "glk", function()
    gitlab_server.restart(function()
      vim.notify("GitLab server restarted")
    end)
  end, { desc = "Restart gitlab.nvim server" })
  vim.keymap.set("n", "glrc", function()
    gitlab.choose_merge_request({ state = "all" })
  end, { desc = "GitLab choose merge request" })
  vim.keymap.set("n", "glZ", function()
    gitlab_server.shutdown(function()
      vim.cmd.tabclose()
    end)
  end, { desc = "Shutdown gitlab.nvim server" })

  -- TODO: Make key mapping (`s`) for creating suggestion do not wait for nvim-surround
end

my_gitlab.setup_autocmd = function()
  -- Trick to make copilot.lua & blink.cmp work with gitlab.nvim's popup
  my_copilot.add_attach_filter(function()
    -- Check if popup is gitlab.nvim's comment popup or note popup
    if my_gitlab.is_comment_popup(vim.api.nvim_get_current_buf()) then
      return true
    end

    -- Ignore buffer with filetype other than markdown
    if vim.bo.filetype ~= "markdown" then
      return false
    end

    -- HACK: Check if popup is gitlab.nvim's popup by checking if the buffer has buffer local key
    -- mapping for the perform action keymap "ZZ" And check if the source of the perform action
    -- keymap is from gitlab.nvim
    local perform_action_handler = vim.fn.maparg("ZZ", "n", false, true)
    if perform_action_handler.buffer ~= 1 then
      -- Ignore buffer that doesn't have buffer local key mapping for the perform action keymap "ZZ"
      return false
    end
    local perform_action_handler_info = debug.getinfo(perform_action_handler.callback, "S")
    if perform_action_handler_info == nil then
      return false
    end

    -- Check if the source of the perform action keymap is from gitlab.nvim
    if perform_action_handler_info.source:find("/gitlab.nvim/", 1, true) then
      return true
    end

    return false
  end)
end

my_gitlab.setup = function()
  my_gitlab.setup_config()
  my_gitlab.setup_mapping()
  my_gitlab.setup_autocmd()
end

return my_gitlab
