local proc = require("vimrc.proc")

local function process_exited(pid, start_time)
  local stat, missing = proc.read_stat(pid)
  return missing or (stat and (stat.state == "Z" or stat.start_time ~= start_time))
end

local function check_foreground(pid, start_time)
  local stat = proc.read_stat(pid)
  assert(
    stat and stat.start_time == start_time and stat.state ~= "Z" and stat.foreground_group == pid,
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

  local exited, foreground, start_time
  if vim.uv.os_uname().sysname == "Linux" then
    -- A tmux pane can return to its shell when the foreground agent exits.
    local stat = proc.read_stat(pid)
    foreground = stat and stat.foreground_group
    local leader = foreground and foreground > 0 and proc.read_stat(foreground)
    assert(leader and leader.state ~= "Z", "Cannot identify the foreground process in " .. pane)
    start_time = leader.start_time
    exited = function()
      return process_exited(foreground, start_time)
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
    send_ctrl_d = function()
      local current = tmux({ "display-message", "-p", "-t", pane, format })
      assert(current == pane_info, "The attached tmux pane changed")
      if foreground then
        check_foreground(foreground, start_time)
      end
      tmux({ "send-keys", "-t", pane, "C-d" })
    end,
  }
end

local function herdr_target(session, job)
  local valid, reason = session:validate()
  assert(valid, reason)
  local identity = session.process_identity

  return {
    key = ("herdr:%d:%s"):format(identity.group, identity.starttime),
    exited = function()
      return process_exited(identity.group, identity.starttime)
    end,
    send_ctrl_d = function()
      check_foreground(identity.group, identity.starttime)
      vim.api.nvim_chan_send(job, "\004")
    end,
  }
end

local function terminal_target(job)
  return {
    key = "terminal:" .. job,
    exited = function()
      local status = vim.fn.jobwait({ job }, 0)[1]
      return status >= 0 or status == -3
    end,
    send_ctrl_d = function()
      vim.api.nvim_chan_send(job, "\004")
    end,
  }
end

return function(session)
  local source = session.parent or session
  if source.backend == "tmux" then
    return tmux_target(source)
  end

  assert(session.backend == "terminal" and session.job, "No interactive terminal for this session")
  if source.backend == "herdr" then
    return herdr_target(source, session.job)
  end

  assert(source.backend == "terminal", "Unsupported backend: " .. source.backend)
  return terminal_target(session.job)
end
