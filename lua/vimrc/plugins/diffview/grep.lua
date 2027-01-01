local async = require("diffview.async")
local diffview_lib = require("diffview.lib")
local File = require("diffview.vcs.file").File
local RevType = require("diffview.vcs.rev").RevType

local grep = {}

---@class DiffviewSearchHit
---@field entry FileEntry
---@field side "a"|"b"
---@field row integer
---@field text string
---@field patch string[] Shared by all hits in this file.
---@field patch_row integer
---@field highlights? { row: integer, col: integer, end_col: integer }[]

---@alias DiffviewModifiedBuffers table<integer|string, boolean>

---@return DiffviewModifiedBuffers
local function get_modified_buffers()
  local modified = {}
  for _, buf in ipairs(vim.fn.getbufinfo({ bufmodified = 1 })) do
    modified[buf.bufnr] = true
    modified[buf.name] = true
  end
  return modified
end

---@param file vcs.File
---@param modified DiffviewModifiedBuffers
local function is_modified(file, modified)
  if modified[file.bufnr] then
    return true
  end
  if file.rev.type == RevType.STAGE and file.rev.stage == 0 then
    -- Working and staged entries share an index buffer even before both files open.
    return modified[vim.tbl_get(File.index_bufmap, file.adapter.ctx.toplevel, file.path)]
  end
  return file.rev.type == RevType.LOCAL and modified[file.absolute_path]
end

---@param file vcs.File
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

---@param entry FileEntry
---@param modified DiffviewModifiedBuffers
---@return string? patch An empty patch still overrides the on-disk diff.
local function get_buffer_diff(entry, modified)
  if not next(modified) then
    return
  end
  local left = entry.layout:get_file_for("a")
  local right = entry.layout:get_file_for("b")
  if left and right and (is_modified(left, modified) or is_modified(right, modified)) then
    return vim.text.diff(buffer_text(left), buffer_text(right), { ctxlen = 3 }) --[[@as string]]
  end
end

---@class DiffviewGitGroup
---@field representative FileEntry
---@field entries_by_path table<string, FileEntry>

---@param entries FileEntry[]
---@return DiffviewGitGroup[]
local function group_git_entries(entries)
  local groups, tracked = {}, {}
  for _, entry in ipairs(entries) do
    -- Tracked files share one command per comparison. Untracked files need individual --no-index calls.
    local untracked = entry.status == "?"
    local group = tracked[entry.kind]
    if untracked or not group then
      group = { representative = entry, entries_by_path = {} }
      table.insert(groups, group)
      if not untracked then
        tracked[entry.kind] = group
      end
    end
    group.entries_by_path[entry.path] = entry
  end
  return groups
end

local run_command = async.wrap(function(cmd, opts, done)
  local finish = vim.schedule_wrap(done)
  local ok, err = pcall(vim.system, cmd, opts, finish)
  if not ok then
    finish({ code = -1, stderr = tostring(err) })
  end
end)

---@param view DiffView
---@param entry FileEntry
---@param single_file boolean
local function diff_command(view, entry, single_file)
  local cmd = vim.list_extend({}, view.adapter:get_command())
  vim.list_extend(cmd, {
    "-c",
    "core.quotePath=false",
    "-c",
    "diff.suppressBlankEmpty=false",
    "diff",
    "--no-color",
    "--no-ext-diff",
    "--no-textconv",
    "--no-prefix",
    "-U3",
  })
  if entry.status == "?" then
    vim.list_extend(cmd, { "--no-index", "--", "/dev/null", entry.path })
  else
    table.insert(cmd, "--ignore-submodules")
    local threshold = view.options.rename_threshold or require("diffview.config").get_config().rename_threshold
    if threshold then
      table.insert(cmd, "-M" .. threshold .. "%")
    end
    -- Git compares a commit to LOCAL even when Diffview displays LOCAL on the left.
    if entry.revs.a.type == RevType.LOCAL and entry.revs.b.type == RevType.COMMIT then
      table.insert(cmd, "-R")
    end
    vim.list_extend(cmd, view.adapter:rev_to_args(entry.revs.a, entry.revs.b))
    if single_file and entry.status == "R" then
      -- A rename into its own former path (foo -> foo/main) must not include added siblings.
      table.insert(cmd, "--diff-filter=R")
    end
    table.insert(cmd, "--")
    if single_file then
      -- Literal pathspecs still recurse when a file becomes a directory (or vice versa).
      for _, path in ipairs({ entry.path, entry.oldpath }) do
        table.insert(cmd, ":(literal)" .. path)
        if not vim.startswith(entry.path, path .. "/") and not vim.startswith(entry.oldpath or "", path .. "/") then
          table.insert(cmd, ":(exclude,literal)" .. path .. "/")
        end
      end
    else
      vim.list_extend(cmd, view.path_args or {})
    end
  end
  return cmd
end

---@param view DiffView
---@param entry FileEntry
---@param single_file boolean
---@return string? patch, string? err
local function get_git_diff(view, entry, single_file)
  local result = async.await(run_command(diff_command(view, entry, single_file), { cwd = view.adapter.ctx.toplevel }))
  if diffview_lib.get_current_view() ~= view then
    return
  end
  if result.signal and result.signal ~= 0 then
    return nil, "Git diff stopped by signal " .. result.signal
  end
  -- --no-index returns 1 for both differences and inaccessible paths.
  local has_patch = entry.status == "?" and result.code == 1 and result.stdout ~= ""
  if result.code == 0 or has_patch then
    return result.stdout
  end
  return nil, result.stderr
end

-- The file picker also lists entries without text hits (e.g. binary files and renames).
function grep.file_patch(view, entry)
  local patch = get_buffer_diff(entry, get_modified_buffers())
  if patch then
    return patch
  end
  return get_git_diff(view, entry, true)
end

local function patch_path(line)
  local path = line:sub(5):gsub("\t$", "")
  if path:sub(1, 1) == '"' then
    local ok, decoded = pcall(vim.json.decode, path)
    return ok and decoded or nil
  end
  return path
end

-- Git patches identify files by path. vim.text.diff emits only hunks for one known entry.
---@param patch string
---@param hits DiffviewSearchHit[]
---@param source { buffer_entry?: FileEntry, entries_by_path?: table<string, FileEntry> }
local function parse_patch(patch, hits, source)
  local entry = source.buffer_entry
  local old_row, new_row
  local lines = {}

  local function add_hit(file_entry, side, row, line)
    hits[#hits + 1] = {
      entry = file_entry,
      side = side,
      row = row,
      text = line:sub(2),
      patch = lines,
      patch_row = #lines,
    }
  end

  for raw in patch:gmatch("([^\n]+)") do
    local line = raw:byte(-1) == string.byte("\r") and raw:sub(1, -2) or raw
    if line:match("^diff ") then
      entry, old_row, new_row = nil, nil, nil
      lines = {}
    end
    lines[#lines + 1] = line
    if line:match("^@@ ") then
      old_row, new_row = line:match("^@@ %-(%d+)[^ ]* %+(%d+)")
      old_row, new_row = tonumber(old_row), tonumber(new_row)
    elseif not old_row then
      if source.entries_by_path and (line:match("^%-%-%- ") or line:match("^%+%+%+ ")) then
        entry = source.entries_by_path[patch_path(line)] or entry
      end
    elseif entry then
      local sign = line:sub(1, 1)
      if sign == "-" then
        add_hit(entry, "a", old_row, line)
        old_row = old_row + 1
      elseif sign == "+" then
        add_hit(entry, "b", new_row, line)
        new_row = new_row + 1
      elseif sign == " " then
        old_row, new_row = old_row + 1, new_row + 1
      end
    end
  end
end

---Called from Diffview's async task. Return nil on cancellation or Git failure.
---@param view DiffView
---@return DiffviewSearchHit[]?
function grep.collect(view)
  local modified = get_modified_buffers()
  local hits, git_entries = {}, {}
  for _, entry in ipairs(view.panel:ordered_file_list()) do
    if entry.kind ~= "conflicting" then
      local patch = get_buffer_diff(entry, modified)
      if patch then
        if diffview_lib.get_current_view() ~= view then
          return
        end
        parse_patch(patch, hits, { buffer_entry = entry })
      else
        table.insert(git_entries, entry)
      end
    end
  end

  for _, group in ipairs(group_git_entries(git_entries)) do
    local patch, err = get_git_diff(view, group.representative, false)
    if not patch then
      if err then
        vim.notify(err, vim.log.levels.ERROR)
      end
      return
    end
    parse_patch(patch, hits, group)
  end
  return hits
end

---@class DiffviewSearchQuery
---@field text string
---@field pattern string

-- Keep ripgrep's exact byte ranges, including smart case and word boundaries.
-- Skip the +/- prefix on every preview line.
local function add_highlights(hit, lines, row, first, last)
  hit.highlights = hit.highlights or {}
  local patch_row = hit.patch_row
  while last > 0 do
    local len = #lines[row]
    if first < len then
      table.insert(hit.highlights, { row = patch_row, col = first + 1, end_col = math.min(last, len) + 1 })
    end
    first, last = 0, last - len - 1
    row, patch_row = row + 1, patch_row + 1
  end
end

-- A JSON match can contain multiple starts within the same set of lines.
local function matching_hits(output, lines, by_line)
  local matches = {}
  for record in output:gmatch("[^\n]+") do
    local event = vim.json.decode(record)
    if event.type == "match" then
      local row, start = event.data.line_number, 0
      for _, match in ipairs(event.data.submatches) do
        -- Offsets are relative to the first line in this event, in bytes.
        while match.start > start + #lines[row] do
          start = start + #lines[row] + 1
          row = row + 1
        end
        local hit = by_line[row]
        add_highlights(hit, lines, row, match.start - start, match["end"] - start)
        if matches[#matches] ~= hit then
          matches[#matches + 1] = hit
        end
      end
    end
  end
  return matches
end

---@param view DiffView
---@param hits DiffviewSearchHit[]
---@param query DiffviewSearchQuery
---@return DiffviewSearchHit[]?
function grep.filter(view, hits, query)
  local multiline = query.text:find("\n", 1, true) ~= nil
  local lines, by_line = {}, {}
  for i, hit in ipairs(hits) do
    local prev = hits[i - 1]
    if multiline and prev and (hit.entry ~= prev.entry or hit.side ~= prev.side or hit.row ~= prev.row + 1) then
      -- Keep a match from spanning unrelated changes.
      lines[#lines + 1] = "\0"
    end
    lines[#lines + 1] = hit.text
    by_line[#lines] = hit
  end

  local cmd = { "rg", "--no-config", "--no-encoding", "--text", "--smart-case", "--line-number", "--json" }
  local pattern = query.pattern
  if multiline then
    table.insert(cmd, "--multiline")
    -- Selected blank lines must be empty, including at a change boundary.
    local left = query.text:sub(1, 1) == "\n" and "^" or ""
    local right = query.text:sub(-1) == "\n" and "$" or ""
    pattern = "(?m)" .. left .. pattern .. right
  end
  vim.list_extend(cmd, { "-e", pattern, "-" })
  local result = async.await(run_command(cmd, { stdin = table.concat(lines, "\n") }))
  if diffview_lib.get_current_view() ~= view then
    return
  end
  if result.signal and result.signal ~= 0 then
    vim.notify("ripgrep stopped by signal " .. result.signal, vim.log.levels.ERROR)
    return
  end
  if result.code == 1 then
    return {}
  elseif result.code ~= 0 then
    vim.notify("Diffview search failed: " .. result.stderr, vim.log.levels.ERROR)
    return
  end

  return matching_hits(result.stdout, lines, by_line)
end

return grep
