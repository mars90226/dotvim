-- From the configuration root, run with temporary XDG_STATE_HOME and XDG_CACHE_HOME:
-- nvim --headless -u NONE -i NONE -n -l spec/diffview_other_check.lua
local config = vim.fn.getcwd()
local plugins = vim.env.NVIM_TEST_PLUGIN_DIR or vim.fn.stdpath("data") .. "/lazy"
local temp = vim.fn.tempname()
vim.fn.mkdir(temp, "p")
vim.opt.runtimepath:prepend(config)
vim.opt.runtimepath:prepend(plugins .. "/lazy.nvim")
vim.o.loadplugins = true
vim.g.mapleader = ","
vim.g.left_sidebar_width = 36

local function plugin_spec(module, name)
  for _, spec in ipairs(require(module)) do
    if type(spec) == "table" and spec[1]:match("/" .. vim.pesc(name) .. "$") then
      spec.dir = plugins .. "/" .. name
      assert(vim.fn.isdirectory(spec.dir) == 1, "Missing installed plugin: " .. spec.dir)
      return spec
    end
  end
  error("Missing plugin spec: " .. name)
end

require("lazy").setup({
  plugin_spec("plug.plugins.git", "diffview.nvim"),
  plugin_spec("plug.plugins.file_navigation", "other.nvim"),
}, {
  root = temp .. "/lazy",
  lockfile = temp .. "/lazy-lock.json",
  install = { missing = false },
  change_detection = { enabled = false },
  performance = { rtp = { reset = false } },
})

local function git(...)
  local result = vim.system({ "git", "-C", temp, ... }, { text = true }):wait()
  assert(result.code == 0, result.stderr)
end

local function write(path, content)
  local filename = temp .. "/" .. path
  vim.fn.mkdir(vim.fs.dirname(filename), "p")
  vim.fn.writefile({ content }, filename)
end

local source = "ui/src/Example.vue"
local test = "ui/test/Example.test.ts"
local implementation = "lib/widget.cpp"
local deleted_header = "include/widget/widget.h"
local generated_root = "packages/chat [test]/src/"
local generated_impl = generated_root .. "lib-net/widget+.cpp"
local generated_deleted = generated_root .. "include/build/net/widget+.h"
local generated_present = generated_root .. "include/live/net/widget+.h"
local generated_nested = generated_root .. "include/build/sub/net/widget+.h"
local generated_hidden = generated_root .. "include/.cache/net/widget+.h"
git("init", "-q")
git("config", "user.name", "Test")
git("config", "user.email", "test@example.invalid")
git("config", "commit.gpgsign", "false")
for _, path in ipairs({
  source,
  test,
  "sample.c",
  "sample.cpp",
  "sample.h",
  "solo.cpp",
  "solo.h",
  implementation,
  deleted_header,
  "include/widget/nested/widget.h",
  generated_impl,
  generated_deleted,
  generated_present,
  generated_nested,
  generated_hidden,
}) do
  write(path, "before")
end
vim.fn.writefile({ "same", "old", "removed" }, temp .. "/" .. generated_impl)
git("add", "--", ".")
git("commit", "-qm", "before")
for _, path in ipairs({
  source,
  test,
  "sample.cpp",
  "sample.h",
  "solo.cpp",
  implementation,
  "include/widget/nested/widget.h",
  generated_impl,
  generated_present,
  generated_nested,
  generated_hidden,
}) do
  write(path, "after")
end
git("rm", "-q", "--", "sample.c", deleted_header, generated_deleted)
vim.fn.writefile({ "same", "new" }, temp .. "/" .. generated_impl)
git("add", "-u")
git("commit", "-qm", "after")
vim.cmd.cd(temp)
vim.cmd.DiffviewOpen({ args = { "HEAD~1..HEAD", "--selected-file=" .. temp .. "/" .. source } })

local lib = require("diffview.lib")
local view = assert(lib.get_current_view())
local tab = vim.api.nvim_get_current_tabpage()
local function wait_for_diff(path)
  assert(
    vim.wait(3000, function()
      return view.panel.cur_file
        and view.panel.cur_file.path == path
        and vim.iter(vim.api.nvim_tabpage_list_wins(tab)):any(function(win)
          local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))
          return name:match("^diffview://.*" .. vim.pesc(path) .. "$") ~= nil
        end)
    end),
    "Expected to see diff for " .. path
  )
  assert(vim.api.nvim_get_current_tabpage() == tab, "Jump changed tabs")
end

local function press_other()
  vim.api.nvim_feedkeys(",oo", "xt", false)
end

wait_for_diff(source)
vim.api.nvim_set_current_win(view.cur_layout:get_main_win().id)
assert(not package.loaded["other-nvim"], "other.nvim loaded before the first jump")
press_other()
wait_for_diff(test)

vim.api.nvim_set_current_win(view.cur_layout.a.id)
press_other()
wait_for_diff(source)

vim.api.nvim_set_current_win(view.panel.winid)
local function highlight(path)
  for _, entry in view.files:iter() do
    if entry.path == path then
      view.panel:highlight_file(entry)
      assert(view:infer_cur_file() == entry)
      return
    end
  end
  error("Missing diff entry: " .. path)
end

highlight("sample.h")
local select = vim.ui.select
vim.ui.select = function(entries, opts, on_choice)
  assert(#entries == 2)
  for _, entry in ipairs(entries) do
    if entry.path == "sample.c" then
      assert(opts.format_item(entry):find("sample.c", 1, true))
      on_choice(entry)
      return
    end
  end
  error("Deleted alternate missing from picker")
end
press_other()
wait_for_diff("sample.c")
assert(not view.panel:is_focused(), "Jump did not focus the diff")
vim.ui.select = select

vim.api.nvim_set_current_win(view.panel.winid)
highlight("solo.cpp")
local notices = {}
local notify = vim.notify
vim.notify = function(message)
  notices[#notices + 1] = message
end
press_other()
vim.notify = notify
assert(vim.tbl_contains(notices, "No paired file in this Diffview"))
assert(view.panel.cur_file.path == "sample.c", "Missing alternate changed the open diff")

highlight(implementation)
assert(vim.fn.filereadable(deleted_header) == 0, "Deleted header must be absent from the working tree")
press_other()
wait_for_diff(deleted_header)

vim.api.nvim_set_current_win(view.panel.winid)
highlight(generated_impl)
assert(vim.fn.filereadable(generated_deleted) == 0 and vim.fn.filereadable(generated_present) == 1)
vim.ui.select = function(entries, _, on_choice)
  local paths = vim.tbl_map(function(entry)
    return entry.path
  end, entries)
  table.sort(paths)
  assert(
    vim.deep_equal(paths, { generated_deleted, generated_present }),
    "Unexpected candidates: " .. vim.inspect(paths)
  )
  for _, entry in ipairs(entries) do
    if entry.path == generated_deleted then
      assert(entry.status == "D", "Expected a deletion diff")
      on_choice(entry)
      return
    end
  end
end
press_other()
vim.ui.select = select
wait_for_diff(generated_deleted)

local function pick_diff(label)
  local picked = false
  package.loaded["fzf-lua"] = {
    fzf_exec = function(candidates, opts)
      for _, candidate in ipairs(candidates) do
        if candidate:sub(-#label) == label then
          opts.actions.enter({ candidate })
          picked = true
          return
        end
      end
    end,
  }
  vim.api.nvim_feedkeys(",of", "xt", false)
  package.loaded["fzf-lua"] = nil
  assert(picked, "Missing Diffview picker candidate: " .. label)
end

pick_diff(source .. " (working)")
wait_for_diff(source)

vim.api.nvim_set_current_win(view.panel.winid)
pick_diff("D  " .. deleted_header .. " (working)")
wait_for_diff(deleted_header)
assert(not view.panel:is_focused(), "The picker did not focus the diff")

vim.opt.runtimepath:prepend(plugins .. "/fzf-lua")
local fzf_utils = require("fzf-lua.utils")
local function grep_diff(path, kind, side, row, text)
  local label = ("%s:%d (%s) %s"):format(path, row, kind, text)
  local picked = false
  package.loaded["fzf-lua"] = {
    fzf_exec = function(candidates, opts)
      for _, candidate in ipairs(candidates) do
        assert(not candidate:find("same", 1, true), "Unchanged line in diff picker")
        local plain = fzf_utils.strip_ansi_coloring(candidate)
        if plain:sub(-#label) == label then
          local colors = fzf_utils.ansi_codes
          local color = side == "a" and colors.red or colors.green
          assert(opts.fzf_opts["--ansi"] and candidate:find(color(text), 1, true))
          assert(candidate:find(colors.cyan(path), 1, true))
          opts.actions.enter({ plain })
          picked = true
          return
        end
      end
    end,
  }
  vim.api.nvim_feedkeys(",og", "xt", false)
  assert(
    vim.wait(3000, function()
      return picked
        and view.cur_entry.path == path
        and view.cur_entry.kind == kind
        and vim.api.nvim_get_current_win() == view.cur_layout[side].id
        and vim.api.nvim_win_get_cursor(0)[1] == row
        and vim.api.nvim_get_current_line() == text:sub(2)
    end),
    "Failed to jump to " .. label
  )
  package.loaded["fzf-lua"] = nil
  assert(vim.api.nvim_get_current_tabpage() == tab)
end

vim.api.nvim_set_current_win(view.panel.winid)
grep_diff(generated_impl, "working", "a", 3, "-removed")
grep_diff(generated_impl, "working", "b", 2, "+new")
grep_diff(deleted_header, "working", "a", 1, "-before")

vim.cmd.DiffviewClose()
vim.cmd.edit(source)
press_other()
assert(vim.api.nvim_buf_get_name(0) == temp .. "/" .. test, "Ordinary :Other mapping did not open the test")

write("solo.cpp", "staged")
git("add", "--", "solo.cpp")
write("solo.cpp", "unstaged")
write("zzz new file", "untracked")
vim.cmd.DiffviewOpen()
view = assert(lib.get_current_view())
tab = vim.api.nvim_get_current_tabpage()
wait_for_diff("solo.cpp")
vim.api.nvim_set_current_win(view.panel.winid)
pick_diff("solo.cpp (staged)")
assert(
  vim.wait(3000, function()
    return view.panel.cur_file.kind == "staged"
  end),
  "Expected the staged diff for solo.cpp"
)
pick_diff("solo.cpp (working)")
assert(
  vim.wait(3000, function()
    return view.panel.cur_file.kind == "working"
  end),
  "Expected the unstaged diff for solo.cpp"
)
assert(vim.api.nvim_get_current_tabpage() == tab, "The picker changed tabs")

grep_diff("solo.cpp", "staged", "b", 1, "+staged")
grep_diff("solo.cpp", "working", "a", 1, "-staged")
grep_diff("solo.cpp", "working", "b", 1, "+unstaged")
local working = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(working, 0, 0, false, { "unsaved" })
grep_diff("solo.cpp", "working", "a", 1, "-staged")
grep_diff("solo.cpp", "working", "b", 2, "+unstaged")
grep_diff("solo.cpp", "working", "b", 1, "+unsaved")
assert(vim.bo[working].modified)
assert(vim.fn.readfile(temp .. "/solo.cpp")[1] == "unstaged")
-- A change while fzf is open must still focus the requested side and flag the stale hit.
vim.api.nvim_set_current_win(view.cur_layout.a.id)
local warning
vim.notify = function(message)
  warning = message
end
package.loaded["fzf-lua"] = {
  fzf_exec = function(candidates, opts)
    for _, candidate in ipairs(candidates) do
      if fzf_utils.strip_ansi_coloring(candidate):find("solo.cpp:2 (working) +unstaged", 1, true) then
        vim.api.nvim_buf_set_lines(working, 1, -1, false, {})
        opts.actions.enter({ candidate })
        return
      end
    end
  end,
}
vim.api.nvim_feedkeys(",og", "xt", false)
assert(
  vim.wait(3000, function()
    return warning and warning:find("Diff changed", 1, true) and vim.api.nvim_get_current_buf() == working
  end),
  "Stale hit must focus the new side and warn"
)
vim.notify = notify
package.loaded["fzf-lua"] = nil
grep_diff("zzz new file", "working", "b", 1, "+untracked")
grep_diff("solo.cpp", "working", "b", 1, "+unsaved")

print(
  "PASS: Diffview changed lines, paired-file jumps (including deleted wildcard targets) and file picker (including staged and unstaged entries)"
)
