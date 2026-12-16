local async = require("diffview.async")
local diffview_lib = require("diffview.lib")
local File = require("diffview.vcs.file").File
local RevType = require("diffview.vcs.rev").RevType
local utils = require("vimrc.utils")

local diffview = {}

local function get_diff_view()
  local view = diffview_lib.get_current_view()
  local DiffView = require("diffview.scene.views.diff.diff_view").DiffView
  return view and view:instanceof(DiffView) and view or nil
end

local function pick(view, prompt, candidates, items, on_pick, color_scheme)
  require("fzf-lua").fzf_exec(candidates, {
    prompt = prompt,
    previewer = false,
    no_resume = true,
    fzf_opts = {
      ["--ansi"] = true,
      ["--color"] = color_scheme,
      ["--delimiter"] = "\\t",
      ["--with-nth"] = "2..",
      ["--no-multi"] = true,
    },
    actions = {
      ["alt-g"] = false,
      ["alt-v"] = false,
      enter = function(selected)
        local index = selected[1] and tonumber(selected[1]:match("^(%d+)\t"))
        local item = items[index]
        if item and get_diff_view() == view then
          on_pick(item)
        end
      end,
    },
  })
end

function diffview.pick_file()
  local view = get_diff_view()
  if not view then
    return
  end

  local entries = view.panel:ordered_file_list()
  if #entries == 0 then
    vim.notify("No files in this Diffview", vim.log.levels.INFO)
    return
  end

  local candidates = {}
  for i, entry in ipairs(entries) do
    candidates[i] = ("%d\t%s  %s (%s)"):format(i, entry.status or " ", vim.fn.strtrans(entry.path), entry.kind)
  end

  pick(view, "Diffview files> ", candidates, entries, function(entry)
    view:set_file(entry, true, true)
  end)
end

local run_git = async.wrap(function(cmd, cwd, done)
  vim.system(cmd, { cwd = cwd }, vim.schedule_wrap(done))
end)

local function patch_path(line)
  local path = line:sub(5):gsub("\t$", "")
  if path:sub(1, 1) == '"' then
    local ok, decoded = pcall(vim.json.decode, path)
    return ok and decoded or nil
  end
  return path
end

local function collect_changes(patch, entries, add, entry)
  local old, new
  for line in patch:gmatch("([^\n]+)") do
    if line:match("^diff ") then
      entry, old, new = nil, nil, nil
    elseif line:match("^@@ ") then
      old, new = line:match("^@@ %-(%d+)[^ ]* %+(%d+)")
      old, new = tonumber(old), tonumber(new)
    elseif not old then
      if line:match("^%-%-%- ") or line:match("^%+%+%+ ") then
        entry = entries[patch_path(line)] or entry
      end
    elseif entry then
      local sign = line:sub(1, 1)
      if sign == "-" then
        add(entry, "a", old, line)
        old = old + 1
      elseif sign == "+" then
        add(entry, "b", new, line)
        new = new + 1
      elseif sign == " " then
        old, new = old + 1, new + 1
      end
    end
  end
end

local function warn_stale_hit()
  vim.notify("Diff changed. Search again to refresh the results.", vim.log.levels.WARN)
end

local jump_to_change = async.void(function(view, hit)
  async.await(view:set_file(hit.entry, false, true))
  if get_diff_view() ~= view then
    return
  end
  if view.cur_entry ~= hit.entry or view.files:len() == 0 then
    -- A newer jump may have won while set_file was loading. Only warn for a removed entry.
    for _, entry in view.files:iter() do
      if entry == hit.entry then
        return
      end
    end
    warn_stale_hit()
    return
  end
  local win = view.cur_layout[hit.side]
  if not win then
    vim.notify("The selected side is hidden in this Diffview layout", vim.log.levels.WARN)
    return
  end
  vim.api.nvim_set_current_win(win.id)
  local line = vim.api.nvim_buf_get_lines(0, hit.row - 1, hit.row, false)[1]
  if line ~= hit.text then
    warn_stale_hit()
    return
  end
  vim.api.nvim_win_set_cursor(win.id, { hit.row, 0 })
  vim.cmd("normal! zvzz")
end)

local function buffer_text(file)
  if file.nulled then
    return ""
  end
  local buf = async.await(file:create_buffer())
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  if #lines == 1 and lines[1] == "" and vim.api.nvim_buf_get_offset(buf, 1) == 0 then
    return ""
  end
  return table.concat(lines, "\n") .. (vim.bo[buf].endofline and "\n" or "")
end

local function modified_diff(entry, modified)
  local a, b = entry.layout:get_file_for("a"), entry.layout:get_file_for("b")
  if not a or not b then
    return
  end
  local function changed(file)
    if modified[file.bufnr] then
      return true
    end
    if file.rev.type == RevType.STAGE and file.rev.stage == 0 then
      -- Working and staged entries share an index buffer even before both files open.
      return modified[vim.tbl_get(File.index_bufmap, file.adapter.ctx.toplevel, file.path)]
    end
    return file.rev.type == RevType.LOCAL and modified[file.absolute_path]
  end
  if changed(a) or changed(b) then
    return vim.text.diff(buffer_text(a), buffer_text(b), { ctxlen = 0 })
  end
end

local function diff_command(view, first)
  local cmd = vim.list_extend({}, view.adapter:get_command())
  vim.list_extend(
    cmd,
    { "-c", "core.quotePath=false", "diff", "--no-color", "--no-ext-diff", "--no-textconv", "--no-prefix", "-U0" }
  )
  if first.status == "?" then
    vim.list_extend(cmd, { "--no-index", "--", "/dev/null", first.path })
  else
    table.insert(cmd, "--ignore-submodules")
    local threshold = view.options.rename_threshold or require("diffview.config").get_config().rename_threshold
    if threshold then
      table.insert(cmd, "-M" .. threshold .. "%")
    end
    -- Git compares a commit to LOCAL even when Diffview displays LOCAL on the left.
    if first.revs.a.type == RevType.LOCAL and first.revs.b.type == RevType.COMMIT then
      table.insert(cmd, "-R")
    end
    vim.list_extend(cmd, view.adapter:rev_to_args(first.revs.a, first.revs.b))
    table.insert(cmd, "--")
    vim.list_extend(cmd, view.path_args or {})
  end
  return cmd
end

diffview.grep = async.void(function()
  local view = get_diff_view()
  if not view or view.adapter.config_key ~= "git" then
    vim.notify("Search requires a Git :DiffviewOpen comparison", vim.log.levels.INFO)
    return
  end

  local colors = require("fzf-lua.utils").ansi_codes
  local candidates, hits = {}, {}
  local function add(entry, side, row, line)
    local i = #hits + 1
    line = line:gsub("\r$", "")
    hits[i] = { entry = entry, side = side, row = row, text = line:sub(2) }
    local color = side == "a" and colors.red or colors.green
    candidates[i] = ("%d\t%s:%s (%s) %s"):format(
      i,
      colors.cyan(vim.fn.strtrans(entry.path)),
      colors.yellow(tostring(row)),
      entry.kind,
      color(vim.fn.strtrans(line))
    )
  end

  local modified = {}
  for _, buf in ipairs(vim.fn.getbufinfo({ bufmodified = 1 })) do
    modified[buf.bufnr] = true
    modified[buf.name] = true
  end

  -- A path can appear in both the index and working tree with different hunks.
  local groups = {}
  for _, entry in ipairs(view.panel:ordered_file_list()) do
    if entry.kind ~= "conflicting" then
      local patch = next(modified) and modified_diff(entry, modified)
      if patch then
        if get_diff_view() ~= view then
          return
        end
        collect_changes(patch, {}, add, entry)
      else
        -- Each untracked file needs its own --no-index comparison.
        local key = entry.status == "?" and entry or entry.kind
        groups[key] = groups[key] or {}
        groups[key][entry.path] = entry
      end
    end
  end

  for _, entries in pairs(groups) do
    local _, first = next(entries)
    local cmd = diff_command(view, first)
    local result = async.await(run_git(cmd, view.adapter.ctx.toplevel))
    if get_diff_view() ~= view then
      return
    end
    -- --no-index returns 1 for both differences and inaccessible paths.
    local has_patch = first.status == "?" and result.code == 1 and result.stdout ~= ""
    if result.code ~= 0 and not has_patch then
      vim.notify(result.stderr, vim.log.levels.ERROR)
      return
    end
    collect_changes(result.stdout, entries, add)
  end

  if #hits == 0 then
    vim.notify("No changed text lines in this Diffview", vim.log.levels.INFO)
    return
  end
  pick(view, "Diffview changes> ", candidates, hits, function(hit)
    jump_to_change(view, hit)
  end, vim.o.background)
end)

function diffview.open_other_diff()
  local view = get_diff_view()
  if not view then
    vim.cmd.Other()
    return
  end

  local current = view:infer_cur_file()
  if not current then
    vim.notify("No file selected in Diffview", vim.log.levels.WARN)
    return
  end

  local other = require("other-nvim")
  local other_paths = {}
  for _, match in ipairs(other.findOther(current.absolute_path)) do
    -- A deleted file can still have a diff even when other.nvim marks it missing.
    other_paths[match.filename] = true
  end

  -- Resolve wildcard targets against this diff as well as the working tree.
  local wildcard_targets =
    require("vimrc.plugins.other").wildcard_target_patterns(current.absolute_path, other.getOptions())
  local entries = {}
  for _, entry in view.files:iter() do
    if
      other_paths[entry.absolute_path]
      or vim.iter(wildcard_targets):any(function(pattern)
        return entry.absolute_path:match(pattern) ~= nil
      end)
    then
      entries[#entries + 1] = entry
    end
  end

  if #entries == 0 then
    vim.notify("No paired file in this Diffview", vim.log.levels.INFO)
  elseif #entries == 1 then
    view:set_file(entries[1], true, true)
  else
    vim.ui.select(entries, {
      prompt = "Jump to paired diff",
      format_item = function(entry)
        return ("%s (%s)"):format(entry.path, entry.kind)
      end,
    }, function(entry)
      if entry and diffview_lib.get_current_view() == view then
        view:set_file(entry, true, true)
      end
    end)
  end
end

diffview.history_view = {}

local history_panel_get_item = function(history_panel, line)
  local comp = history_panel.components.comp:get_comp_on_line(line)
  if comp and (comp.name == "commit" or comp.name == "files") then
    local entry = comp.parent.context
    if comp.name == "files" then
      return entry.files[line - comp.lstart]
    end
    return entry
  end
end

local get_sha_from_item = function(item)
  return item.commit.hash
end

diffview.history_view.get_panel = function()
  return diffview_lib.get_current_view().panel
end

diffview.history_view.get_sha = function()
  local history_panel = diffview.history_view.get_panel()
  local item = history_panel:get_item_at_cursor()
  return get_sha_from_item(item)
end

diffview.history_view.get_visual_shas = function()
  local history_panel = diffview.history_view.get_panel()
  local range = { vim.fn.line("'<"), vim.fn.line("'>") }
  local visual_shas = utils.table_map(range, function(line)
    local item = history_panel_get_item(history_panel, line)
    return get_sha_from_item(item)
  end)

  return visual_shas
end

diffview.history_view.get_all_visual_shas = function()
  local history_panel = diffview.history_view.get_panel()
  local visual_shas = {}
  -- NOTE: Avoid duplicate sha as there's "file" type item with duplicate sha
  local visual_sha_map = {}

  for line = vim.fn.line("'<"), vim.fn.line("'>") do
    local item = history_panel_get_item(history_panel, line)
    local sha = get_sha_from_item(item)
    visual_sha_map[sha] = true
  end

  for key, _ in pairs(visual_sha_map) do
    visual_shas[#visual_shas + 1] = key
  end

  return visual_shas
end

return diffview
