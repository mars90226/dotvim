local target_for = require("vimrc.plugins.sidekick.quit_target")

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

local function waiting_notifier(labels)
  local last_notice
  return function(pending)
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
end

local function prepare_targets(attached)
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
  return targets
end

local function request_exit(target)
  if target.exited() then
    return
  end
  target.send_ctrl_d()
  -- Some TUIs use the first Ctrl+D to ask for confirmation.
  local _, status = vim.wait(120, target.exited, 10)
  if status == -1 and not target.exited() then
    target.send_ctrl_d()
  end
end

local function request_all_exits(pending, show_waiting)
  local failures = {}
  for id, target in pairs(pending) do
    local ok, reason = pcall(request_exit, target)
    if not ok then
      failures[#failures + 1] = id .. ": " .. reason
    end
    if target.exited() then
      pending[id] = nil
      show_waiting(pending)
    end
  end
  return failures
end

local function wait_for_exits(pending, show_waiting)
  return vim.wait(5000, function()
    local changed = false
    for id, target in pairs(pending) do
      if target.exited() then
        pending[id] = nil
        changed = true
      end
    end
    if changed then
      show_waiting(pending)
    end
    return next(pending) == nil
  end, 50)
end

local function stop_attached_agents()
  check_unsaved_buffers()
  local sessions = require("sidekick.cli.session")
  local attached = sessions.attached()
  local labels = agent_labels(attached)
  local show_waiting = waiting_notifier(labels)
  show_waiting(attached)

  -- Resolve every destination before sending input to any agent.
  local pending = prepare_targets(attached)
  show_waiting(pending)

  local failures = request_all_exits(pending, show_waiting)
  if not wait_for_exits(pending, show_waiting) then
    failures[#failures + 1] = "Exit unconfirmed: " .. pending_agent_names(pending, labels)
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

return function()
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
