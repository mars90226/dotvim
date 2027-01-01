local M = {}
local names = { codex = "Codex", claude = "Claude" }
local previous = {}
local watching = {}
-- Job IDs belong to this Neovim process and survive pauses in polling.
local direct_jobs = {}

local function warn(msg)
  vim.notify("glr: " .. msg, vim.log.levels.WARN)
end

local function decode(result)
  if result.code ~= 0 then
    error(vim.trim(result.stderr or "glr timed out"), 0)
  end
  return vim.json.decode(result.stdout)
end

local function helper(args, data)
  local cmd = vim.list_extend({ "glr" }, args)
  local result = vim.system(cmd, { text = true, stdin = data and vim.json.encode(data) }):wait(4000)
  return decode(result)
end

local function list(ctx)
  return helper({ "list", ctx.cwd, ctx.mr })
end

local function still_pending(ctx, id)
  local ok, rows = pcall(list, ctx)
  if not ok then
    return warn(rows)
  end
  for _, row in ipairs(rows) do
    if row.id == id and row.status == "pending" then
      return true
    end
  end
  warn("Review is no longer pending")
end

local function direct(session)
  return session.backend == "terminal" and not (session.parent or session.mux_backend or session.manual_input)
end

local function cancel(id)
  helper({ "cancel", id })
  direct_jobs[id] = nil
end

local function is_active(row)
  return row.status == "pending" or row.status == "running"
end

local function watch(ctx, id)
  -- Poll only while there are outstanding runs. Never focus a window from a completion.
  local key = ctx.cwd .. "\n" .. ctx.mr
  local item = { since = os.time() }
  if watching[key] then
    watching[key][id] = watching[key][id] or item
    return
  end
  local pending = { [id] = item }
  watching[key] = pending
  local function update(row, run)
    local job = direct_jobs[row.id]
    local elapsed = os.time() - run.since
    if not is_active(row) then
      direct_jobs[row.id] = nil
      pending[row.id] = nil
      vim.notify(("glr: %s review %s (%s)"):format(names[row.agent], row.status, row.head:sub(1, 8)))
    elseif job and vim.fn.jobwait({ job }, 0)[1] ~= -1 then
      pending[row.id] = nil
      local cancelled, err = pcall(cancel, row.id)
      warn(row.target .. " exited. " .. (cancelled and "Stopped tracking review." or tostring(err)))
    elseif elapsed >= 3600 then
      -- A detached mux or a long review may still finish. Leave the hook binding intact.
      pending[row.id] = nil
      warn(row.target .. ": polling paused. Open glr to resume or cancel tracking.")
    elseif row.status == "pending" and elapsed >= 15 and not run.warned then
      warn("No prompt acknowledgement from " .. row.target .. ". Check CLI input and hook trust, or cancel in glr.")
      run.warned = true
    end
  end

  local function poll()
    vim.system(
      { "glr", "list", ctx.cwd, ctx.mr },
      { text = true, timeout = 4000 },
      vim.schedule_wrap(function(res)
        local ok, rows = pcall(decode, res)
        if not ok then
          watching[key] = nil
          return warn(rows)
        end
        local running = 0
        for _, row in ipairs(rows) do
          local run = pending[row.id]
          if run then
            update(row, run)
            if pending[row.id] and row.status == "running" then
              running = running + 1
            end
          end
        end
        if next(pending) then
          -- Keep checking promptly until every tracked prompt has been acknowledged.
          vim.defer_fn(poll, running == vim.tbl_count(pending) and 5000 or 2000)
        else
          watching[key] = nil
        end
      end)
    )
  end
  vim.defer_fn(poll, 2000)
end

local function prompt(ctx, id)
  return table.concat({
    "[glr:" .. id .. "]",
    "請唯讀 review GitLab MR " .. ctx.mr .. "，不要修改檔案或發布留言。",
    ("本輪以固定範圍 `%s..%s` 為準。"):format(ctx.base, ctx.head),
    require("vimrc.plugins.sidekick").prompts.review_unique_instructions,
    "若目前 branch 對應的 MR 與指定 URL 不同，請先跟我確認。",
    "只有完成 review 才在報告最後獨立一行加上 [glr-done:"
      .. id
      .. "]。若需確認或無法完成，請勿加上此標記。",
  }, "\n\n")
end

local function agent_of(session)
  local tool = session.parent and session.parent.tool or session.tool
  return vim.fs.basename(tool.cmd[1])
end

-- Sidekick uses nvim_put even for submit(), which pastes CR as text in
-- bracketed-paste mode. Wait for its send queue before sending a real Enter.
local function send(ctx, session, text, id)
  assert(direct(session) and session.job and #session.send_queue == 0, "Terminal is not ready")
  local job = session.job
  session:send(text)
  local function submit(attempt)
    if session.job ~= job or not session:is_running() then
      return -- The watcher releases this job's registration.
    end
    if attempt > 100 then
      return warn("Check the Sidekick terminal. If delivery failed, cancel tracking in glr.")
    end
    if #session.send_queue > 0 then
      vim.defer_fn(function()
        submit(attempt + 1)
      end, 100)
      return
    end
    -- A user may have cancelled tracking while Sidekick was starting.
    if still_pending(ctx, id) and session.job == job and session:is_running() then
      vim.api.nvim_chan_send(job, "\r")
    end
  end
  vim.defer_fn(function()
    submit(1)
  end, 100)
end

-- Never paste into a reused composer until the user selects its terminal
-- and checks the input. Each terminal owns its prompt, even in a batch.
local function prepare(ctx, session, text, id, context)
  session:show()
  local buf, job = session.buf, session.job
  local function paste()
    if session.job ~= job or not session:is_running() or not vim.deep_equal(ctx, context()) then
      return warn("Session or review changed. Cancel this run in glr.")
    end
    if still_pending(ctx, id) then
      -- Herdr's attach job can outlive the foreground agent checked by show().
      if session.manual_input then
        local valid, reason = session.parent:validate()
        if not valid then
          return warn(
            "Herdr target unavailable: " .. tostring(reason) .. ". Cancel tracking in glr and reselect the agent."
          )
        end
      end
      vim.api.nvim_put(vim.split(text, "\n", { plain = true }), "c", false, true)
      vim.keymap.del("n", "glv", { buffer = buf })
      vim.cmd.startinsert()
    end
  end
  vim.keymap.set("n", "glv", paste, { buffer = buf, desc = "Paste pending review prompt" })
  vim.notify(
    "glr: "
      .. session.id
      .. " — check the agent and empty input, then glv in terminal-normal mode and Enter to submit."
  )
end

local function start(ctx, target, context)
  local sessions = require("sidekick.cli.session")
  local session = target.session
  if session then
    if sessions.attached()[session.id] ~= session or vim.uv.fs_realpath(session.cwd) ~= ctx.cwd then
      error("Session no longer attached to this worktree", 0)
    end
    -- The menu lists one MR, but a terminal is exclusive across the worktree.
    local active = helper({ "active", ctx.cwd, session.id })
    if active ~= vim.NIL and active.mr ~= ctx.mr then
      local message = ("%s is tracking %s review #%s for %s\nStop tracking it and prepare this review? The agent keeps running."):format(
        session.id,
        active.status,
        active.id:sub(1, 6),
        active.mr
      )
      if vim.fn.confirm(message, "&Yes\n&No", 2) ~= 1 then
        error("Kept the existing review", 0)
      end
      if sessions.attached()[session.id] ~= session or not vim.deep_equal(ctx, context()) then
        error("Session or review changed. Reopen glr.", 0)
      end
      cancel(active.id)
    end
  else
    -- Use a dedicated Sidekick terminal so the prompt never goes to a mux shell.
    session = sessions.new({
      backend = "terminal",
      tool = target.agent,
      cwd = ctx.cwd,
      id = ("glr-%s-%s-%d"):format(target.agent, vim.fn.getpid(), vim.uv.hrtime()),
    })
    sessions.attach(session)
    if not session:is_running() then
      error("Could not start " .. target.agent, 0)
    end
  end
  local id = helper({ "new" }, vim.tbl_extend("force", ctx, { agent = target.agent, target = session.id }))
  local ok, err = pcall(function()
    local text = prompt(ctx, id)
    assert(not text:find("[\r\027]"), "Invalid control character in review prompt")
    if target.session then
      prepare(ctx, session, text, id, context)
    else
      send(ctx, session, text, id)
    end
  end)
  if not ok then
    cancel(id)
    error(err)
  end
  if direct(session) then
    direct_jobs[id] = session.job
  end
  watch(ctx, id)
  return { session = session, agent = target.agent }
end

local function can_create_note(ctx, row)
  return row.status == "ready" and ctx.base == row.base and ctx.head == row.head
end

local function result(ctx, row, context)
  local text = helper({ "get", row.id })
  if not can_create_note(ctx, row) then
    vim.cmd.new()
    vim.bo.buftype, vim.bo.bufhidden, vim.bo.swapfile = "nofile", "wipe", false
    vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(text, "\n", { plain = true }))
    vim.bo.filetype, vim.bo.modifiable = "markdown", false
    return
  end
  local gitlab = require("gitlab")
  local comment = require("gitlab.actions.comment")
  if comment.comment_popup and vim.api.nvim_win_is_valid(comment.comment_popup.winid or -1) then
    return warn("Close the current comment first")
  end
  if not gitlab.state.go_server_running or not gitlab.state.initialized then
    return warn("Open the GitLab reviewer with glS first")
  end
  gitlab.create_note()
  local editor = comment.comment_popup
  local server_session = gitlab.state.session
  vim.api.nvim_buf_set_lines(
    editor.bufnr,
    0,
    -1,
    false,
    vim.split(names[row.agent] .. " review:\n\n" .. text, "\n", { plain = true })
  )
  -- A glu or MR switch can happen while the note is open. Both fields accept ZZ.
  local checking
  local draft = comment.draft_popup
  local function valid()
    return comment.comment_popup == editor
      and comment.draft_popup == draft
      and vim.api.nvim_win_is_valid(editor.winid or -1)
      and vim.api.nvim_win_is_valid(draft.winid or -1)
      and gitlab.state.session == server_session
      and gitlab.state.go_server_running
      and vim.deep_equal(ctx, context())
  end
  local key = gitlab.state.settings.keymaps.popup.perform_action
  for _, popup in ipairs({ editor, comment.draft_popup }) do
    local map = vim.api.nvim_buf_call(popup.bufnr, function()
      return vim.fn.maparg(key, "n", false, true)
    end)
    vim.keymap.set("n", key, function()
      if checking then
        return
      end
      if not valid() then
        return warn("MR or review range changed. Note kept open.")
      end
      local tick = vim.api.nvim_buf_get_changedtick
      local editor_tick, draft_tick = tick(editor.bufnr), tick(draft.bufnr)
      -- Ignore late responses, including after a timed-out request was retried.
      local request = {}
      checking = request
      local function failed()
        if checking == request then
          checking = nil
          warn("Could not verify the remote MR. Note kept open.")
        end
      end
      vim.defer_fn(failed, 15000)
      require("gitlab.client").send_request(gitlab.state.dependencies.info.endpoint, "GET", nil, function(response)
        if checking ~= request then
          return
        end
        checking = nil
        if
          not valid()
          or vim.api.nvim_get_current_win() ~= popup.winid
          or tick(editor.bufnr) ~= editor_tick
          or tick(draft.bufnr) ~= draft_tick
        then
          return warn("Review or note changed while checking. Submit again.")
        end
        local info = response.info
        local refs = type(info) == "table" and info.diff_refs
        if
          type(refs) ~= "table"
          or info.web_url ~= ctx.mr
          or refs.head_sha ~= ctx.head
          or refs.base_sha ~= ctx.base
        then
          return warn("Remote MR changed or missing. Note kept open. Run glu.")
        end
        map.callback()
      end, failed)
    end, { buffer = popup.bufnr, desc = map.desc, nowait = true })
  end
end

local function menu(context)
  local ctx = context()
  if not ctx then
    return warn("Open with glab_review and finish glu before reviewing")
  end
  local sessions = require("sidekick.cli.session")
  sessions.setup()
  local items = {}
  local function add(label, action)
    table.insert(items, { label = label, action = action })
  end
  local key = ctx.cwd .. "\n" .. ctx.mr
  local function run(label, targets)
    add(label, function()
      local selected, started = {}, false
      for _, target in ipairs(targets) do
        local ok, item = pcall(start, ctx, target, context)
        if ok then
          started = true
          table.insert(selected, item)
        else
          table.insert(selected, target)
          warn((target.session and target.session.id or target.agent) .. ": " .. tostring(item))
        end
      end
      if started then
        previous[key] = selected
      end
    end)
  end
  local rows = list(ctx)
  local function entry(row)
    local label = ("%s  %s  %s..%s  #%s  %s"):format(
      names[row.agent],
      row.status,
      row.base:sub(1, 7),
      row.head:sub(1, 7),
      row.id:sub(1, 6),
      row.target
    )
    -- The hook may have finished while polling was paused.
    if not is_active(row) then
      direct_jobs[row.id] = nil
    end
    if row.status == "ready" or row.status == "attention" then
      local note = can_create_note(ctx, row)
      add((note and "Note: " or "View only: ") .. label, function()
        result(ctx, row, context)
      end)
    elseif is_active(row) then
      watch(ctx, row.id)
      add(label, function()
        if vim.fn.confirm("Stop tracking this review? The agent keeps running.", "&Yes\n&No", 2) == 1 then
          cancel(row.id)
        end
      end)
    else
      add(label, function()
        vim.notify(label)
      end)
    end
  end
  for _, row in ipairs(rows) do
    if can_create_note(ctx, row) then
      entry(row)
    end
  end
  if previous[key] then
    run("Rerun previous reviews", previous[key])
  end
  local attached = {}
  for _, session in pairs(sessions.attached()) do
    local agent = agent_of(session)
    if names[agent] and session.backend == "terminal" and vim.uv.fs_realpath(session.cwd) == ctx.cwd then
      local target = { agent = agent, session = session }
      run("Review in " .. session.id .. " (manual paste)", { target })
      if direct(session) then
        table.insert(attached, target)
      end
    end
  end
  if #attached > 1 then
    run("Review in all attached direct Codex / Claude terminals (manual paste)", attached)
  end
  local codex, claude = { agent = "codex" }, { agent = "claude" }
  run("New Codex + Claude", { codex, claude })
  run("New Codex", { codex })
  run("New Claude", { claude })
  for _, row in ipairs(rows) do
    if not can_create_note(ctx, row) then
      entry(row)
    end
  end
  vim.ui.select(items, {
    prompt = "GitLab review " .. ctx.head:sub(1, 8),
    format_item = function(item)
      return item.label
    end,
  }, function(item)
    if not item then
      return
    end
    if not vim.deep_equal(ctx, context()) then
      return warn("Review changed. Reopen glr.")
    end
    local ok, err = pcall(item.action)
    if not ok then
      warn(tostring(err))
    end
  end)
end

function M.open(context)
  if vim.fn.executable("glr") == 0 then
    return warn("Install dotbashrc bin/glr first")
  end
  local ok, err = pcall(menu, context)
  if not ok then
    warn(tostring(err))
  end
end

return M
