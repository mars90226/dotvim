vim.opt.runtimepath:prepend(".")
package.loaded["vimrc.choose"] = { is_enabled_plugin = function() end }
package.loaded["vimrc.utils"] = {}
package.loaded.sidekick = { setup = function() end }
local attached = {}
package.loaded["sidekick.cli.session"] = {
  attached = function()
    local running = {}
    for id, session in pairs(attached) do
      if vim.fn.jobwait({ session.job }, 0)[1] == -1 then
        running[id] = session
      end
    end
    return running
  end,
}

for _, plugin in ipairs(require("plug.plugins.ai")) do
  if plugin[1] == "mars90226/sidekick.nvim" then
    plugin.config(nil, plugin.opts)
  end
end
assert(vim.fn.exists(":QuitWithAttachedAgents") == 2)

if vim.uv.os_uname().sysname == "Linux" then
  local proc = require("vimrc.proc")
  local stat, missing = proc.read_stat(vim.fn.getpid())
  assert(stat and not missing)
  assert(stat.state:match("^%a$"))
  assert(type(stat.foreground_group) == "number")
  assert(stat.start_time:match("^%d+$"))

  local absent, pid_missing = proc.read_stat(2147483647)
  assert(absent == nil and pid_missing)
end

local sidekick = require("vimrc.plugins.sidekick")
local picker_send = require("vimrc.plugins.snacks").opts.picker.actions.sidekick_send
local sent_message, sent_picker
package.loaded["sidekick.cli"] = {
  send = function(opts)
    sent_message = opts.msg
  end,
}
package.loaded["sidekick.cli.picker.snacks"] = {
  send = function(picker)
    sent_picker = picker
  end,
}
local function picker(source, item)
  return {
    opts = { source = source },
    selected = function()
      return { item }
    end,
    close = function(self)
      self.closed = true
    end,
  }
end

local branch_picker = picker("git_branches", { branch = "topic", commit = "abc123" })
picker_send(branch_picker)
assert(branch_picker.closed and sent_message == "topic" and sidekick.get_selected_git_branch() == "topic")

local detached_picker = picker("git_branches", { commit = "def456" })
picker_send(detached_picker)
assert(detached_picker.closed and sent_message == "def456" and sidekick.get_selected_git_branch() == "def456")

local stash_picker = picker("git_stash", { stash = "stash@{0}", branch = "stash-topic", commit = "789abc" })
picker_send(stash_picker)
assert(stash_picker.closed and sent_message == "stash-topic" and sent_picker == nil, "Git stash must send the branch")
assert(sidekick.get_selected_git_branch() == "stash-topic")

local log_items = {
  git_log = { commit = "abc123", text = "abc123 sample commit" },
  git_log_file = { commit = "def456", file = "README.md", text = "def456 sample commit" },
  git_log_line = { commit = "789abc", file = "README.md", pos = { 1, 0 }, text = "789abc sample commit" },
}
for source, item in pairs(log_items) do
  local log_picker = picker(source, item)
  picker_send(log_picker)
  assert(
    log_picker.closed and sent_message == item.commit and sent_picker == nil,
    source .. " must send the commit SHA"
  )
  assert(sidekick.get_selected_git_branch() == item.commit)
end

local selected_ref = sidekick.get_selected_git_branch()
for _, source in ipairs({ "files", "git_files", "git_grep", "git_status", "git_diff" }) do
  local files_picker = picker(source, { file = "README.md", text = "README.md" })
  picker_send(files_picker)
  assert(sent_picker == files_picker and not files_picker.closed, source .. " must use Sidekick's file picker action")
  assert(sent_message == selected_ref and sidekick.get_selected_git_branch() == selected_ref)
end

local notices = {}
vim.notify = function(message, level, opts)
  notices[#notices + 1] = { message = message, level = level, id = opts.id }
end
local quit_calls = 0
local qall = vim.cmd.qall
vim.cmd.qall = function()
  quit_calls = quit_calls + 1
end

local function hidden_terminal(command, name)
  local editor = vim.api.nvim_get_current_buf()
  local terminal = vim.api.nvim_create_buf(false, false)
  vim.api.nvim_set_current_buf(terminal)
  local job = vim.fn.jobstart({ "/bin/sh", "-c", "printf 'READY\n'; " .. command }, { term = true })
  assert(job > 0)
  vim.api.nvim_set_current_buf(editor)
  return { backend = "terminal", job = job, buf = terminal, tool = { name = name } }
end

local function wait_ready(...)
  local sessions = { ... }
  local pending
  local ready = vim.wait(1000, function()
    pending = {}
    for index, session in ipairs(sessions) do
      if vim.api.nvim_buf_get_lines(session.buf, 0, 1, false)[1] ~= "READY" then
        pending[#pending + 1] = ("session %d (job %d)"):format(index, session.job)
      end
    end
    return #pending == 0
  end)
  assert(ready, "Missing READY from " .. table.concat(pending, ", "))
end

local single = hidden_terminal("read -r line", "codex")
local confirm = hidden_terminal("read -r line; read -r line", "claude")
local detached = hidden_terminal("read -r line")
wait_ready(single, confirm, detached)
attached = { first = single, second = confirm }
vim.bo.modified = true
vim.cmd("QuitWithAttachedAgents")
assert(quit_calls == 0 and #notices == 1 and notices[1].message:find("Save modified buffers", 1, true))
for _, session in pairs(attached) do
  assert(vim.fn.jobwait({ session.job }, 0)[1] == -1, "Sent to an agent with unsaved edits")
end

vim.bo.modified = false
local sent = {}
local chan_send = vim.api.nvim_chan_send
vim.api.nvim_chan_send = function(job, bytes)
  assert(bytes == "\004")
  assert(notices[2].level == vim.log.levels.INFO and notices[2].message:find("\nclaude, codex", 1, true))
  sent[job] = (sent[job] or 0) + 1
  return chan_send(job, bytes)
end
vim.cmd("QuitWithAttachedAgents")
vim.api.nvim_chan_send = chan_send
assert(quit_calls == 1, vim.inspect(notices))
assert(sent[single.job] == 1 and sent[confirm.job] == 2, vim.inspect(sent))
for _, session in pairs(attached) do
  assert(vim.fn.jobwait({ session.job }, 0)[1] ~= -1, "An attached agent survived")
end
assert(vim.fn.jobwait({ detached.job }, 0)[1] == -1, "Sent to a detached agent")
vim.api.nvim_chan_send(detached.job, "\004")
assert(vim.fn.jobwait({ detached.job }, 1000)[1] ~= -1)

local busy = hidden_terminal("read -r line; read -r line; printf 'BUSY\n'; read -r line", "claude")
local fast = hidden_terminal("read -r line", "claude")
wait_ready(busy, fast)
attached = { busy = busy, fast = fast }
local initial_notice = #notices + 1
local wait = vim.wait
vim.wait = function(timeout, condition, interval)
  if timeout ~= 5000 then
    return wait(timeout, condition, interval)
  end
  -- Keep real Ctrl+D delivery. Expire the final wait once only the busy job remains.
  assert(wait(1000, function()
    return vim.fn.jobwait({ fast.job }, 0)[1] ~= -1 and vim.api.nvim_buf_get_lines(busy.buf, 1, 2, false)[1] == "BUSY"
  end, interval))
  -- Removing the finished job must leave the busy job pending on subsequent polls.
  for poll = 1, 2 do
    assert(not condition(), "Busy agent reported as exited on poll " .. poll)
  end
  return false, -1
end
vim.cmd("QuitWithAttachedAgents")
vim.wait = wait
assert(quit_calls == 1 and #notices == initial_notice + 2, vim.inspect(notices))
local initial, remaining, warning = unpack(notices, initial_notice)
assert(initial.level == vim.log.levels.INFO and initial.message:match("\nclaude %(busy%), claude %(fast%)$"))
assert(remaining.id == initial.id and remaining.message:match("\nclaude %(busy%)$"))
assert(warning.level == vim.log.levels.WARN and warning.id == initial.id)
assert(warning.message == "Exit unconfirmed: claude (busy)")
assert(vim.fn.jobwait({ busy.job }, 0)[1] == -1)
vim.api.nvim_chan_send(busy.job, "\004")
assert(vim.fn.jobwait({ busy.job }, 1000)[1] ~= -1)

local original = hidden_terminal("read -r line", "codex")
local newcomer = hidden_terminal("read -r line", "claude")
wait_ready(original, newcomer)
attached = { original = original }
vim.api.nvim_chan_send = function(job, bytes)
  assert(job == original.job, "Sent Ctrl+D to a newly attached agent")
  attached.newcomer = newcomer
  return chan_send(job, bytes)
end
vim.cmd("QuitWithAttachedAgents")
vim.api.nvim_chan_send = chan_send
assert(quit_calls == 1 and notices[#notices].message == "Newly attached: newcomer")
assert(vim.fn.jobwait({ newcomer.job }, 0)[1] == -1)
vim.api.nvim_chan_send(newcomer.job, "\004")
assert(vim.fn.jobwait({ newcomer.job }, 1000)[1] ~= -1)

attached = {}
local prior_notices = #notices
vim.cmd("QuitWithAttachedAgents")
assert(quit_calls == 2 and #notices == prior_notices)
qall()
