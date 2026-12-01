local config = vim.fn.getcwd()
local plugins = vim.env.NVIM_TEST_PLUGIN_DIR or vim.fn.stdpath("data") .. "/lazy"
vim.env.GIT_CONFIG_GLOBAL = "/dev/null"
vim.env.GIT_CONFIG_NOSYSTEM = "1"
local repo = vim.fn.tempname()
vim.fn.mkdir(repo, "p")
vim.opt.rtp:prepend(config)
for _, name in ipairs({ "vim-fugitive", "vim-flog", "gv.vim", "diffview.nvim" }) do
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
vim.cmd.DiffviewOpen("HEAD~..HEAD")
local view = assert(require("diffview.lib").get_current_view())
assert(vim.wait(2000, function()
  return view.panel.winid and vim.api.nvim_win_is_valid(view.panel.winid)
end))
vim.api.nvim_set_current_win(view.panel.winid)
assert(vim.bo.filetype == "DiffviewFiles")
assert(vim.fn.maparg(",rB", "n") == "", "Diffview should not map ,rB")
assert(git("rev-parse", "HEAD") == head)
print("PASS: Flog, Fugitive and GV invoke git rbmr directly; Diffview has no ,rB mapping")
