local sidekick = {}

local review_unique_instructions = [[請用繁體中文回答，忽略 agent plan。

請先確認目前的 HEAD 等於指定的 head SHA，再用 `glab mr view --comments`（不指定編號，使用目前 branch 對應的 MR）讀取討論。若 HEAD 已變更，請先回報並跟我確認 MR 編號。
若本對話已 review 過同一個 MR，請接續該 MR 的審查脈絡，以本輪固定範圍為準。
若 MR 討論或本對話中有本次指定範圍內的既有 review 意見，逐項依目前程式與 MR 討論重新確認：
- 已修正或 MR 明確決定不修：排除。
- 仍成立、尚未修正且未決定不修：保留在本次報告，標示「既有未解決」。
- 無法確認：列出待確認原因，不得默認已解決。

若沒有既有 review 意見，直接進行本次 review，不必尋找或要求提供前次結果。

曾出現在本對話、前次 AI review 或其他 reviewer 報告中，不是排除理由。
這項要求優先於 review skill 排除 already-known findings 的預設。
同根因問題只合併一次；報告須涵蓋新增問題及既有未解決問題。

若 MR 已 merged 或 closed，請先跟我確認。]]

sidekick.prompts = {
  git_branch = "{git_branch}",
  git_branch_selected = "{git_branch_selected}",
  review_from_base = "/review {review_scope}\n請用繁體中文回答",
  review_unique = "/review {review_scope}\n\n" .. review_unique_instructions,
  review_unique_instructions = review_unique_instructions,
  rebase_from_base = "請重新 rebase 指定範圍內的 commit。\n{review_scope}\n執行前請確認目前的 HEAD 仍等於範圍的 head SHA。",
  chinese = "請用繁體中文回答",
}

sidekick.selected_git_branch = nil

sidekick.create_new_tools = function(name, ...)
  local sidekick_config = require("sidekick.config")
  local tool = { cmd = { ... } }
  sidekick_config.cli.tools[name] = tool
end

local function git(cwd, args)
  local result = vim.system(vim.list_extend({ "git" }, args), { cwd = cwd, text = true }):wait()
  if result.code ~= 0 then
    return nil
  end
  return vim.trim(result.stdout)
end

sidekick.review_scope = function(ctx)
  local revisions = git(ctx.cwd, { "rev-parse", "refs/worktree/review-base^{commit}", "HEAD^{commit}" })
  if not revisions then
    return false
  end
  local base, head = revisions:match("^([0-9a-f]+)\n([0-9a-f]+)$")
  if not base then
    return false
  end
  return ("`worktree/review-base..@`。本輪以固定範圍 `%s..%s` 為準。"):format(base, head)
end

sidekick.current_git_branch = function(ctx)
  local cwd = ctx and ctx.cwd or vim.fn.getcwd(0)
  local branch = git(cwd, { "branch", "--show-current" })
  if branch and branch ~= "" then
    return branch
  end

  local commit = git(cwd, { "rev-parse", "--short", "HEAD" })
  if commit and commit ~= "" then
    return "detached HEAD @ " .. commit
  end

  return false
end

sidekick.get_selected_git_branch = function()
  return sidekick.selected_git_branch or false
end

local function branch_from_item(item)
  if not item then
    return nil
  end
  if item.branch and item.branch ~= "" then
    return item.branch
  end
  if item.commit and item.commit ~= "" then
    return item.commit
  end
  return item.text and vim.trim(item.text) or nil
end

sidekick.git_branch_from_snacks_item = branch_from_item

sidekick.send_git_branch_from_picker = function(picker)
  local item = picker:selected({ fallback = true })[1]
  local branch = branch_from_item(item)
  picker:close()

  if not branch or branch == "" then
    return
  end

  sidekick.selected_git_branch = branch
  require("sidekick.cli").send({ msg = branch })
end

sidekick.select_git_branch = function(opts)
  opts = opts or {}
  local context = require("sidekick.cli.context").ctx()

  Snacks.picker.git_branches({
    all = opts.all ~= false,
    cwd = context.cwd,
    confirm = function(picker)
      sidekick.send_git_branch_from_picker(picker)
    end,
  })
end

local quitting = false
local quit_notification = "QuitWithAttachedAgents"

local function check_unsaved_buffers()
  for _, buf in ipairs(vim.fn.getbufinfo({ bufmodified = 1 })) do
    local buftype = vim.bo[buf.bufnr].buftype
    if buftype == "" or buftype == "acwrite" then
      error("Save modified buffers before quitting with attached agents", 0)
    end
  end
end

local function proc_stat(pid)
  local file, _, errno = io.open(("/proc/%d/stat"):format(pid), "r")
  if not file then
    return nil, errno == 2
  end
  local stat = file:read("*a")
  file:close()
  local tail = stat and stat:match("^%d+ %(.+%) (.*)$")
  return tail and vim.split(tail, "%s+", { trimempty = true }), false
end

local function process_exited(pid, starttime)
  local stat, missing = proc_stat(pid)
  return missing or (stat and stat[20] and (stat[1] == "Z" or stat[20] ~= starttime))
end

local function check_foreground(pid, starttime)
  local stat = proc_stat(pid)
  assert(
    stat and stat[20] == starttime and stat[1] ~= "Z" and tonumber(stat[6]) == pid,
    "The original agent is no longer in the foreground"
  )
end

local function tmux(args)
  local result = vim.system(vim.list_extend({ "tmux" }, args), { text = true, timeout = 1500 }):wait()
  assert(result.code == 0, vim.trim(result.stderr or "tmux command failed"))
  return vim.trim(result.stdout)
end

local function tmux_target(session)
  local format = "#{pane_id}:#{pane_pid}:#{pane_dead}"
  local pane_info
  if session.tmux_pane_id then
    pane_info = tmux({ "display-message", "-p", "-t", session.tmux_pane_id, format })
  else
    pane_info = tmux({ "list-panes", "-s", "-t", "=" .. session.mux_session, "-F", format })
  end
  local pane, pid = pane_info:match("^(%%%d+):(%d+):0$")
  pid = tonumber(pid)
  assert(pid and (not session.tmux_pid or pid == session.tmux_pid), "Cannot identify the attached tmux pane")

  local exited, foreground, starttime
  if vim.uv.os_uname().sysname == "Linux" then
    -- A tmux pane can return to its shell when the foreground agent exits.
    local stat = proc_stat(pid)
    foreground = stat and tonumber(stat[6])
    local leader = foreground and foreground > 0 and proc_stat(foreground)
    assert(leader and leader[20] and leader[1] ~= "Z", "Cannot identify the foreground process in " .. pane)
    starttime = leader[20]
    exited = function()
      return process_exited(foreground, starttime)
    end
  else
    exited = function()
      local _, _, code = vim.uv.kill(pid, 0)
      return code == "ESRCH"
    end
  end

  return {
    key = "tmux:" .. pane,
    exited = exited,
    send = function()
      local current = tmux({ "display-message", "-p", "-t", pane, format })
      assert(current == pane_info, "The attached tmux pane changed")
      if foreground then
        check_foreground(foreground, starttime)
      end
      tmux({ "send-keys", "-t", pane, "C-d" })
    end,
  }
end

local function target_for(session)
  local source = session.parent or session
  if source.backend == "tmux" then
    return tmux_target(source)
  end

  assert(session.backend == "terminal" and session.job, "No interactive terminal for this session")
  local job = session.job
  local key = "terminal:" .. job
  local exited, identity
  if source.backend == "herdr" then
    local valid, reason = source:validate()
    assert(valid, reason)
    identity = source.process_identity
    key = ("herdr:%d:%s"):format(identity.group, identity.starttime)
    exited = function()
      return process_exited(identity.group, identity.starttime)
    end
  else
    assert(source.backend == "terminal", "Unsupported backend: " .. source.backend)
    exited = function()
      local status = vim.fn.jobwait({ job }, 0)[1]
      return status >= 0 or status == -3
    end
  end

  return {
    key = key,
    exited = exited,
    send = function()
      if identity then
        check_foreground(identity.group, identity.starttime)
      end
      vim.api.nvim_chan_send(job, "\004")
    end,
  }
end

local function send_exit(target)
  if target.exited() then
    return
  end
  target.send()
  -- Some TUIs use the first Ctrl+D to ask for confirmation.
  local _, status = vim.wait(120, target.exited, 10)
  if status == -1 and not target.exited() then
    target.send()
  end
end

local function agent_labels(attached)
  local labels, counts = {}, {}
  for id, session in pairs(attached) do
    local name = session.tool and session.tool.name or id
    labels[id] = name
    counts[name] = (counts[name] or 0) + 1
  end
  for id, name in pairs(labels) do
    if counts[name] > 1 then
      labels[id] = name .. " (" .. id .. ")"
    end
  end
  return labels
end

local function pending_agent_names(pending, labels)
  local names = {}
  for id in pairs(pending) do
    names[#names + 1] = labels[id]
  end
  table.sort(names)
  return table.concat(names, ", ")
end

local function stop_attached_agents()
  check_unsaved_buffers()
  local sessions = require("sidekick.cli.session")
  local attached = sessions.attached()
  local labels = agent_labels(attached)
  local last_notice
  local function show_waiting(pending)
    local names = pending_agent_names(pending, labels)
    if names == "" or names == last_notice then
      return
    end
    last_notice = names
    vim.notify("Waiting for attached Sidekick agents to exit…\n" .. names, vim.log.levels.INFO, {
      id = quit_notification,
      title = quit_notification,
      timeout = false,
      history = false,
    })
    vim.cmd.redraw()
  end
  show_waiting(attached)

  local targets = {}
  local seen = {}
  for id, session in pairs(attached) do
    local ok, target = pcall(target_for, session)
    if not ok then
      error("Cannot prepare " .. id .. "\n" .. target, 0)
    end
    if not seen[target.key] then
      targets[id] = target
      seen[target.key] = true
    end
  end
  show_waiting(targets)

  local failures = {}
  for id, target in pairs(targets) do
    local ok, reason = pcall(send_exit, target)
    if not ok then
      failures[#failures + 1] = id .. ": " .. reason
    end
    if target.exited() then
      targets[id] = nil
      show_waiting(targets)
    end
  end

  local all_exited = vim.wait(5000, function()
    local changed = false
    for id, target in pairs(targets) do
      if target.exited() then
        targets[id] = nil
        changed = true
      end
    end
    if changed then
      show_waiting(targets)
    end
    return next(targets) == nil
  end, 50)
  if not all_exited then
    failures[#failures + 1] = "Exit unconfirmed: " .. pending_agent_names(targets, labels)
  end
  for id, session in pairs(sessions.attached()) do
    if attached[id] ~= session then
      failures[#failures + 1] = "Newly attached: " .. id
    end
  end
  if #failures > 0 then
    error(table.concat(failures, "\n"), 0)
  end
  check_unsaved_buffers()
end

function sidekick.quit_with_attached_agents()
  if quitting then
    return
  end
  quitting = true
  local ok, reason = pcall(function()
    stop_attached_agents()
    vim.cmd.qall()
  end)
  quitting = false
  if not ok then
    vim.notify(reason, vim.log.levels.WARN, { id = quit_notification, title = quit_notification })
  end
end

return sidekick
