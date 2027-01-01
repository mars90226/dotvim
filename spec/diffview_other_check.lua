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

local function commit(...)
  git(
    "-c",
    "user.name=Test",
    "-c",
    "user.email=test@example.invalid",
    "-c",
    "maintenance.auto=false",
    "commit",
    "--no-gpg-sign",
    ...
  )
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
vim.fn.writefile({
  "same",
  "New",
  "removed",
  "中文new",
  "new-bar",
  "a.b + c",
  "axb + c",
  "next",
  "alpha",
  "beta",
  "alpha",
  "beta",
  "end c",
  "",
  "end c",
  "occupied",
  "",
  "",
  "",
  "foo",
  "foo",
  "foo",
  "crlf\r",
  "end c",
}, temp .. "/" .. generated_impl)
write("replaced", "old file")
write("relocated", "moved file")
-- Keep Git from normalizing the mixed line endings before the preview sees them.
write(".git/info/attributes", vim.fs.basename(generated_impl) .. " -text")
git("add", "--", ".")
commit("-qm", "before")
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
git("rm", "-q", "--", "sample.c", deleted_header, generated_deleted, "replaced", "relocated")
write("replaced/child", "nested file")
write("relocated/main", "moved file")
write("relocated/other", "unrelated sibling")
git("add", "--", "replaced/child", "relocated")
vim.fn.writefile({ "same", "new" }, temp .. "/" .. generated_impl)
commit("-qam", "after")
vim.cmd.cd(temp)
-- Diffview checks one path per git grep in this small fixture.
git("config", "--file", temp .. "/.git/config", "grep.threads", "1")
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

vim.opt.runtimepath:prepend(plugins .. "/fzf-lua")
local fzf_utils = require("fzf-lua.utils")

-- Drive the real fzf-lua previewer without opening a terminal in the test runner.
local function preview_candidate(opts, candidate)
  local current, win = view.cur_entry, vim.api.nvim_get_current_win()
  local previewer = require("fzf-lua.previewer").new(opts.previewer, opts)
  local result
  local immediate = previewer:parse_entry(candidate, function(entry)
    result = entry
  end)
  if immediate then
    result = immediate
  else
    assert(
      vim.wait(3000, function()
        return result ~= nil
      end),
      "Preview did not finish"
    )
  end
  assert(view.cur_entry == current and vim.api.nvim_get_current_win() == win, "Preview changed the active diff")
  assert(result.filetype == "diff", vim.inspect(result.content))
  assert(previewer:parse_entry(candidate).content == result.content, "Patch was not reused")
  return result
end

local function pick_diff(label, preview_only)
  local picked, preview
  package.loaded["fzf-lua"] = {
    fzf_exec = function(candidates, opts)
      for _, candidate in ipairs(candidates) do
        local plain = fzf_utils.strip_ansi_coloring(candidate)
        if plain:sub(-#label) == label then
          assert(opts.fzf_opts["--ansi"] and opts.fzf_opts["--color"] == vim.o.background)
          preview = preview_candidate(opts, plain)
          if not preview_only then
            opts.actions.enter({ plain })
          end
          picked = candidate
          return
        end
      end
    end,
  }
  vim.api.nvim_feedkeys(",of", "xt", false)
  package.loaded["fzf-lua"] = nil
  return assert(picked, "Missing Diffview picker candidate: " .. label), preview
end

-- Ignore invalid picker indices before dispatching to Diffview.
local set_file = view.set_file
local picker_calls, jumps = 0, 0
view.set_file = function()
  jumps = jumps + 1
end
package.loaded["fzf-lua"] = {
  fzf_exec = function(candidates, opts)
    picker_calls = picker_calls + 1
    opts.actions.enter({})
    opts.actions.enter({ (#candidates + 1) .. "\tmissing" })
  end,
}
vim.api.nvim_feedkeys(",of", "xt", false)
package.loaded["fzf-lua"] = nil
view.set_file = set_file
assert(picker_calls == 1 and jumps == 0, "Invalid picker selection reached set_file")

vim.o.termguicolors = true
vim.api.nvim_set_hl(0, "DiffviewStatusModified", { fg = "#abcdef" })
vim.api.nvim_set_hl(0, "DiffviewStatusDeleted", { fg = "#123456" })
local colors = fzf_utils.ansi_codes
local _, replaced = pick_diff("D  replaced (working)", true)
assert(vim.tbl_contains(replaced.content, "-old file") and not vim.tbl_contains(replaced.content, "+nested file"))
local _, renamed = pick_diff("R  relocated/main (working)", true)
assert(vim.tbl_contains(renamed.content, "rename from relocated"))
assert(not vim.tbl_contains(renamed.content, "+unrelated sibling"), "Rename included a sibling")
local file_row, file_preview = pick_diff("M  " .. source .. " (working)")
assert(vim.tbl_contains(file_preview.content, "-before") and vim.tbl_contains(file_preview.content, "+after"))
assert(file_preview.title == source .. " (working)")
local modified_status = fzf_utils.ansi_from_hl("DiffviewStatusModified", "M")
assert(modified_status ~= "M" and file_row:find(modified_status, 1, true), "Incorrect modified status color")
assert(file_row:find(colors.grey("ui/src/") .. colors.cyan("Example.vue"), 1, true))
assert(file_row:find(colors.grey("(working)"), 1, true))
wait_for_diff(source)

-- Interrupted patches must not be cached. A late retry must not repopulate a cleared picker.
do
  local spec = require("vimrc.plugins.diffview.preview").new(view, function()
    return view.cur_entry
  end)
  local previewer = require("fzf-lua.previewer").new(spec, {})
  local system, delayed, failure = vim.system, nil, nil
  vim.system = function(_, _, done)
    delayed = done
  end
  previewer:parse_entry("file", function(entry)
    failure = entry
  end)
  delayed({ code = 0, signal = 15, stdout = "partial" })
  assert(vim.wait(1000, function()
    return failure ~= nil
  end))
  assert(failure.content[1]:find("signal 15", 1, true))
  delayed = nil
  previewer.win = {
    validate_preview = function()
      return true
    end,
  }
  local discarded
  local task = coroutine.create(function()
    discarded = previewer:populate_preview_buf("file") == false
  end)
  assert(coroutine.resume(task))
  vim.system = system
  assert(delayed, "Interrupted preview was cached")
  previewer:clear_preview_buf(true)
  delayed({ code = 0, stdout = "+late" })
  assert(vim.wait(1000, function()
    return coroutine.status(task) == "dead"
  end))
  assert(discarded and not previewer.preview_bufnr, "Late preview restored after clearing")
end

vim.api.nvim_set_current_win(view.panel.winid)
local deleted_row, deleted_preview = pick_diff("D  " .. deleted_header .. " (working)")
assert(vim.tbl_contains(deleted_preview.content, "+++ /dev/null"))
assert(vim.tbl_contains(deleted_preview.content, "-before"))
local deleted_status = fzf_utils.ansi_from_hl("DiffviewStatusDeleted", "D")
assert(deleted_status ~= "D" and deleted_row:find(deleted_status, 1, true), "Incorrect deleted status color")
wait_for_diff(deleted_header)
assert(not view.panel:is_focused(), "The picker did not focus the diff")

local function capture_search(label, keys)
  local results, opts, warning
  vim.notify = function(message)
    warning = message
  end
  package.loaded["fzf-lua"] = {
    fzf_exec = function(candidates, options)
      results, opts = candidates, options
    end,
  }
  vim.api.nvim_feedkeys(keys or ",og", "xt", false)
  assert(
    vim.wait(3000, function()
      return results ~= nil or warning ~= nil
    end),
    "Search did not finish"
  )
  package.loaded["fzf-lua"] = nil
  vim.notify = notify
  if warning then
    assert(results == nil, "Search opened the picker despite a warning")
    return nil, warning
  end

  local enter = opts.actions.enter
  for _, candidate in ipairs(results) do
    assert(not candidate:find("same", 1, true), "Unchanged line in diff picker")
    local plain = fzf_utils.strip_ansi_coloring(candidate)
    if plain:sub(-#label) == label then
      assert(opts.fzf_opts["--ansi"])
      return function()
        enter({ plain })
      end, candidate, results, preview_candidate(opts, plain)
    end
  end
  error("Missing result: " .. label)
end

local function grep_diff(path, kind, side, row, text, keys)
  local label = ("%s:%d (%s) %s"):format(path, row, kind, text)
  local pick, candidate, results, preview = capture_search(label, keys)
  assert(pick, candidate)
  assert(preview.content[preview.line] == text, "Preview did not focus " .. label)
  assert(preview.title == path .. " (" .. kind .. ")")
  local colors = fzf_utils.ansi_codes
  local color = side == "a" and colors.red or colors.green
  assert(candidate:find(color(text), 1, true))
  assert(candidate:find(colors.cyan(path), 1, true))
  pick()
  assert(
    vim.wait(3000, function()
      return view.cur_entry.path == path
        and view.cur_entry.kind == kind
        and vim.api.nvim_get_current_win() == view.cur_layout[side].id
        and vim.api.nvim_win_get_cursor(0)[1] == row
        and vim.api.nvim_get_current_line() == text:sub(2)
    end),
    "Failed to jump to " .. label
  )
  assert(vim.api.nvim_get_current_tabpage() == tab)
  return results, preview
end

vim.api.nvim_set_current_win(view.panel.winid)
local _, change_preview = grep_diff(generated_impl, "working", "a", 3, "-removed")
assert(vim.tbl_contains(change_preview.content, " same"), "Missing unchanged context")
assert(vim.tbl_contains(change_preview.content, "+new"))
assert(vim.tbl_contains(change_preview.content, "-crlf"), "Preview must strip the trailing CR")
assert(not vim.tbl_contains(change_preview.content, "-before"), "Preview leaked another file")
vim.api.nvim_win_set_cursor(0, { 1, 0 })
local _, no_match = capture_search("", ",ok")
assert(no_match == "No changed lines matching same")

local function expect_rg_error(run_rg, expected)
  local system = vim.system
  vim.system = function(cmd, opts, done)
    if cmd[1] == "rg" then
      return run_rg(done)
    end
    return system(cmd, opts, done)
  end
  local pick, message = capture_search("", ",ok")
  vim.system = system
  assert(not pick and message:find(expected, 1, true), "Expected ripgrep error: " .. expected)
end

expect_rg_error(function()
  error("rg unavailable")
end, "rg unavailable")
expect_rg_error(function(done)
  done({ code = 0, signal = 15, stdout = "" })
end, "signal 15")

grep_diff(generated_impl, "working", "b", 2, "+new")
-- Like grep_cword, use ripgrep boundaries even when CSS treats '-' as a keyword character.
vim.opt_local.iskeyword:append("-")
local insensitive, word_preview = grep_diff(generated_impl, "working", "a", 5, "-new-bar", ",ok")
assert(vim.deep_equal(word_preview.highlights, { { row = word_preview.line, col = 1, end_col = 4 } }))
assert(#insensitive == 3, "Expected new, New and new-bar, excluding 中文new")
for _, candidate in ipairs(insensitive) do
  assert(not candidate:find("中文new", 1, true))
end
vim.api.nvim_win_set_cursor(0, { 2, 0 })
local sensitive = grep_diff(generated_impl, "working", "a", 2, "-New", ",ok")
assert(#sensitive == 1)
-- Visual search matches substrings and literal punctuation without changing registers.
local register = vim.fn.getreg('"')
local repeated_chars, chars_preview = grep_diff(generated_impl, "working", "a", 20, "-foo", "20Glv,ok")
assert(#chars_preview.highlights == 2)
-- Exercise fzf-lua's real cursor and highlight hook when reusing a preview buffer.
do
  local previewer =
    require("fzf-lua.previewer").new(require("vimrc.plugins.diffview.preview").new(view, function() end), {})
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, chars_preview.content)
  local win = vim.api.nvim_open_win(buf, false, { relative = "editor", row = 0, col = 0, width = 40, height = 8 })
  previewer.win = { preview_winid = win, hls = {} }
  previewer.winopts = { cursorline = true }
  previewer.preview_bufnr = buf
  previewer:set_cursor_hl(chars_preview)
  previewer.bcache:set(chars_preview, buf)
  previewer.bcache:update_pos(buf, { chars_preview.line, 0 })
  previewer:set_cursor_hl(word_preview)
  assert(vim.api.nvim_win_get_cursor(win)[1] == word_preview.line)
  local ns = vim.api.nvim_get_namespaces()["vimrc.diffview.preview"]
  local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
  assert(#marks == 1 and marks[1][2] == word_preview.line - 1 and marks[1][4].hl_group == "IncSearch")
  vim.bo[buf].bufhidden = "wipe"
  vim.api.nvim_win_close(win, true)
end
local occurrences = vim
  .iter(repeated_chars)
  :filter(function(candidate)
    return fzf_utils.strip_ansi_coloring(candidate):find(":20 (working) -foo", 1, true)
  end)
  :totable()
assert(#occurrences == 1, "Repeated matches duplicated a picker entry")
vim.api.nvim_win_set_cursor(0, { 2, 0 })
local partial = grep_diff(generated_impl, "working", "a", 4, "-中文new", "lvl,ok")
assert(#partial == 4)
local unicode, unicode_preview = grep_diff(generated_impl, "working", "a", 4, "-中文new", "lvh,ok")
assert(unicode_preview.highlights[1].end_col == 1 + #"中文")
assert(#unicode == 1)
local literal = grep_diff(generated_impl, "working", "a", 6, "-a.b + c", "2jV,ok")
assert(#literal == 1)
local selection = vim.o.selection
vim.o.selection = "exclusive"
grep_diff(generated_impl, "working", "a", 7, "-axb + c", "vl,ok")
vim.o.selection = selection
vim.api.nvim_win_set_cursor(0, { 6, 0 })
local multiline = grep_diff(generated_impl, "working", "a", 6, "-a.b + c", "Vj,ok")
assert(#multiline == 1)
-- "c\nn" also appears across the deletion/addition boundary ("end c" then "new").
local contiguous, visual_preview = grep_diff(generated_impl, "working", "a", 7, "-axb + c", "j$vj0,ok")
assert(vim.deep_equal(visual_preview.highlights, {
  { row = visual_preview.line, col = 7, end_col = 8 },
  { row = visual_preview.line + 1, col = 1, end_col = 2 },
}))
assert(#contiguous == 1)
local repeated = grep_diff(generated_impl, "working", "a", 11, "-alpha", "9GVj,ok")
assert(#repeated == 2)
grep_diff(generated_impl, "working", "a", 9, "-alpha", "Vj,ok")
-- Only the first "end c" is followed by a blank line. The last one ends the deletion block.
local trailing_blank = grep_diff(generated_impl, "working", "a", 13, "-end c", "13GVj,ok")
assert(#trailing_blank == 1, "A separator was mistaken for a changed blank line")
local leading_blank = grep_diff(generated_impl, "working", "a", 14, "-", "jVj,ok")
assert(#leading_blank == 1)
local blanks = grep_diff(generated_impl, "working", "a", 17, "-", "17GV2j,ok")
assert(#blanks == 1)
-- Both occurrences of "o\nf" share the middle line and arrive in one rg event.
local shared = grep_diff(generated_impl, "working", "a", 21, "-foo", "20G$vj0,ok")
assert(#shared == 2)
assert(vim.fn.mode() == "n" and vim.fn.getreg('"') == register)
local _, unchanged = capture_search("", "ggVj,ok")
assert(unchanged and unchanged:find("No changed lines matching", 1, true))
assert(vim.fn.mode() == "n")
grep_diff(deleted_header, "working", "a", 1, "-before")

vim.cmd.DiffviewClose()
vim.cmd.edit(source)
press_other()
assert(vim.api.nvim_buf_get_name(0) == temp .. "/" .. test, "Ordinary :Other mapping did not open the test")

vim.cmd.DiffviewOpen({ args = { "--imply-local", "HEAD..HEAD~1", "--selected-file=" .. temp .. "/" .. source } })
view = assert(lib.get_current_view())
tab = vim.api.nvim_get_current_tabpage()
wait_for_diff(source)
grep_diff(generated_impl, "working", "a", 2, "-new")
grep_diff(generated_impl, "working", "b", 3, "+removed")
vim.cmd.DiffviewClose()

local function expect_stale(pick)
  local warning
  vim.notify = function(message)
    warning = message
  end
  pick()
  assert(
    vim.wait(3000, function()
      return warning and warning:find("Diff changed", 1, true)
    end),
    "Expected a stale result warning"
  )
  vim.notify = notify
end

-- The last hit can match the empty first line of Diffview's null buffer.
write("solo.cpp", "")
vim.cmd.DiffviewOpen()
view = assert(lib.get_current_view())
tab = vim.api.nvim_get_current_tabpage()
wait_for_diff("solo.cpp")
local empty_hit = assert(capture_search("solo.cpp:1 (working) +"))
vim.api.nvim_set_current_win(view.cur_layout.b.id)
local _, no_word = capture_search("", ",ok")
assert(no_word == "No word under cursor")
local _, no_selection = capture_search("", "V,ok")
assert(no_selection == "No text selected")
write("solo.cpp", "after")
view:update_files()
assert(
  vim.wait(3000, function()
    return view.files:len() == 0 and view.nulled
  end),
  "Expected an empty comparison"
)
expect_stale(empty_hit)
vim.cmd.DiffviewClose()

write("solo.cpp", "staged")
git("add", "--", "solo.cpp")
write("solo.cpp", "unstaged")
vim.fn.writefile({ "untracked", "staged_extra" }, temp .. "/zzz new file")
vim.cmd.DiffviewOpen()
view = assert(lib.get_current_view())
tab = vim.api.nvim_get_current_tabpage()
wait_for_diff("solo.cpp")
-- The staged entry has not yet opened its side of the shared index buffer.
local index = vim.api.nvim_win_get_buf(view.cur_layout.a.id)
vim.api.nvim_buf_set_lines(index, 0, 0, false, { "unsaved-index" })
local _, index_preview = pick_diff("solo.cpp (staged)", true)
assert(vim.tbl_contains(index_preview.content, "+unsaved-index"))
local _, untracked_preview = pick_diff("zzz new file (working)", true)
assert(vim.tbl_contains(untracked_preview.content, "+untracked"))
grep_diff("solo.cpp", "staged", "b", 1, "+unsaved-index")
assert(vim.api.nvim_get_current_buf() == index and vim.bo[index].modified)
grep_diff("solo.cpp", "working", "a", 2, "-staged")
vim.api.nvim_buf_set_lines(index, 0, 1, false, {})
vim.bo[index].modified = false
vim.api.nvim_set_current_win(view.panel.winid)
local staged_row, staged_preview = pick_diff("solo.cpp (staged)")
assert(vim.tbl_contains(staged_preview.content, "+staged"))
assert(staged_row:find(colors.cyan("solo.cpp") .. " " .. colors.green("(staged)"), 1, true))
assert(
  vim.wait(3000, function()
    return view.panel.cur_file.kind == "staged"
  end),
  "Expected the staged diff for solo.cpp"
)
local _, working_preview = pick_diff("solo.cpp (working)")
assert(working_preview.cache_key ~= staged_preview.cache_key)
assert(vim.tbl_contains(working_preview.content, "+unstaged"))
assert(
  vim.wait(3000, function()
    return view.panel.cur_file.kind == "working"
  end),
  "Expected the unstaged diff for solo.cpp"
)
assert(vim.api.nvim_get_current_tabpage() == tab, "The picker changed tabs")

grep_diff("solo.cpp", "staged", "b", 1, "+staged")
-- Exclude "unstaged", "staged_extra" and the "(staged)" display label.
local matches = grep_diff("solo.cpp", "working", "a", 1, "-staged", ",ok")
assert(#matches == 2)
grep_diff("solo.cpp", "staged", "b", 1, "+staged", ",ok")
grep_diff("solo.cpp", "working", "b", 1, "+unstaged")
local working = vim.api.nvim_get_current_buf()

-- An unsaved edit can remove the entire working diff while the staged diff remains.
vim.api.nvim_buf_set_lines(working, 0, -1, false, { "staged" })
assert(vim.bo[working].modified)
local _, _, candidates = assert(capture_search("solo.cpp:1 (staged) +staged"))
for _, candidate in ipairs(candidates) do
  local plain = fzf_utils.strip_ansi_coloring(candidate)
  assert(not plain:match("solo%.cpp:%d+ %(working%)"), "Empty buffer diff fell back to disk")
end

vim.api.nvim_buf_set_lines(working, 0, -1, false, { "unsaved", "unstaged" })
local _, unsaved_preview = pick_diff("solo.cpp (working)", true)
assert(vim.tbl_contains(unsaved_preview.content, "+unsaved"))
grep_diff("solo.cpp", "working", "a", 1, "-staged")
grep_diff("solo.cpp", "working", "b", 2, "+unstaged")
grep_diff("solo.cpp", "working", "b", 1, "+unsaved")
assert(vim.bo[working].modified)
assert(vim.fn.readfile(temp .. "/solo.cpp")[1] == "unstaged")

vim.api.nvim_set_current_win(view.cur_layout.a.id)
local pick = assert(capture_search("solo.cpp:2 (working) +unstaged"))
vim.api.nvim_buf_set_lines(working, 1, -1, false, {})
expect_stale(pick)
assert(vim.api.nvim_get_current_buf() == working, "Stale hit must focus the new side")
grep_diff("zzz new file", "working", "b", 1, "+untracked")
grep_diff("solo.cpp", "working", "b", 1, "+unsaved")

-- The panel still lists the untracked file, but Git cannot read it anymore.
assert(vim.uv.fs_rename(temp .. "/zzz new file", temp .. "/moved"))
local missing, warning = capture_search("zzz new file:1 (working) +untracked")
assert(not missing and warning:find("zzz new file", 1, true), "Missing untracked file was silently ignored")
assert(vim.uv.fs_rename(temp .. "/moved", temp .. "/zzz new file"))

pick = assert(capture_search("zzz new file:1 (working) +untracked"))
-- Simulate another jump winning while the selected entry is still in the list.
local current = vim.api.nvim_get_current_win()
local superseded = false
view.set_file = require("diffview.async").void(function()
  superseded = true
end)
warning = nil
vim.notify = function(message)
  warning = message
end
pick()
vim.notify = notify
view.set_file = set_file
assert(superseded and not warning and vim.api.nvim_get_current_win() == current)

git("add", "--", "zzz new file")
view:update_files()
assert(
  vim.wait(3000, function()
    for _, entry in view.files:iter() do
      if entry.path == "zzz new file" and entry.kind == "staged" then
        return true
      end
    end
  end),
  "Expected the untracked entry to move to staged"
)
expect_stale(pick)

print(
  "PASS: Diffview changed lines, paired-file jumps (including deleted wildcard targets) and file picker (including staged and unstaged entries)"
)
