local config = vim.fn.getcwd()
local plugins = vim.env.NVIM_TEST_PLUGIN_DIR or vim.fn.stdpath("data") .. "/lazy"
vim.env.GIT_CONFIG_GLOBAL = "/dev/null"
vim.env.GIT_CONFIG_NOSYSTEM = "1"
local repo = vim.fn.tempname()
vim.fn.mkdir(repo, "p")
vim.opt.rtp:prepend(config)
for _, name in ipairs({ "vim-fugitive", "vim-flog", "gv.vim", "diffview.nvim", "sidekick.nvim" }) do
  vim.opt.rtp:prepend(plugins .. "/" .. name)
end
vim.opt.rtp:append(config .. "/after")
vim.g.mapleader = ","
vim.cmd("filetype plugin on")
vim.cmd.runtime("plugin/fugitive.vim")
vim.cmd.runtime("plugin/flog.vim")
vim.cmd.runtime("plugin/gv.vim")
vim.cmd.runtime("plugin/diffview.lua")

local system = vim.system
local function git(...)
  local result = system({ "git", ... }, { cwd = repo, text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end

git("init", "-q")
git("config", "user.name", "Test")
git("config", "user.email", "test@example.invalid")
git("config", "commit.gpgsign", "false")
vim.fn.writefile({ "sample" }, repo .. "/README")
git("add", "README")
git("commit", "-qm", "base")
vim.fn.writefile({ "updated" }, repo .. "/README")
git("commit", "-qam", "head")
local head = git("rev-parse", "HEAD")
local calls = repo .. "/.git/rbmr-test-calls"
git("config", "alias.rbmr", [[!f() { test "$#" -eq 0 && printf 'called\n' >> .git/rbmr-test-calls; }; f]])
local count = 0
local function press()
  vim.api.nvim_feedkeys(",rB", "xt", false)
  count = count + 1
  assert(
    vim.wait(1000, function()
      return vim.fn.filereadable(calls) == 1 and #vim.fn.readfile(calls) == count
    end),
    "Mapping did not run git rbmr without arguments in the originating repository"
  )
end

local function assert_mappings(filetype)
  assert(vim.bo.filetype == filetype, "Expected " .. filetype .. " buffer, got " .. vim.bo.filetype)
  assert(vim.fn.maparg(",rb", "n") ~= "", "Manual review base mapping disappeared")
  local mapping = vim.fn.maparg(",rB", "n", false, true)
  assert(mapping.buffer == 1 and mapping.rhs == "<Cmd>Git rbmr<CR>", "Expected a direct buffer-local Git mapping")
end

local function open_file()
  vim.cmd.tabedit(repo .. "/README")
  vim.cmd.lcd(repo)
end

local flog_spec = assert(vim.iter(require("plug.plugins.git")):find(function(plugin)
  return plugin[1] == "rbong/vim-flog"
end))
flog_spec.config()

open_file()
vim.cmd.Flog()
assert_mappings("floggraph")
press()

open_file()
vim.cmd.Git()
assert_mappings("fugitive")
vim.cmd.lcd(config)
press()

open_file()
vim.cmd.GV()
assert_mappings("GV")
vim.cmd.lcd(config)
press()

open_file()
local review_base = "refs/worktree/review-base"
local base = git("rev-parse", "HEAD~")
git("update-ref", "refs/heads/tmp-review-base", head)
git("update-ref", review_base, base)
vim.g.left_sidebar_width = 36
local diffview_spec = assert(vim.iter(require("plug.plugins.git")):find(function(plugin)
  return plugin[1] == "dlyongemallo/diffview.nvim"
end))
diffview_spec.config()
vim.cmd.DiffviewReview()
local view = assert(require("diffview.lib").get_current_view())
assert(view.left.commit == base and view.right.commit == head, "DiffviewReview must use the worktree review base")

assert(vim.wait(2000, function()
  return view.panel.winid and vim.api.nvim_win_is_valid(view.panel.winid)
end))
vim.api.nvim_set_current_win(view.panel.winid)
assert(vim.bo.filetype == "DiffviewFiles")
assert(vim.fn.maparg(",rB", "n") == "", "Diffview should not map ,rB")
assert(git("rev-parse", "HEAD") == head)

local sidekick_spec = assert(vim.iter(require("plug.plugins.ai")):find(function(plugin)
  return plugin[1] == "mars90226/sidekick.nvim"
end))
local sidekick_cli = require("sidekick.config").cli
sidekick_cli.context = sidekick_spec.opts.cli.context
sidekick_cli.prompts = sidekick_spec.opts.cli.prompts

local linked = repo .. "-linked {source}"
git("worktree", "add", "-q", "--detach", linked, head)
local function linked_git(...)
  return git("-C", linked, ...)
end
local subdir = linked .. "/nested"
vim.fn.mkdir(subdir, "p")
vim.cmd.tabnew()
vim.cmd.tabonly()
vim.cmd.lcd(vim.fn.fnameescape(subdir))
local source_context = require("sidekick.cli.context").get

assert(not source_context():render({ prompt = "review_unique" }), "Missing base must suppress review prompt")
linked_git("update-ref", review_base, base)
git("update-ref", review_base, head)
git("tag", "review-fixture-tag", base)
git("tag", "review-fixture-hidden", base)
git("update-ref", "refs/custom/visible", base)
git("config", "log.initialDecorationSet", "all")
git("config", "--add", "log.excludeDecoration", "refs/tags/review-fixture-hidden")
git("config", "--add", "log.excludeDecoration", review_base)
vim.cmd.Flog()
local function graph_commit(commit)
  local abbreviated = linked_git("rev-parse", "--short", commit)
  return vim.fn["flog#floggraph#commit#GetByHash"](abbreviated)
end
local function assert_flog_label(commit)
  local ns = assert(vim.api.nvim_get_namespaces().vimrc_flog_review_base)
  local marks = vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })
  assert(#marks == 1 and marks[1][2] == graph_commit(commit).line - 1, "Flog must label the current worktree base")
  assert(marks[1][4].virt_text[1][1] == " (worktree/review-base)")
end
assert_flog_label(base)
local base_refs = graph_commit(base).refs
assert(base_refs:find("review-fixture-tag", 1, true), "Flog must continue to show tags")
assert(base_refs:find("refs/custom/visible", 1, true), "Flog must preserve custom Git decorations")
assert(not base_refs:find("review-fixture-hidden", 1, true), "Flog must preserve Git decoration exclusions")
assert(graph_commit(head).refs:find("HEAD", 1, true), "Flog must continue to show HEAD")
vim.cmd("silent tabonly")
vim.cmd.lcd(vim.fn.fnameescape(subdir))
local context = source_context()
local pinned = {}
for _, name in ipairs({ "review_from_base", "review_unique", "rebase_from_base" }) do
  local prompt = assert(context:render({ prompt = name }))
  assert(prompt:find("`worktree/review-base..@`", 1, true), name .. " must describe the symbolic review range")
  assert(prompt:find(base .. ".." .. head, 1, true), name .. " must include the fixed linked worktree range")
  assert(not prompt:find(linked, 1, true), name .. " must omit the checkout path")
  pinned[name] = prompt
end
linked_git("update-ref", review_base, head)
linked_git("commit", "-qm", "new head", "--allow-empty")
local next_head = linked_git("rev-parse", "HEAD")
for name, prompt in pairs(pinned) do
  assert(context:render({ prompt = name }) == prompt, name .. " must preserve the already rendered review scope")
  local next_prompt = assert(source_context():render({ prompt = name }))
  assert(next_prompt:find("`worktree/review-base..@`", 1, true), name .. " must keep the same symbolic range")
  assert(next_prompt:find(head .. ".." .. next_head, 1, true), name .. " must resolve fresh SHAs in a new context")
end
vim.api.nvim_feedkeys("u", "xt", false)
assert_flog_label(head)
print("PASS: Review mappings, Flog review base label, DiffviewReview range and Sidekick prompts")
