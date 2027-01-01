-- Exercise the installed pickers in Neovim terminals without an external tmux session.
local api = vim.api
local plugins = vim.env.NVIM_TEST_PLUGIN_DIR or vim.fn.stdpath("data") .. "/lazy"
vim.opt.runtimepath:prepend(vim.fn.getcwd())
for _, name in ipairs({ "fzf.vim", "fzf", "fzf-lua", "nvim-web-devicons" }) do
  vim.opt.runtimepath:prepend(plugins .. "/" .. name)
end
vim.env.TMUX, vim.env.ZELLIJ, vim.env.FZF_DEFAULT_OPTS = nil, nil, ""
vim.o.columns, vim.o.lines = 160, 45
vim.cmd("runtime plugin/fzf.vim")
vim.g.fzf_layout = { window = { width = 0.95, height = 0.95 } }
vim.g.misc_fzf_action = vim.empty_dict()
require("vimrc.plugins.fzf").setup_mapping()
local fzf_lua = require("vimrc.plugins.fzf_lua")
fzf_lua.setup_config()
fzf_lua.setup_mapping()

local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/folder", "p")
vim.cmd.cd(root)
local file = "folder/test name.txt"
vim.fn.writefile({ "hidden" }, "folder/.directoryMarker")
local origin = api.nvim_get_current_buf()

local function visible(text)
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    if buf ~= origin and table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n"):find(text, 1, true) then
      return true
    end
  end
  return false
end

local function complete(keys, preview, expected, prefix)
  -- Finish the previous picker's queued return to insert mode.
  vim.fn.feedkeys(vim.keycode("<Esc>"), "nx")
  api.nvim_set_current_line(prefix or "")
  vim.fn.feedkeys(vim.keycode("A" .. keys), "xt")
  assert(
    vim.wait(3000, function()
      return visible(preview)
    end),
    keys .. " missing preview " .. preview
  )
  api.nvim_chan_send(vim.b.terminal_job_id, "\r")
  assert(
    vim.wait(2000, function()
      return api.nvim_get_current_buf() == origin and api.nvim_get_current_line() == expected
    end),
    keys .. " failed to insert " .. expected
  )
end

complete("<C-X><C-D>", ".directoryMarker", "folder/")
complete("<C-Z><C-D>", ".directoryMarker", "folder/")
vim.fn.writefile({ "dashMarker" }, "-")
-- Some fd versions keep the ./ prefix for names starting with a dash.
local dash = vim.fn.systemlist({ "fd", "-t", "f", "--strip-cwd-prefix" })[1]
assert(dash == "-" or dash == "./-")
complete("<C-X><C-F>", "dashMarker", dash)
assert(vim.uv.fs_rename("-", ".dash"))
vim.fn.writefile({ "previewMarker" }, file .. ":5")
complete("<C-X><C-F>", "previewMarker", file .. ":5")
assert(vim.uv.fs_rename(file .. ":5", file))
complete("<C-Z><C-F>", "previewMarker", file)
local home = vim.env.HOME
vim.env.HOME = root
complete("<C-X><C-F>", "previewMarker", "~/" .. file, "~/folder/")
complete("<C-X><C-F>", "previewMarker", "$HOME/" .. file, "$HOME/folder/")
complete("<C-X><C-D>", ".directoryMarker", "$HOME/folder/", "$HOME/")
vim.env.HOME = home
vim.env.FZF_TEST_ROOT = root
complete("<C-X><C-F>", "previewMarker", "$FZF_TEST_ROOT/" .. file, "$FZF_TEST_ROOT/folder/tes")

-- A literal directory returned by fd must not be expanded as a typed prefix.
vim.fn.mkdir(".literal/$HOME", "p")
vim.cmd.cd(".literal")
vim.fn.writefile({ "literalHomeMarker" }, "$HOME/example.txt")
complete("<C-X><C-F>", "literalHomeMarker", "$HOME/example.txt")

-- Without a trailing slash, an unset variable can itself name a directory.
vim.env.FZF_TEST_UNSET = nil
vim.fn.mkdir("$FZF_TEST_UNSET/subdir", "p")
vim.fn.writefile({ "unsetFileMarker" }, "$FZF_TEST_UNSET/example.txt")
vim.fn.writefile({ "hidden" }, "$FZF_TEST_UNSET/subdir/.unsetDirMarker")
complete("<C-X><C-F>", "unsetFileMarker", "$FZF_TEST_UNSET/example.txt", "$FZF_TEST_UNSET")
complete("<C-X><C-D>", ".unsetDirMarker", "$FZF_TEST_UNSET/subdir/", "$FZF_TEST_UNSET")
vim.cmd.cd(root)

local function git(...)
  local result = vim.system({ "git", ... }):wait()
  assert(result.code == 0, result.stderr)
end

vim.env.GIT_DIR, vim.env.GIT_WORK_TREE, vim.env.GIT_INDEX_FILE = nil, nil, nil
git("init", "-q")
git("config", "status.renames", "true")
git("config", "core.hooksPath", "/dev/null")
vim.fn.writefile({ "stagedRenameMarker" }, "oldstale.txt")
git("add", "oldstale.txt")
git("-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "--no-gpg-sign", "-qm", "fixture")
git("mv", "oldstale.txt", "moved.txt")
vim.fn.writefile({ "renameMarker" }, "oldghost.txt")
git("add", "--", file, "oldghost.txt")
assert(vim.uv.fs_rename("oldghost.txt", "renamed.txt"))
git("add", "-N", "renamed.txt")
vim.fn.writefile({ "literalMarker" }, "item[1].txt")
vim.fn.writefile({ "neighborMarker" }, "item1.txt")
git("--literal-pathspecs", "add", "--", "item[1].txt", "item1.txt")
vim.fn.writefile({ "workingLiteral" }, "item[1].txt")
vim.fn.writefile({ "workingNeighbor" }, "item1.txt")
-- Only the neighbor is tracked, so a glob match in ls-files would hide the preview.
vim.fn.writefile({ "untrackedLiteral" }, "other[1].txt")
vim.fn.writefile({ "trackedNeighbor" }, "other1.txt")
git("add", "--", "other1.txt")
vim.fn.writefile({ "workingMarker" }, file)
vim.fn.writefile({ "untrackedMarker" }, "new file.txt")
vim.fn.writefile({ "unsupported" }, "broken\npath.txt")
vim.fn.writefile({ "unsupported" }, "crfile\r")
assert(vim.uv.fs_rename(".dash", "-"))
assert(vim.uv.fs_symlink("missingTarget", "dangling"))
vim.cmd.cd("folder")

-- Inspect the Git preview in a terminal before cancelling the picker.
vim.g.fzf_tmux_layout = vim.g.fzf_layout
local function git_preview(query, markers, ...)
  vim.env.FZF_DEFAULT_OPTS = "--query=" .. query
  vim.fn["vimrc#fzf#git#diff_files_in_commandline"]()
  assert(
    vim.wait(3000, function()
      return vim.iter(markers):all(visible)
    end),
    "missing Git preview for " .. query
  )
  for _, excluded in ipairs({ ... }) do
    assert(not visible(excluded), "unexpected " .. excluded .. " in Git preview for " .. query)
  end
  -- Ctrl-C cancels immediately. A lone Esc makes fzf wait for a possible key sequence.
  api.nvim_chan_send(vim.b.terminal_job_id, "\003")
  assert(vim.wait(2000, function()
    return api.nvim_get_current_buf() == origin
  end))
end

git_preview("test", { "+previewMarker", "+workingMarker" })
git_preview("new", { "+untrackedMarker" })
git_preview("dangling", { "+missingTarget" })
git_preview("^-$", { "+dashMarker" })
git_preview("^item[1].txt$", { "+literalMarker", "+workingLiteral" }, "+neighborMarker", "+workingNeighbor")
git_preview("^other[1].txt$", { "+untrackedLiteral" }, "+trackedNeighbor")

-- Fail only the tracking check, leaving status and diff available to the picker.
local path = vim.env.PATH
local bin = vim.fn.tempname()
vim.fn.mkdir(bin)
vim.fn.writefile({
  "#!/bin/sh",
  'case " $* " in *" ls-files "*) echo "trackingCheckFailed" >&2; exit 128;; esac',
  "exec " .. vim.fn.shellescape(vim.fn.exepath("git")) .. ' "$@"',
}, bin .. "/git")
assert(vim.fn.setfperm(bin .. "/git", "rwx------") == 1)
vim.env.PATH = bin .. ":" .. path
git_preview("new", { "trackingCheckFailed" }, "+untrackedMarker")
vim.env.PATH = path

-- Use fzf's --filter mode to return a selection without an interactive tmux popup.
vim.env.TMUX = "fixture"
vim.g.fzf_tmux_layout = { tmux = "90%,80%" }
require("core.mapping").setup_mapping()
vim.fn.feedkeys(vim.keycode("<Esc>"), "nx")
local function git_complete(query, expected)
  vim.env.FZF_DEFAULT_OPTS = "--filter=" .. query
  api.nvim_set_current_line("")
  vim.fn.feedkeys(vim.keycode("i<C-G><C-X><Esc>"), "xt")
  assert(
    api.nvim_get_current_line() == expected,
    "unexpected Git completion for " .. query .. ": " .. api.nvim_get_current_line()
  )
end

git_complete("test", file)
git_complete("new", "new file.txt")
git_complete("renamed", "renamed.txt")
git_complete("^ghost.txt$", "")
git_complete("moved", "moved.txt")
git_complete("^stale.txt$", "")
git_complete("broken", "")
git_complete("crfile", "")
git_complete("^-$", "-")
print("fzf completion previews passed")
