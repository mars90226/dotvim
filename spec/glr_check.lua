local config = vim.fn.getcwd()
local plugins = vim.env.NVIM_TEST_PLUGIN_DIR or vim.fn.stdpath("data") .. "/lazy"
vim.opt.rtp:prepend(config)
for _, name in ipairs({
  "gitlab.nvim",
  "nui.nvim",
  "plenary.nvim",
  "diffview.nvim",
  "sidekick.nvim",
  "nvim-web-devicons",
}) do
  vim.opt.rtp:prepend(plugins .. "/" .. name)
end
vim.o.columns = 240
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
-- Only the disposable SQLite database needs fast journal syncs. Keep the
-- executable PTY recorders in the regular temp directory (shm can be noexec).
local function setup_state(mkdtemp)
  local state_dir = mkdtemp("/dev/shm/nvim-glr-XXXXXX")
  if state_dir then
    vim.api.nvim_create_autocmd("VimLeavePre", {
      once = true,
      callback = function()
        vim.fn.delete(state_dir, "rf")
      end,
    })
  end
  vim.env.GLR_STATE_DIR = state_dir or root .. "/state"
  return state_dir
end

setup_state(function()
  return nil, "EROFS"
end)
assert(vim.env.GLR_STATE_DIR == root .. "/state", "Expected local state when /dev/shm is read-only")
local created_dir = setup_state(vim.uv.fs_mkdtemp)
if created_dir then
  assert(vim.env.GLR_STATE_DIR == created_dir, "Expected GLR to use the directory created in /dev/shm")
end
if vim.env.GLR_TEST_STATE_FILE then
  assert(vim.fn.writefile({ vim.env.GLR_STATE_DIR }, vim.env.GLR_TEST_STATE_FILE) == 0)
end
vim.env.GLAB_REVIEW_CWD = root
vim.env.GLAB_REVIEW_IID = "42"
vim.env.GIT_CONFIG_GLOBAL = "/dev/null"
vim.env.GIT_CONFIG_NOSYSTEM = "1"
local function output(out)
  assert(out.code == 0, out.stderr)
  return vim.trim(out.stdout)
end
local function command(cmd, data)
  return output(vim.system(cmd, { cwd = root, text = true, stdin = data and vim.json.encode(data) }):wait())
end
local function git(...)
  return command({ "git", ... })
end
git("init", "-q")
local function commit(msg)
  git("-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "--allow-empty", "-qm", msg)
  return git("rev-parse", "HEAD")
end
local base, head = commit("base"), commit("old")
git("update-ref", "refs/worktree/review-base", base)
local url = "https://example.invalid/test/-/merge_requests/42"
local tools = {}
for _, agent in ipairs({ "codex", "claude" }) do
  -- Use actual Sidekick terminal jobs with a local recorder in place of either CLI.
  local path = root .. "/" .. agent
  vim.fn.writefile(
    vim.split(
      [=[#!/usr/bin/env python3
import os, sys, tty
# Publish only complete snapshots, including an empty draft after Ctrl-U.
def publish(path, data):
    with open(path+".tmp","wb") as f:
        f.write(data)
    os.replace(path+".tmp",path)

tty.setraw(0)
os.write(1,b"\x1b[?2004h"+b"ready\r\n"*8)
for i in range(10):
    data=b""
    while not data.endswith(b"\r"):
        data+=os.read(0,8192)
        if data.endswith(b"\x15"): # Simulate clearing the current draft with Ctrl-U.
            data=b""
        publish(sys.argv[0]+str(i)+".input",data)
    publish(sys.argv[0]+str(i),data.replace(b"\x1b[200~",b"").replace(b"\x1b[201~",b"").replace(b"\r",b"\n"))
]=],
      "\n"
    ),
    path
  )
  vim.fn.setfperm(path, "rwx------")
  tools[agent] = { cmd = { path } }
end
require("sidekick").setup({ cli = { tools = tools, watch = false, mux = { enabled = false } } })
require("gitlab.server").build = function() end
require("gitlab.health").check = function()
  return true
end
require("vimrc.plugins.gitlab").setup()
local state = require("gitlab").state
state.INFO = { web_url = url, iid = 42, diff_refs = { base_sha = base, head_sha = head } }
state.initialized, state.go_server_running = true, true
local notices, requests = {}, {}
vim.notify = function(msg)
  table.insert(notices, msg)
end
local pending
require("gitlab.client").send_request = function(path, method, body, success, failure)
  if method == "GET" then
    assert(path == state.dependencies.info.endpoint and not pending)
    pending = { success = success, failure = failure }
    return
  end
  assert(method == "POST" and path == "/mr/comment")
  table.insert(requests, body.comment)
end
local function respond(info)
  local check = assert(pending, vim.inspect(notices))
  pending = nil
  if info then
    check.success({ info = info })
  else
    check.failure()
  end
end
local function select_item(prefix, inspect)
  local selected = false
  vim.ui.select = function(items, opts, cb)
    if inspect then
      inspect(items)
    end
    for _, item in ipairs(items) do
      if vim.startswith(opts.format_item(item), prefix) then
        selected = true
        cb(item)
        return
      end
    end
  end
  vim.api.nvim_feedkeys("glr", "xt", false)
  assert(selected, prefix .. vim.inspect(notices))
end
local function list_job(mr)
  return vim.system({ "glr", "list", root, mr }, { cwd = root, text = true })
end
local function rows(mr)
  return vim.json.decode(output(list_job(mr or url):wait()))
end
-- The raw PTY does not echo writes, so file updates need their own short poll interval.
local function submitted(agent, turn, first, last, marker)
  local path = root .. "/" .. agent .. turn
  assert(
    vim.wait(8000, function()
      return vim.fn.filereadable(path) == 1
    end, 1),
    vim.inspect(notices)
  )
  local msg = table.concat(vim.fn.readfile(path), "\n")
  if marker then
    -- The submission file can still be pending when glv has already sent Enter.
    -- Check the recorded byte order even if the PTY combined both writes.
    local input = table.concat(vim.fn.readfile(path .. ".input", "b"), "\n")
    assert(input:match("^[^\r]*" .. marker .. "\r$"), "Unexpected Enter before manual submission")
    msg = assert(msg:match("^(.*)" .. marker .. "$"), "Missing manual submission marker")
  end
  local id = assert(msg:match("^%[glr:(%x+)%]"), msg)
  assert(msg:find(first .. ".." .. last, 1, true) and not msg:find("/review", 1, true), msg)
  assert(msg:find(require("vimrc.plugins.sidekick").prompts.review_unique_instructions, 1, true), msg)
  local event = { hook_event_name = "UserPromptSubmit", session_id = agent, cwd = root, prompt = msg }
  event[agent == "codex" and "turn_id" or "prompt_id"] = tostring(turn)
  command({ "glr", agent }, event)
  return function()
    event.hook_event_name = "Stop"
    event.last_assistant_message = "報告 " .. agent .. turn .. "\n[glr-done:" .. id .. "]"
    command({ "glr", agent }, event)
  end
end

-- Drive glr's watcher at the state transitions under test. Keep real
-- timers for terminal delivery and real asynchronous glr list processes.
local scheduled, next_delay = {}, nil
local draft_callbacks
local defer_fn = vim.defer_fn
vim.defer_fn = function(callback, delay)
  if debug.getinfo(callback, "S").source:match("/vimrc/plugins/glr%.lua$") then
    if delay == 2000 or delay == 5000 then
      next_delay = delay
      table.insert(scheduled, callback)
      return
    elseif draft_callbacks then
      table.insert(draft_callbacks, callback)
      return
    end
  end
  return defer_fn(callback, delay)
end
local function poll()
  local batch = scheduled
  scheduled = {}
  assert(#batch > 0, "Expected a scheduled glr poll")
  for _, callback in ipairs(batch) do
    callback()
  end
end

local function poll_and_expect_delay(expected)
  poll()
  assert(
    vim.wait(3500, function()
      return #scheduled == 1
    end),
    vim.inspect(notices)
  )
  assert(next_delay == expected, ("expected %d ms, got %d ms"):format(expected, next_delay))
end

local win = vim.api.nvim_get_current_win()
select_item("New Codex + Claude")
assert(#rows() == 2, vim.inspect(notices))
-- In headless terminal-normal mode the window cursor stays on line one.
-- Follow the recorder's output so Sidekick sees a ready terminal instead
-- of falling back to its five-second startup timeout.
local sessions = require("sidekick.cli.session")
for _, terminal in pairs(sessions.attached()) do
  assert(
    vim.wait(8000, function()
      return vim.api.nvim_buf_get_lines(terminal.buf, 7, 8, false)[1] == "ready"
    end),
    "Recorder did not start: " .. terminal.id
  )
  vim.api.nvim_win_set_cursor(terminal.win, { 8, 0 })
end
local cx = submitted("codex", 0, base, head)
-- One acknowledgement is still outstanding, then both agents are running.
assert(next_delay == 2000)
poll_and_expect_delay(2000)
local cl = submitted("claude", 0, base, head)
poll_and_expect_delay(5000)
select_item("Rerun")
assert(#rows() == 2)
cx()
poll()
assert(
  vim.wait(3500, function()
    return table.concat(notices):find("Codex review ready")
  end),
  vim.inspect(notices)
)
assert(next_delay == 5000)
assert(vim.api.nvim_get_current_win() == win)
select_item("Note: Codex")
local comment = require("gitlab.actions.comment")
local buf = comment.comment_popup.bufnr
local function note()
  return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end
assert(note() == "Codex review:\n\n報告 codex0", note())
vim.api.nvim_set_current_win(comment.comment_popup.winid)
cl()
poll()
assert(vim.wait(3500, function()
  return table.concat(notices):find("Claude review ready")
end))
assert(vim.api.nvim_get_current_buf() == buf and note() == "Codex review:\n\n報告 codex0")
local function zz()
  vim.api.nvim_feedkeys("ZZ", "xt", false)
end
local session = state.session
vim.api.nvim_set_current_win(comment.draft_popup.winid)
state.session = "another-server"
zz()
assert(not pending and #requests == 0 and note() == "Codex review:\n\n報告 codex0")
state.session = session
zz()
respond({ web_url = url, diff_refs = { head_sha = "remote", base_sha = base } })
assert(#requests == 0 and vim.api.nvim_buf_is_valid(buf))
vim.api.nvim_set_current_win(comment.comment_popup.winid)
zz()
respond({ web_url = url, diff_refs = { head_sha = head, base_sha = "remote-base" } })
assert(#requests == 0 and vim.api.nvim_buf_is_valid(buf))
zz()
state.session = "changed-during-get"
respond(state.INFO)
state.session = session
assert(#requests == 0 and vim.api.nvim_buf_is_valid(buf))
zz()
respond()
assert(#requests == 0 and vim.api.nvim_buf_is_valid(buf))
zz()
zz()
vim.api.nvim_buf_set_lines(buf, -1, -1, false, { "additional draft" })
respond(state.INFO)
assert(#requests == 0 and note():find("additional draft"))
zz()
respond({ web_url = url .. "-different", diff_refs = state.INFO.diff_refs })
assert(#requests == 0 and vim.api.nvim_win_is_valid(comment.comment_popup.winid) and note():find("additional draft"))
-- Expire A without sleeping. Its late success must not submit or consume retry B.
local defer, expire = vim.defer_fn, nil
vim.defer_fn = function(callback, delay)
  if delay == 15000 then
    expire = callback
    return
  end
  return defer(callback, delay)
end
zz()
vim.defer_fn = defer
local first = assert(pending)
pending = nil
assert(expire)
expire()
zz()
assert(pending)
first.success({ info = state.INFO })
assert(#requests == 0 and note():find("additional draft"))
local notice_count = #notices
respond()
assert(#requests == 0 and vim.api.nvim_win_is_valid(comment.comment_popup.winid) and note():find("additional draft"))
assert(#notices > notice_count and notices[#notices]:find("Could not verify the remote MR"))
local new = commit("new")
vim.api.nvim_feedkeys("ZZ", "xt", false)
assert(#requests == 0 and vim.api.nvim_buf_is_valid(buf))
vim.api.nvim_feedkeys("ZQ", "xt", false)
git("update-ref", "refs/worktree/review-base", head)
state.INFO.diff_refs = { base_sha = head, head_sha = new }
select_item("View only: Claude")
assert(not vim.bo.modifiable and #requests == 0)
vim.cmd.close()
local attached = {}
for _, session in pairs(sessions.attached()) do
  attached[vim.fs.basename(session.tool.cmd[1])] = session
end
-- Run GLR callbacks scheduled by this action before sending the PTY marker.
-- The marker only acknowledges bytes already written to the terminal.
local function assert_draft(terminal, path, draft, action)
  draft_callbacks = {}
  action()
  for _, callback in ipairs(draft_callbacks) do
    callback()
  end
  draft_callbacks = nil
  assert(#terminal.send_queue == 0, "Unexpected queued input")
  vim.api.nvim_chan_send(terminal.job, "!")
  assert(
    vim.wait(1000, function()
      return vim.fn.getfsize(path .. ".input") >= #draft + 1 or vim.fn.filereadable(path) == 1
    end, 1),
    "Recorder did not acknowledge the draft"
  )
  assert(vim.fn.filereadable(path) == 0, "Unexpected submission")
  assert(table.concat(vim.fn.readfile(path .. ".input", "b"), "\n") == draft .. "!", "Draft changed")
end

-- A reused direct terminal may already have a draft. Only the user clears it.
local draft_path = root .. "/codex1.input"
vim.api.nvim_chan_send(attached.codex.job, "unsent draft")
assert(vim.wait(1000, function()
  return vim.fn.getfsize(draft_path) == #"unsent draft"
end, 1))
assert_draft(attached.codex, root .. "/codex1", "unsent draft", function()
  select_item("Rerun")
  assert(#rows() == 4, vim.inspect(notices))
end)
vim.api.nvim_chan_send(attached.codex.job, "\021")
assert(vim.wait(1000, function()
  return vim.fn.getfsize(draft_path) == 0
end, 1))
local function manual(agent, turn)
  local terminal = attached[agent]
  local path = root .. "/" .. agent .. turn
  vim.api.nvim_set_current_win(terminal.win)
  assert(vim.fn.getfsize(path .. ".input") <= 0)
  vim.api.nvim_feedkeys("glv", "xt", false)
  assert(
    vim.wait(1000, function()
      return vim.fn.getfsize(path .. ".input") > 0
    end, 1),
    vim.inspect(notices)
  )
  assert(vim.fn.filereadable(path) == 0)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(terminal.buf, "n")) do
    assert(mapping.lhs ~= "glv")
  end
  local marker = "\029"
  vim.api.nvim_chan_send(terminal.job, marker .. "\r")
  vim.api.nvim_set_current_win(win)
  return submitted(agent, turn, head, new, marker)
end
manual("codex", 1)()
local finish_claude = manual("claude", 1)
-- Claude is running. A partial retry adds a pending Codex prompt to the same watcher.
poll_and_expect_delay(5000)
select_item("Rerun")
assert(#rows() == 5)
poll_and_expect_delay(2000)
manual("codex", 2)()
finish_claude()
select_item("Note: Claude")
vim.api.nvim_set_current_win(comment.comment_popup.winid)
zz()
respond(state.INFO)
assert(#requests == 1 and requests[1] == "Claude review:\n\n報告 claude1", vim.inspect({ requests, notices }))
select_item("Rerun")
assert(#rows() == 7, vim.inspect(notices))
manual("codex", 3)
manual("claude", 2)()
local function wait_for_pause(terminal)
  local clock = os.time
  os.time = function()
    return clock() + 3601
  end
  poll()
  local paused = vim.wait(3500, function()
    return table.concat(notices):find(terminal.id .. ": polling paused", 1, true)
  end)
  os.time = clock
  assert(paused, vim.inspect(notices))
end
local function reopen()
  vim.ui.select = function(_, _, cb)
    cb(nil)
  end
  vim.api.nvim_feedkeys("glr", "xt", false)
end

-- Both a suspended watcher and a failed poll must retain the original job.
wait_for_pause(attached.codex)
local system = vim.system
vim.system = function(cmd, opts, callback)
  if cmd[1] == "glr" and cmd[2] == "list" and callback then
    callback({ code = 1, stderr = "simulated list error" })
    return
  end
  return system(cmd, opts, callback)
end
reopen()
poll()
local failed = vim.wait(3500, function()
  return table.concat(notices):find("simulated list error")
end)
vim.system = system
assert(failed, vim.inspect(notices))
reopen()
local job = attached.codex.job
assert(vim.fn.jobstop(job) == 1)
assert(vim.fn.jobwait({ job }, 1000)[1] ~= -1)
poll()
assert(
  vim.wait(4500, function()
    return table.concat(notices):find("Stopped tracking review.", 1, true)
  end),
  vim.inspect(notices)
)
local cancelled = vim.iter(rows()):find(function(row)
  return row.agent == "codex"
end)
assert(cancelled and cancelled.status == "cancelled", vim.inspect(notices))

-- A mux wrapper looks like a terminal but its active pane can be a shell.
local mux = attached.claude
mux.parent = { tool = mux.tool }
mux.mux_backend = "tmux"
vim.api.nvim_chan_send(mux.job, "draft")
local input = root .. "/claude3.input"
assert(vim.wait(1000, function()
  return vim.fn.getfsize(input) == #"draft"
end, 1))
assert_draft(mux, root .. "/claude3", "draft", function()
  select_item("Review in " .. mux.id)
end)
-- Reattach the same terminal under a different MR. Declining must preserve the old run.
local old = rows()[1]
local other_url = "https://example.invalid/test/-/merge_requests/43"
state.INFO.web_url, state.INFO.iid, vim.env.GLAB_REVIEW_IID = other_url, 43, "43"
local confirm, answer, prompts = vim.fn.confirm, 2, {}
vim.fn.confirm = function(msg, _, default)
  assert(default == 2)
  table.insert(prompts, msg)
  return answer
end
mux.manual_input, mux.mux_backend = true, "herdr"
local valid = true
mux.parent.validate = function()
  return valid, "foreground changed"
end
select_item("Review in " .. mux.id)
assert(
  #prompts == 1
    and prompts[1]:find(url, 1, true)
    and prompts[1]:find(mux.id, 1, true)
    and prompts[1]:find(old.id:sub(1, 6), 1, true),
  vim.inspect(notices)
)
-- Read both MRs concurrently, finishing both reads before the next action.
local function review_lists()
  local original, other = list_job(url), list_job(other_url)
  local first, second = original:wait(), other:wait()
  return output(first), output(second)
end
local original, other = review_lists()
assert(vim.json.decode(original)[1].status == "pending" and other == "[]")
answer = 1
select_item("Review in " .. mux.id)
vim.fn.confirm = confirm
original, other = review_lists()
assert(#prompts == 2 and vim.json.decode(original)[1].status == "cancelled")
local active = vim.json.decode(other)[1]
assert(active.status == "pending" and active.id ~= old.id)
local labelled = false
select_item("Review in " .. mux.id, function(items)
  for _, item in ipairs(items) do
    if item.label:find(active.id:sub(1, 6), 1, true) and item.label:find(mux.id, 1, true) then
      labelled = true
    end
  end
end)
assert(labelled)
-- Herdr attachment is alive, but the foreground agent has changed since show().
valid = false
vim.api.nvim_set_current_win(mux.win)
assert_draft(mux, root .. "/claude3", "draft!", function()
  vim.api.nvim_feedkeys("glv", "xt", false)
end)
assert(table.concat(notices):find("foreground changed", 1, true), vim.inspect(notices))
vim.api.nvim_set_current_win(win)
mux.manual_input = false
assert(vim.fn.jobstop(mux.job) == 1)
wait_for_pause(mux)
vim.defer_fn = defer_fn
assert(rows(other_url)[1].status == "pending")
print(
  "PASS glr parallel terminals, manual reuse, partial retry, resumed exit detection, mux, focus, remote refs and ZZ retry"
)
