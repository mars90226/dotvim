local config = vim.fn.getcwd()
local plugins = vim.env.NVIM_TEST_PLUGIN_DIR or vim.fn.stdpath("data") .. "/lazy"
vim.opt.rtp:prepend(config)
for _, name in ipairs({
  "vim-fugitive",
  "vim-flog",
  "gitlab.nvim",
  "plenary.nvim",
  "nui.nvim",
  "diffview.nvim",
  "nvim-web-devicons",
}) do
  vim.opt.rtp:prepend(plugins .. "/" .. name)
end
vim.cmd("filetype plugin on")
vim.cmd.runtime("plugin/fugitive.vim")
vim.cmd.runtime("plugin/flog.vim")
require("gitlab.server").build = function() end
require("gitlab.health").check = function()
  return true
end
local gitlab = require("gitlab")
local reloads = 0
local reviewer = require("gitlab.reviewer")
local tab = vim.api.nvim_get_current_tabpage()
reviewer.tabid = tab
local view = {
  set_revs = function(self, range)
    assert(self == reviewer.diffview)
    local revision = gitlab.state.MR_REVISIONS[1]
    assert(range == revision.base_commit_sha .. ".." .. revision.head_commit_sha)
    local refs = gitlab.state.INFO.diff_refs
    assert(range == refs.base_sha .. ".." .. refs.head_sha)
    reloads = reloads + 1
  end,
}
reviewer.diffview = view
require("vimrc.plugins.gitlab").setup()
require("core.terminal").setup_autocmd()
assert(vim.fn.maparg("glU", "n", false, true).desc == "Copy MR url")
local home = vim.fn.tempname()
local repo = home .. "/test repo"
vim.fn.mkdir(repo, "p")
vim.env.HOME = home
vim.env.GIT_CONFIG_GLOBAL = "/dev/null"
vim.env.GIT_CONFIG_NOSYSTEM = "1"
vim.env.GLAB_REVIEW_CWD = repo
vim.env.GLAB_REVIEW_IID = "42"
vim.env.GLAB_REVIEW_REMOTE = "upstream"
gitlab.state.INFO = { id = 123, iid = 42, web_url = "https://example.invalid/test/-/merge_requests/42" }
vim.fn.writefile(
  vim.split(
    [=[
glab_review_update() {
  [[ "$PWD" == "$GLAB_REVIEW_CWD" && "$1" == https://example.invalid/test/-/merge_requests/42 && "$2" == upstream ]] || return 2
  read -r -p "Continue? " answer
  [[ "$answer" != n ]] || return 1
  git -c user.name=test -c user.email=test@example.invalid -c maintenance.auto=false commit -q --allow-empty -m "updated-$answer" || return 1
  [[ "$answer" != partial* ]] || return 1
  if [[ "$answer" == notices ]]; then
    echo 'Saved the previous MR branch tip in review-backup/mr-42-123.' >&2
    echo 'Review checkout is ready, but could not set upstream to upstream/topic.' >&2
    echo 'Warning: gitlab.nvim inline comments may fail. Run git tracking --fix or use :split | terminal git tracking --fix in Neovim.' >&2
  fi
  git update-ref refs/worktree/review-base HEAD^
}
]=],
    "\n"
  ),
  home .. "/.bash_aliases"
)
local function git(...)
  local result = vim.system({ "git", ... }, { cwd = repo }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end
git("init", "-q")
git(
  "-c",
  "user.name=test",
  "-c",
  "user.email=test@example.invalid",
  "-c",
  "maintenance.auto=false",
  "commit",
  "--allow-empty",
  "-qm",
  "initial"
)
local mismatch, pending
local requests = 0
require("gitlab.client").send_request = function(endpoint, method, _, success, failure)
  assert(method == "GET")
  requests = requests + 1
  local base, head = git("rev-parse", "refs/worktree/review-base", "HEAD"):match("^(%x+)\n(%x+)$")
  assert(base and head, "Expected review-base and HEAD from git rev-parse")
  if endpoint == gitlab.state.dependencies.info.endpoint then
    local info = vim.deepcopy(gitlab.state.INFO)
    if mismatch == "identity" then
      info.id = 456
    end
    info.diff_refs = { base_sha = mismatch == "base" and head or base, head_sha = mismatch == "head" and base or head }
    local function respond()
      success({ info = info })
    end
    if mismatch == "defer-info" then
      pending = respond
    else
      vim.schedule(respond)
    end
  else
    assert(endpoint == gitlab.state.dependencies.revisions.endpoint)
    local function respond()
      if mismatch == "error" then
        return failure({ message = "Cannot refresh revisions", error = "unavailable" })
      end
      success({ Revisions = { { base_commit_sha = base, head_commit_sha = mismatch == "revision" and base or head } } })
    end
    if mismatch == "defer" then
      pending = respond
    else
      vim.schedule(respond)
    end
  end
end
vim.cmd.cd(repo)
vim.cmd.edit("README")
vim.cmd.Flog()
local graph = vim.api.nvim_get_current_buf()
local graphwin = vim.api.nvim_get_current_win()
local function press()
  vim.api.nvim_feedkeys("glu", "xt", false)
end
local warnings = {}
vim.notify = function(msg)
  table.insert(warnings, msg)
end
vim.cmd.new()
vim.api.nvim_set_current_line("unsaved")
press()
assert(warnings[1]:find("Save modified"))
vim.cmd("bwipeout!")
vim.api.nvim_set_current_win(graphwin)
package.loaded["sidekick.cli.session"] = {
  attached = function()
    return { agent = true }
  end,
}
vim.fn.confirm = function()
  return 2
end
press()
assert(vim.api.nvim_get_current_buf() == graph)
vim.fn.confirm = function()
  return 1
end
local function update(answer, switch_to, while_waiting)
  if vim.api.nvim_get_current_buf() == graph then
    vim.cmd.new()
  end
  vim.cmd.lcd(home)
  local before = vim.api.nvim_get_current_win()
  press()
  local buf = vim.api.nvim_get_current_buf()
  assert(vim.bo[buf].buftype == "terminal", vim.inspect(warnings))
  local job = vim.b[buf].terminal_job_id
  assert(vim.wait(3000, function()
    return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false)):find("Continue?", 1, true)
  end))
  if while_waiting then
    while_waiting()
  end
  if switch_to then
    vim.api.nvim_set_current_win(switch_to)
  end
  vim.fn.chansend(job, answer .. "\n")
  return buf, before
end
local function wait_for(predicate)
  assert(vim.wait(3000, predicate), vim.inspect(warnings))
end
local function graph_has(answer)
  return table.concat(vim.api.nvim_buf_get_lines(graph, 0, -1, false)):find("updated-" .. answer, 1, true)
end
local failed = update("n")
assert(
  vim.wait(3000, function()
    return #warnings == 2
  end),
  vim.inspect(warnings)
)
assert(reloads == 0 and vim.api.nvim_buf_is_valid(failed))
vim.cmd("bwipeout!")
vim.api.nvim_set_current_win(graphwin)
local function check_partial(answer, expected_reloads)
  local failed_buf = update(answer)
  wait_for(function()
    return graph_has(answer)
  end)
  assert(warnings[#warnings]:find("HEAD changed") and vim.api.nvim_buf_is_valid(failed_buf))
  assert(reloads == expected_reloads)
  vim.cmd("bwipeout!")
  vim.api.nvim_set_current_win(graphwin)
end
check_partial("partial-missing-base", 0)
local success, before = update("y")
assert(
  vim.wait(3000, function()
    return reloads == 1
  end),
  vim.inspect(warnings)
)
assert(not vim.api.nvim_buf_is_valid(success))
assert(vim.api.nvim_get_current_win() == before, "Update split should close and restore the original window")
assert(graph_has("y"))
update("y", graphwin)
assert(vim.wait(3000, function()
  return reloads == 2
end))
assert(vim.api.nvim_get_current_win() == graphwin, "Background completion should not take focus")
update("notices")
wait_for(function()
  return reloads == 3
end)
local messages = table.concat(warnings, "\n")
assert(messages:find("review-backup/mr-42-123", 1, true) and messages:find("could not set upstream"))
assert(messages:find("git tracking --fix", 1, true))

check_partial("partial-stale-base", 3)

local last_revisions = gitlab.state.MR_REVISIONS
local last_info = vim.deepcopy(gitlab.state.INFO)
for _, kind in ipairs({ "base", "head", "revision", "error", "identity" }) do
  mismatch = kind
  local count = #warnings
  update(kind)
  wait_for(function()
    return #warnings > count
  end)
  assert(warnings[#warnings]:find("Run glu again") and reloads == 3)
  assert(gitlab.state.MR_REVISIONS == last_revisions)
  assert(vim.deep_equal(gitlab.state.INFO, last_info), "Rejected refresh changed INFO: " .. kind)
end

local info = gitlab.state.INFO
local count = requests
update("switched", nil, function()
  gitlab.state.INFO = { iid = 43, web_url = "other" }
end)
wait_for(function()
  return graph_has("switched")
end)
gitlab.state.INFO = info
update("closed", nil, function()
  reviewer.tabid = nil
end)
wait_for(function()
  return graph_has("closed")
end)
assert(requests == count and reloads == 3)
local closed_head = git("rev-parse", "HEAD")
local closed_win = vim.api.nvim_get_current_win()
press()
assert(warnings[#warnings]:find("glS"), "A closed reviewer must block checkout")
assert(vim.api.nvim_get_current_win() == closed_win and git("rev-parse", "HEAD") == closed_head)
reviewer.tabid = tab

local function deferred_update(kind, answer)
  mismatch, pending = kind, nil
  update(answer)
  wait_for(function()
    return pending ~= nil
  end)
  return pending
end

local late_info = deferred_update("defer-info", "late-info")
assert(requests == count + 1)
reviewer.diffview = {}
late_info()
assert(requests == count + 1, "Stale INFO response requested revisions")
assert(reloads == 3 and gitlab.state.MR_REVISIONS == last_revisions)
assert(vim.deep_equal(gitlab.state.INFO, last_info))
reviewer.diffview = view

local late_revisions = deferred_update("defer", "late")
reviewer.diffview = {}
assert(vim.deep_equal(gitlab.state.INFO, last_info), "INFO changed before revisions arrived")
late_revisions()
assert(reloads == 3 and gitlab.state.MR_REVISIONS == last_revisions)
assert(vim.deep_equal(gitlab.state.INFO, last_info))
reviewer.diffview = view
local concurrent_edit = deferred_update("defer", "concurrent-edit")
gitlab.state.INFO.title = "Edited while refreshing"
concurrent_edit()
assert(gitlab.state.INFO.title == "Edited while refreshing")
assert(reloads == 3 and gitlab.state.MR_REVISIONS == last_revisions)

local first = deferred_update("defer-info", "first")
local second = deferred_update("defer-info", "second")
local before_stale = requests
local current_info = vim.deepcopy(gitlab.state.INFO)
first()
assert(requests == before_stale, "Superseded INFO requested revisions in the same reviewer")
assert(vim.deep_equal(gitlab.state.INFO, current_info) and gitlab.state.MR_REVISIONS == last_revisions)
second()
wait_for(function()
  return reloads == 4
end)
assert(gitlab.state.INFO.diff_refs.head_sha == git("rev-parse", "HEAD"))
print("PASS: glu checks MR revisions, preserves notices, refreshes partial updates and respects reviewer changes")
