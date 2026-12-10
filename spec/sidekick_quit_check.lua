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
  assert(vim.wait(1000, function()
    return vim.api.nvim_buf_get_lines(terminal, 0, 1, false)[1] == "READY"
  end))
  return { backend = "terminal", job = job, tool = { name = name } }
end

local single = hidden_terminal("read -r line", "codex")
local confirm = hidden_terminal("read -r line; read -r line", "claude")
attached = { first = single, second = confirm }
local detached = hidden_terminal("read -r line")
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

local busy = hidden_terminal("read -r line; read -r line; read -r line", "claude")
local fast = hidden_terminal("read -r line", "claude")
attached = { busy = busy, fast = fast }
local initial_notice = #notices + 1
local wait = vim.wait
vim.wait = function(timeout, condition, interval)
  return wait(math.min(timeout, 200), condition, interval)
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

attached = {}
local prior_notices = #notices
vim.cmd("QuitWithAttachedAgents")
assert(quit_calls == 2 and #notices == prior_notices)
qall()
