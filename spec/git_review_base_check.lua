local config = vim.fn.getcwd()
local plugins = vim.env.NVIM_TEST_PLUGIN_DIR or vim.fn.stdpath("data") .. "/lazy"
vim.env.GIT_CONFIG_GLOBAL = "/dev/null"
vim.env.GIT_CONFIG_NOSYSTEM = "1"
-- Diffview writes a log even when run directly with -u NONE.
vim.env.XDG_CACHE_HOME = vim.fn.tempname()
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
require("vimrc.plugins.gv").setup_review_base_label()
vim.cmd.runtime("plugin/diffview.lua")

local system = vim.system
local function git(...)
  local result = system({ "git", ... }, { cwd = repo, text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end

-- Simulate a caller that redirects git config outside the fixture.
local external_config = vim.fn.tempname()
vim.env.GIT_CONFIG = external_config
-- A child process inherits repository overrides even with an explicit cwd.
for name in git("rev-parse", "--local-env-vars"):gmatch("%S+") do
  vim.env[name] = nil
end
git("init", "-q")
git("config", "user.name", "Test")
git("config", "user.email", "test@example.invalid")
git("config", "commit.gpgsign", "false")
-- The short-lived history fixture needs no maintenance after each commit.
git("config", "maintenance.auto", "false")
assert(not vim.uv.fs_stat(external_config), "Git wrote to the caller's configuration")
assert(vim.fn.isdirectory(repo .. "/.git/objects") == 1, "Missing private Git object store")
vim.fn.writefile({ "sample" }, repo .. "/README")
git("add", "README")
git("commit", "-qm", "base")
-- Keep Git's no-newline note between the deletion and the first addition in the later GV patch.
vim.fn.writefile({ "updated" }, repo .. "/README", "b")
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

local function assert_no_jump(reason)
  local before = vim.api.nvim_win_get_cursor(0)
  local notify, warning = vim.notify, nil
  vim.notify = function(message)
    warning = message
  end
  vim.api.nvim_feedkeys(",rj", "xt", false)
  vim.notify = notify
  assert(warning and warning:find(reason, 1, true), "Expected review base warning: " .. reason)
  assert(vim.deep_equal(before, vim.api.nvim_win_get_cursor(0)))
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
assert_no_jump("Cannot resolve")
press()

open_file()
vim.cmd.Git()
assert_mappings("fugitive")
vim.cmd.lcd(config)
press()

open_file()
vim.cmd.GV()
assert_mappings("GV")
assert_no_jump("Cannot resolve")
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

local linked = repo .. "-linked source"
git("worktree", "add", "-q", "--detach", linked, head)
local function linked_git(...)
  return git("-C", linked, ...)
end

local function assert_jump(row, commit, subject, check_center)
  assert(vim.fn.maparg(",rj", "n", false, true).buffer == 1)
  local start = check_center and row - 1 or (row == 1 and 2 or 1)
  vim.api.nvim_win_set_cursor(0, { start, 0 })
  if check_center then
    vim.cmd("resize 9")
    vim.cmd("normal! zt")
  end
  local echo, message = vim.api.nvim_echo, nil
  vim.api.nvim_echo = function(chunks, ...)
    message = ""
    for _, chunk in ipairs(chunks) do
      message = message .. chunk[1]
    end
    return echo(chunks, ...)
  end
  vim.api.nvim_feedkeys(",rj", "xt", false)
  vim.api.nvim_echo = echo
  local short = linked_git("rev-parse", "--short", commit)
  local prefix = "worktree/review-base → " .. short
  if vim.fn.strdisplaywidth(prefix) > vim.v.echospace then
    prefix = short
  end
  assert(vim.fn.strdisplaywidth(message) <= vim.v.echospace, message)
  if #short > vim.v.echospace then
    assert(message == short:sub(1, vim.v.echospace - 1) .. "…", message)
  elseif vim.fn.strdisplaywidth(prefix .. " " .. subject) > vim.v.echospace then
    assert(vim.startswith(message, prefix .. " ") and vim.endswith(message, "…"), message)
    local shown = message:sub(#prefix + 2):gsub("…$", "")
    local count = vim.fn.strchars(shown, true)
    assert(count > 0 and shown == vim.fn.strcharpart(subject, 0, count, true), message)
    local longer = vim.fn.strcharpart(subject, 0, count + 1, true)
    assert(vim.fn.strdisplaywidth(prefix .. " " .. longer .. "…") > vim.v.echospace, message)
  else
    assert(message == prefix .. " " .. subject, message)
  end
  assert(vim.fn.line(".") == row, vim.bo.filetype .. " must jump to the review base")
  if check_center then
    assert(vim.fn.winline() == 5, vim.bo.filetype .. " did not center the target: " .. vim.fn.winline())
  end
  vim.api.nvim_feedkeys(vim.keycode("<C-o>"), "xt", false)
  assert(vim.fn.line(".") == start, vim.bo.filetype .. " must jump back")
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
assert_jump(graph_commit(base).line, base, "base")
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
local long_subject = ("長標題e" .. vim.fn.nr2char(0x0301)):rep(24) -- Include a combining accent.
linked_git("commit", "-qm", long_subject, "--allow-empty")
local next_head = linked_git("rev-parse", "HEAD")
for name, prompt in pairs(pinned) do
  assert(context:render({ prompt = name }) == prompt, name .. " must preserve the already rendered review scope")
  local next_prompt = assert(source_context():render({ prompt = name }))
  assert(next_prompt:find("`worktree/review-base..@`", 1, true), name .. " must keep the same symbolic range")
  assert(next_prompt:find(head .. ".." .. next_head, 1, true), name .. " must resolve fresh SHAs in a new context")
end
linked_git("update-ref", review_base, next_head)
assert_no_jump(linked_git("rev-parse", "--short", next_head))
local flog_ns = assert(vim.api.nvim_get_namespaces().vimrc_flog_review_base)
assert(#vim.api.nvim_buf_get_extmarks(0, flog_ns, 0, -1, {}) == 0, "Missing base must not label the last commit")
linked_git("update-ref", review_base, head)
assert_jump(graph_commit(head).line, head, "head")
vim.api.nvim_feedkeys("u", "xt", false)
assert_flog_label(head)
assert_jump(graph_commit(head).line, head, "head")
local function open_gv(cwd, args)
  vim.cmd.tabedit(vim.fn.fnameescape(cwd .. "/README"))
  vim.cmd.lcd(vim.fn.fnameescape(cwd))
  vim.cmd("GV" .. (args or ""))
  assert(vim.bo.filetype == "GV")
  return vim.api.nvim_get_current_buf()
end

local gv_ns = assert(vim.api.nvim_get_namespaces().vimrc_gv_review_base)
local function gv_marks()
  return vim.api.nvim_buf_get_extmarks(0, gv_ns, 0, -1, { details = true })
end
local function assert_gv_label(commit)
  local marks = gv_marks()
  assert(#marks == 1 and marks[1][4].virt_text[1][1] == " (worktree/review-base)", "GV must mark one review base")
  local row = marks[1][2]
  local line = vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1]
  local short = vim.fn["gv#sha"](line)
  assert(short ~= "" and commit:sub(1, #short) == short, "GV must label the worktree's base commit")
  return line
end

open_gv(repo)
assert_gv_label(head)
linked_git("update-ref", review_base, base)
local gv_buf = open_gv(linked)
local line = assert_gv_label(base)
assert_jump(gv_marks()[1][2] + 1, base, "base")
assert(line:find("refs/custom/visible", 1, true), "GV must preserve custom Git decorations")
assert(not line:find("review-fixture-hidden", 1, true), "GV must preserve Git decoration exclusions")

linked_git("update-ref", review_base, next_head)
assert_jump(1, next_head, long_subject)
assert(open_gv(linked) == gv_buf, "Expected GV to reuse the linked worktree buffer")
assert_gv_label(next_head)

open_gv(linked, " --name-status --abbrev=12")
assert_gv_label(next_head)
linked_git("update-ref", review_base, base)
open_gv(linked, " --max-count=1")
assert_no_jump(linked_git("rev-parse", "--short", base))
assert(#gv_marks() == 0, "GV must omit the label when the base is filtered out")

linked_git("update-ref", review_base, next_head)
git("config", "--fixed-value", "--unset-all", "log.excludeDecoration", review_base)
open_gv(linked, " --decorate=full")
local columns = vim.o.columns
vim.o.columns = 36
assert_jump(1, next_head, long_subject)
vim.o.columns = columns
assert(#gv_marks() == 0, "GV must not duplicate a native review base decoration")
assert(vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]:find("worktree/review-base", 1, true))

git("config", "--add", "log.excludeDecoration", review_base)
local guard_text = " --output-indicator-new=*"
local guard_path = "--output-indicator-fixture"
vim.fn.writefile({ guard_text }, linked .. "/" .. guard_path)
linked_git("add", "--", guard_path)
linked_git("commit", "-qm", "(worktree/review-base) label-like subject")
local misleading_base = linked_git("rev-parse", "HEAD")
linked_git("update-ref", review_base, misleading_base)
-- Include a patch line identical to the undecorated base header.
local patch_text = linked_git("show", "-s", "--date=short", "--format=%cd %h %s (%an)", misleading_base)
-- Mix a deletion and additions across a read boundary before the lookalike header.
vim.fn.writefile(vim.fn["repeat"]({ "padding" }, 600), linked .. "/README")
vim.fn.writefile({ patch_text, " " .. patch_text, "", "* " .. patch_text }, linked .. "/README", "a")
linked_git("commit", "-qam", "patch containing the base date and SHA")
vim.fn.writefile({ "edit next to the quoted graph row" }, linked .. "/README", "ab")
linked_git("commit", "-qam", "leave the quoted row in diff context")

local function jump_with_read_limits()
  local buf = vim.api.nvim_get_current_buf()
  local get_lines = vim.api.nvim_buf_get_lines
  local largest_read, last_row = 0, 0
  vim.api.nvim_buf_get_lines = function(target, start, ...)
    local lines = get_lines(target, start, ...)
    if target == buf or target == 0 then
      largest_read = math.max(largest_read, #lines)
      last_row = math.max(last_row, start + #lines)
    end
    return lines
  end
  local _, found = require("vimrc.plugins.gv").jump_to_review_base()
  vim.api.nvim_buf_get_lines = get_lines
  assert(largest_read > 0 and largest_read <= 512, "GV must read at most one chunk per call")
  return found, last_row
end

-- Keep the header-like context in the same hunk as the padding across the read boundary.
open_gv(linked, " --patch -U700")
assert(assert_gv_label(misleading_base):find("label-like subject", 1, true), "GV must label the commit header")
assert(vim.fn.search("\\V-updated", "nw") > 0, "Expected a deleted line in the patch")
local found = jump_with_read_limits()
assert(found == gv_marks()[1][2] + 1 and found > 512)
vim.api.nvim_win_set_cursor(0, { 1, 0 })
local patch_row = vim.fn.search("\\V+" .. patch_text, "nw")
assert_jump(gv_marks()[1][2] + 1, misleading_base, "(worktree/review-base) label-like subject")
assert(patch_row > 0 and gv_marks()[1][2] + 1 ~= patch_row, "GV must skip the lookalike patch line")
local context_row = vim.fn.search("\\V|  * " .. patch_text, "nw")
assert(context_row > 512 and context_row < found, "GV must skip lookalike context in the next chunk")

linked_git("update-ref", review_base, "HEAD")
assert(vim.api.nvim_buf_line_count(0) > 1024, "Expected more than two chunks of history")
local first, last_read = jump_with_read_limits()
assert(first == 1 and last_read <= 512, "GV must stop reading after finding the base in the first chunk")
linked_git("update-ref", review_base, misleading_base)

git("config", "diff.suppressBlankEmpty", "true")
open_gv(linked, " --patch")
assert(assert_gv_label(misleading_base):find("label-like subject", 1, true), "GV must keep blank context in the hunk")
context_row = vim.fn.search("\\V|  * " .. patch_text, "nw")
assert(context_row > 0 and gv_marks()[1][2] + 1 ~= context_row, "GV must skip lookalikes after suppressed blank lines")

open_gv(linked, " -- " .. guard_path)
assert_gv_label(misleading_base)
open_gv(linked, " --patch -S '" .. guard_text .. "' -- " .. guard_path)
assert_gv_label(misleading_base)
open_gv(linked, [[ --patch -S '--output-indicator-new=*' -- --output-indicator-fixture]])
assert_gv_label(misleading_base)

for _, indicator in ipairs({ "context", "new" }) do
  local review_base_module = require("vimrc.review_base")
  local resolve, lookups = review_base_module.resolve, 0
  review_base_module.resolve = function(...)
    lookups = lookups + 1
    return resolve(...)
  end
  local args = " --patch --output-indicator-" .. indicator .. "=*"
  local buf = open_gv(linked, args)
  vim.api.nvim_buf_set_extmark(buf, gv_ns, 0, 0, { virt_text = { { "old label" } } })
  assert(open_gv(linked, args) == buf, "Expected GV to reuse the custom indicator buffer")
  assert(#gv_marks() == 0, "GV must clear stale labels before an explicit jump")
  assert(lookups == 0, "Unannotatable GV buffers must not query the review base")
  assert(vim.fn.search("\\V| * " .. patch_text, "nw") > 0, "GV fixture must show the custom indicator lookalike")
  assert_no_jump(linked_git("rev-parse", "--short", misleading_base))
  review_base_module.resolve = resolve
  assert(lookups == 1, "An explicit jump must still resolve the base for the warning")
  assert(#gv_marks() == 0, "GV must avoid guessing when diff output indicators are customized")
end
open_gv(linked, " --patch --word-diff=porcelain")
assert(
  vim.tbl_contains(vim.api.nvim_buf_get_lines(0, 0, -1, false), "~"),
  "GV fixture must show a porcelain line break"
)
assert(#gv_marks() == 0, "GV must stop annotation if an active hunk uses an unrecognized format")

open_gv(linked, [[ '--format=%cd %h%d %s']])
assert(assert_gv_label(misleading_base):find("label-like subject", 1, true), "GV must support a subject-only format")

vim.cmd.tabedit(vim.fn.fnameescape(linked .. "/README"))
vim.cmd.lcd(vim.fn.fnameescape(linked))
vim.cmd("Flog -patch")
assert_flog_label(misleading_base)
assert(vim.fn.search("\\V+" .. patch_text, "nw") > 0, "Flog fixture must show the misleading patch line")

-- Extend the detached worktree's HEAD in one Git process. Only the first
-- commit needs an explicit parent. Keep the imported pack to avoid unpacking it.
local history = {}
for i = 1, 15 do
  local subject = "center " .. i .. "\n"
  history[i] = ("commit HEAD\ncommitter Test <test@example.invalid> now\ndata %d\n%s%s\n"):format(
    #subject,
    subject,
    i == 1 and "from HEAD^0\n" or ""
  )
end
local import_cmd = { "git", "-c", "fastimport.unpackLimit=1", "fast-import", "--quiet", "--date-format=now", "--done" }
local imported = system(import_cmd, {
  cwd = linked,
  stdin = table.concat(history) .. "done\n",
}):wait()
assert(imported.code == 0, imported.stderr)
local middle = linked_git("rev-parse", "HEAD~7")
linked_git("update-ref", review_base, middle)
open_gv(linked)
assert_gv_label(middle)
assert_jump(gv_marks()[1][2] + 1, middle, "center 8", true)

vim.cmd.tabedit(vim.fn.fnameescape(linked .. "/README"))
vim.cmd.lcd(vim.fn.fnameescape(linked))
vim.cmd("Flog -- --abbrev=12")
local graph_hash = linked_git("rev-parse", "--short=12", middle)
local target = vim.fn["flog#floggraph#commit#GetByHash"](graph_hash)
assert(target.hash == graph_hash)
local marks = vim.api.nvim_buf_get_extmarks(0, flog_ns, 0, -1, {})
assert(#marks == 1 and marks[1][2] + 1 == target.line, "Flog must label the 12-digit hash")
assert_jump(target.line, middle, "center 8", true)

git("config", "core.abbrev", "no")
vim.o.columns = 36
assert_jump(target.line, middle, "center 8")
open_gv(linked, " --abbrev=12")
assert_jump(gv_marks()[1][2] + 1, middle, "center 8")
vim.o.columns = columns

-- Fixed dates yield two sibling commits with the same 4282 prefix, author and subject.
local stale = vim.fn.tempname()
git("init", "-q", "--object-format=sha1", stale)
local tree = git("-C", stale, "write-tree")
local function fixture_commit(timestamp, ...)
  local date = timestamp .. " +0000"
  local result = system({ "git", "commit-tree", tree, "-m", "fixture", ... }, {
    cwd = stale,
    text = true,
    env = {
      GIT_AUTHOR_NAME = "Test",
      GIT_COMMITTER_NAME = "Test",
      GIT_AUTHOR_EMAIL = "test@example.invalid",
      GIT_COMMITTER_EMAIL = "test@example.invalid",
      GIT_AUTHOR_DATE = date,
      GIT_COMMITTER_DATE = date,
    },
  }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end
local parent = fixture_commit(1700000000)
local old = fixture_commit(1700000105, "-p", parent)
git("-C", stale, "update-ref", "HEAD", old)
git("-C", stale, "update-ref", review_base, old)
assert(git("-C", stale, "rev-parse", "--short=4", old) == "4282")
open_gv(stale, " --abbrev=4")
assert_gv_label(old)
local gv_win = vim.api.nvim_get_current_win()
vim.cmd.tabedit(vim.fn.fnameescape(stale .. "/README"))
vim.cmd.lcd(vim.fn.fnameescape(stale))
vim.cmd("Flog -- --abbrev=4")
assert(#vim.api.nvim_buf_get_extmarks(0, flog_ns, 0, -1, {}) == 1)

local new = fixture_commit(1700000234, "-p", parent)
assert(new ~= old and new:sub(1, 4) == "4282")
git("-C", stale, "update-ref", review_base, new)
local expected = git("-C", stale, "rev-parse", "--short", new)
local function assert_stale_graph(ns)
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  assert_no_jump(expected)
  assert(#vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) == 0, "Ambiguous SHA must not retain a label")
end
assert_stale_graph(flog_ns)
vim.api.nvim_set_current_win(gv_win)
assert_stale_graph(gv_ns)

-- A longer, unambiguous abbreviation with the same four-digit prefix is still the wrong commit.
open_gv(stale, " --abbrev=12")
assert(vim.fn.search(old:sub(1, 12), "nw") > 0, "Expected the other commit with the same prefix")
assert_stale_graph(gv_ns)

print("PASS: Review mappings, Flog and GV review base labels, DiffviewReview range and Sidekick prompts")
