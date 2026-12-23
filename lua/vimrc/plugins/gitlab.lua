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
    keymaps = { global = { copy_mr_url = "glU" } },
    debug = { go_request = false, go_response = false },
    popup = { temp_registers = { "g" } },
  })
end

local function refresh_checkout(cwd)
  vim.cmd.checktime()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "floggraph" then
      vim.api.nvim_win_call(win, function()
        -- nvim_win_call does not switch to the graph's local working directory.
        local workdir = vim.fn["flog#state#GetBufState"]().workdir
        if vim.fn.FugitiveExtractGitDir(workdir) == vim.fn.FugitiveExtractGitDir(cwd) then
          vim.fn["flog#backend#SetupGitBuffer"](workdir)
          vim.fn["flog#floggraph#buf#Update"]()
        end
      end)
    end
  end
end

local function checkout_refs(cwd)
  -- Keep HEAD available for partial failure detection even if the base is missing.
  local cmd = { "git", "rev-parse", "--revs-only", "HEAD", "refs/worktree/review-base" }
  local result = vim.system(cmd, { cwd = cwd, text = true }):wait()
  if result.code == 0 then
    local refs = vim.split(result.stdout, "\n", { trimempty = true })
    return refs[1], refs[2]
  end
end

local updating = false
local update_id = 0

local function refresh_review(cwd, current)
  if not current() then
    return
  end
  local state = gitlab.state
  local client = require("gitlab.client")
  local original = vim.deepcopy(state.INFO)
  local function failed(err)
    if current() then
      client.notify_error(err)
      vim.notify("Could not refresh the MR. Run glu again before reviewing", vim.log.levels.WARN)
    end
  end

  -- The plugin's state loaders publish INFO before the revisions request completes.
  client.send_request(state.dependencies.info.endpoint, "GET", nil, function(response)
    if not current() then
      return
    end
    local info = response.info
    if type(info) ~= "table" or info.id ~= original.id or info.web_url ~= original.web_url then
      return failed()
    end
    client.send_request(state.dependencies.revisions.endpoint, "GET", nil, function(data)
      if not current() then
        return
      end
      local head, base = checkout_refs(cwd)
      local refs = info.diff_refs
      local revision = type(data.Revisions) == "table" and data.Revisions[1]
      if
        not head
        or not base
        or type(refs) ~= "table"
        or refs.head_sha ~= head
        or refs.base_sha ~= base
        or type(revision) ~= "table"
        or revision.head_commit_sha ~= head
        or revision.base_commit_sha ~= base
      then
        return vim.notify("MR revisions do not match the checkout. Run glu again before reviewing", vim.log.levels.WARN)
      end
      -- Do not overwrite edits made while the two requests were in flight.
      if not vim.deep_equal(state.INFO, original) then
        return failed()
      end
      -- Inline comments calculate hunks from INFO and submit the first revision.
      state.INFO = info
      state.MR_REVISIONS = data.Revisions
      require("diffview.api").set_revs(base .. ".." .. head, { view = require("gitlab.reviewer").diffview })
    end, failed)
  end, failed)
end

local function report_notices(lines)
  for _, line in ipairs(lines) do
    if line:match("^Review checkout is ready, but") or line:match("^Warning: gitlab%.nvim") then
      vim.notify(vim.trim(line), vim.log.levels.WARN)
    elseif line:match("^Saved the previous MR branch tip in ") then
      vim.notify(vim.trim(line))
    end
  end
end

local function update_review()
  local cwd, remote = vim.env.GLAB_REVIEW_CWD, vim.env.GLAB_REVIEW_REMOTE
  local info = gitlab.state.INFO
  if updating then
    return vim.notify("MR update already running", vim.log.levels.WARN)
  end
  if
    not cwd
    or vim.fn.isdirectory(cwd) == 0
    or not remote
    or not info
    or not info.web_url
    or tostring(info.iid) ~= vim.env.GLAB_REVIEW_IID
  then
    return vim.notify("Open this MR with glab_review before updating", vim.log.levels.WARN)
  end
  local reviewer = require("gitlab.reviewer")
  if not reviewer.diffview or not reviewer.tabid or not vim.api.nvim_tabpage_is_valid(reviewer.tabid) then
    return vim.notify("Open the GitLab reviewer with glS before updating", vim.log.levels.WARN)
  end
  for _, buf in ipairs(vim.fn.getbufinfo({ bufmodified = 1 })) do
    local kind = vim.bo[buf.bufnr].buftype
    if kind == "" or kind == "acwrite" then
      return vim.notify("Save modified buffers before updating the MR", vim.log.levels.WARN)
    end
  end
  local sessions = package.loaded["sidekick.cli.session"]
  if sessions and next(sessions.attached()) then
    if vim.fn.confirm("Sidekick agents attached. Update the checkout?", "&Yes\n&No", 2) ~= 1 then
      return
    end
  end

  local old_head = checkout_refs(cwd)
  local view, session = reviewer.diffview, gitlab.state.session
  update_id = update_id + 1
  local id = update_id
  local function current()
    return id == update_id
      and view
      and reviewer.diffview == view
      and reviewer.tabid
      and gitlab.state.session == session
      and gitlab.state.INFO
      and gitlab.state.INFO.web_url == info.web_url
  end

  local previous = vim.api.nvim_get_current_win()
  vim.cmd("botright 12new")
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_get_current_buf()
  vim.b[buf].keep_terminal_exit_prompt = true
  local function close_terminal()
    if
      vim.api.nvim_win_is_valid(win)
      and vim.api.nvim_win_get_buf(win) == buf
      and vim.api.nvim_win_is_valid(previous)
    then
      if vim.api.nvim_get_current_win() == win then
        vim.api.nvim_set_current_win(previous)
      end
      vim.api.nvim_win_close(win, true)
    end
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
  end

  local cmd = { "bash", "-c", [[source ~/.bash_aliases && glab_review_update "$@"]], "glu", info.web_url, remote }
  updating = true
  local output = {}
  local ok, job = pcall(vim.fn.jobstart, cmd, {
    term = true,
    cwd = cwd,
    stdout_buffered = true,
    on_stdout = function(_, lines)
      output = lines
    end,
    on_exit = vim.schedule_wrap(function(_, code)
      updating = false
      report_notices(output)
      if code ~= 0 then
        if checkout_refs(cwd) ~= old_head then
          vim.notify("HEAD changed but review base may be stale. Run glu again before reviewing", vim.log.levels.WARN)
          refresh_checkout(cwd)
          return
        end
        return vim.notify("MR update cancelled or failed. Check terminal output", vim.log.levels.WARN)
      end
      close_terminal()
      refresh_checkout(cwd)
      refresh_review(cwd, current)
    end),
  })
  if not ok or job <= 0 then
    updating = false
    close_terminal()
    return vim.notify("Could not start MR update: " .. tostring(job), vim.log.levels.ERROR)
  end
  vim.cmd.startinsert()
end

local function review_context()
  local cwd = vim.env.GLAB_REVIEW_CWD and vim.uv.fs_realpath(vim.env.GLAB_REVIEW_CWD)
  local info = gitlab.state.INFO
  if updating or not cwd or not info or not info.web_url or tostring(info.iid) ~= vim.env.GLAB_REVIEW_IID then
    return
  end
  local head, base = checkout_refs(cwd)
  local refs = info.diff_refs
  if refs and head and base and head == refs.head_sha and base == refs.base_sha then
    return { cwd = cwd, mr = info.web_url, base = base, head = head }
  end
end

my_gitlab.setup_mapping = function()
  vim.keymap.set("n", "glr", function()
    require("vimrc.plugins.glr").open(review_context)
  end, { desc = "Run or collect GitLab reviews" })
  vim.keymap.set("n", "glu", update_review, { desc = "Update GitLab MR checkout and review base" })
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
