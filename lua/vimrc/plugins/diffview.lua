local async = require("diffview.async")
local diffview_lib = require("diffview.lib")
local grep = require("vimrc.plugins.diffview.grep")
local utils = require("vimrc.utils")

local diffview = {}

---@return DiffView?
local function get_diff_view()
  local view = diffview_lib.get_current_view()
  local DiffView = require("diffview.scene.views.diff.diff_view").DiffView
  if view and view:instanceof(DiffView) then
    return view --[[@as DiffView]]
  end
end

---@class DiffviewPickerOptions<T>
---@field prompt string
---@field items T[]
---@field format_item fun(item: T): string
---@field on_pick fun(item: T)

---@generic T
---@param view DiffView
---@param opts DiffviewPickerOptions<T>
local function pick(view, opts)
  -- Hide the item index in fzf so paths and display text never need parsing.
  local candidates = {}
  for index, item in ipairs(opts.items) do
    candidates[index] = ("%d\t%s"):format(index, opts.format_item(item))
  end

  local function resolve(candidate)
    local index = candidate and tonumber(candidate:match("^(%d+)\t"))
    return opts.items[index]
  end

  require("fzf-lua").fzf_exec(candidates, {
    prompt = opts.prompt,
    previewer = require("vimrc.plugins.diffview.preview").new(view, resolve),
    no_resume = true,
    fzf_opts = {
      ["--ansi"] = true,
      ["--color"] = vim.o.background,
      ["--delimiter"] = "\\t",
      ["--with-nth"] = "2..",
      ["--no-multi"] = true,
    },
    actions = {
      ["alt-g"] = false,
      ["alt-v"] = false,
      enter = function(selected)
        local item = resolve(selected[1])
        if item and get_diff_view() == view then
          opts.on_pick(item)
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

  local fzf = require("fzf-lua.utils")
  local colors = fzf.ansi_codes
  local hl = require("diffview.hl")
  local statuses = {}

  ---@param entry FileEntry
  local function format_file(entry)
    local status = entry.status or " "
    if not statuses[status] then
      statuses[status] = fzf.ansi_from_hl(hl.get_git_hl(status), status)
    end

    local path = vim.fn.strtrans(entry.path)
    local directory = path:match("^.*/") or ""
    local filename = path:sub(#directory + 1)
    local kind_color = entry.kind == "staged" and colors.green or colors.grey
    return ("%s  %s%s %s"):format(
      statuses[status],
      colors.grey(directory),
      colors.cyan(filename),
      kind_color("(" .. entry.kind .. ")")
    )
  end

  pick(view, {
    prompt = "Diffview files> ",
    items = entries,
    format_item = format_file,
    on_pick = function(entry)
      view:set_file(entry, true, true)
    end,
  })
end

---@param hit DiffviewSearchHit
local function format_change(hit)
  local colors = require("fzf-lua.utils").ansi_codes
  local deletion = hit.side == "a"
  local color = deletion and colors.red or colors.green
  local sign = deletion and "-" or "+"
  return ("%s:%s (%s) %s"):format(
    colors.cyan(vim.fn.strtrans(hit.entry.path)),
    colors.yellow(tostring(hit.row)),
    hit.entry.kind,
    color(vim.fn.strtrans(sign .. hit.text))
  )
end

local function warn_stale_hit()
  vim.notify("Diff changed. Search again to refresh the results.", vim.log.levels.WARN)
end

---@param view DiffView
---@param hit DiffviewSearchHit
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

---@param query? DiffviewSearchQuery
diffview.grep = async.void(function(query)
  local view = get_diff_view()
  if not view or view.adapter.config_key ~= "git" then
    vim.notify("Search requires a Git :DiffviewOpen comparison", vim.log.levels.INFO)
    return
  end

  local hits = grep.collect(view)
  if not hits then
    return
  end
  if #hits == 0 then
    vim.notify("No changed text lines in this Diffview", vim.log.levels.INFO)
    return
  end

  local prompt = "Diffview changes> "
  if query then
    hits = grep.filter(view, hits, query)
    if not hits then
      return
    end
    local label = vim.fn.strtrans(query.text)
    if vim.fn.strchars(label) > 40 then
      label = vim.fn.strcharpart(label, 0, 40) .. "…"
    end
    if #hits == 0 then
      vim.notify("No changed lines matching " .. label, vim.log.levels.INFO)
      return
    end
    prompt = ("Diffview changes [%s]> "):format(label)
  end

  pick(view, {
    prompt = prompt,
    items = hits,
    format_item = format_change,
    on_pick = function(hit)
      jump_to_change(view, hit)
    end,
  })
end)

function diffview.grep_cword()
  local ok, word = pcall(vim.fn.expand, "<cword>")
  if not ok or word == "" then
    vim.notify("No word under cursor", vim.log.levels.INFO)
    return
  end
  diffview.grep({ text = word, pattern = require("fzf-lua.utils").rg_escape_cword(word) })
end

function diffview.grep_visual()
  local lines = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), {
    type = vim.fn.mode(),
    exclusive = vim.o.selection == "exclusive",
  })
  vim.cmd.normal({ vim.keycode("<Esc>"), bang = true })
  local text = table.concat(lines, "\n")
  if text == "" then
    vim.notify("No text selected", vim.log.levels.INFO)
    return
  end
  diffview.grep({ text = text, pattern = require("fzf-lua.utils").rg_escape(text) })
end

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
        return entry.absolute_path:match(pattern --[[@as string]]) ~= nil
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
