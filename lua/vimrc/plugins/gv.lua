local gv = {}
local review_base = require("vimrc.review_base")
local namespace = vim.api.nvim_create_namespace("vimrc_gv_review_base")
local custom_indicators

local options_with_text = {
  ["-S"] = true,
  ["-G"] = true,
  ["-O"] = true,
  ["--grep"] = true,
  ["--grep-reflog"] = true,
  ["--author"] = true,
  ["--committer"] = true,
}

local function has_custom_indicators(args)
  local skip_value = false
  for _, arg in ipairs(vim.fn["gv#shellwords"](args)) do
    if arg == "--" then
      break -- GV splits at the first standalone -- before calling Git.
    end
    if skip_value then
      skip_value = false
    elseif
      vim.list_contains(
        { "--output-indicator-old", "--output-indicator-new", "--output-indicator-context" },
        arg:match("^[^=]+")
      )
    then
      return true
    else
      skip_value = options_with_text[arg]
    end
  end
  return false
end

function gv.run_with_args(handler, bang, count, first, last, args)
  local previous = custom_indicators
  custom_indicators = has_custom_indicators(args)
  local ok, err = pcall(vim.fn[handler], bang, count, first, last, args)
  custom_indicators = previous
  if not ok then
    error(err)
  end
end

function gv.setup_review_base_label()
  local command = vim.api.nvim_get_commands({}).GV
  if not command or command.definition ~= "call s:gv(<bang>0, <count>, <line1>, <line2>, <q-args>)" then
    return
  end
  -- GV has no log-argument hook. Keep its handler, range and completion, and
  -- retain the original argument boundaries while its FileType hook runs.
  local handler = ("<SNR>%d_gv"):format(command.script_id)
  vim.cmd(
    "command! -bang -nargs=* -range=0 -complete=customlist,fugitive#CompleteObject GV"
      .. " call v:lua.require'vimrc.plugins.gv'.run_with_args('"
      .. handler
      .. "', <bang>0, <count>, <line1>, <line2>, <q-args>)"
  )
end

local function has_review_base_ref(decorations)
  local refs = vim.split(decorations:match("^ %((.*)%)$") or "", ", ", { plain = true })
  return vim.tbl_contains(refs, "refs/worktree/review-base") or vim.tbl_contains(refs, "worktree/review-base")
end

local function hunk_line_cost(line, column, parents)
  local marker = line:byte(column)
  if marker == string.byte("\\") then
    return 0 -- Git's no-newline note does not consume a line from either file.
  end
  if parents == 1 then
    if marker == string.byte(" ") or #line == column - 1 then
      return 2 -- diff.suppressBlankEmpty can omit the space on a blank context line.
    elseif marker == string.byte("+") or marker == string.byte("-") then
      return 1
    end
    return
  end
  local prefix = line:sub(column, column + parents - 1)
  if #prefix ~= parents or not prefix:match("^[ +%-]+$") then
    return
  end
  local _, removed = prefix:gsub("%-", "")
  local _, unchanged = prefix:gsub(" ", "")
  -- A removal consumes only the marked parent lines. Other lines also consume a result line.
  return removed > 0 and removed or unchanged + 1
end

local function header_decorations(line, base, suffixes)
  local graph, sha, rest = line:match("^(.-)%d%d%d%d%-%d%d%-%d%d%s+([0-9a-f]+)(.*)$")
  if not sha or base:sub(1, #sha) ~= sha or (graph ~= "" and not graph:match("^[ |/\\_]*[*<>o=][ |/\\_.%-]* $")) then
    return
  end
  for _, suffix in ipairs(suffixes) do
    if rest:sub(-#suffix) == suffix then
      local decorations = rest:sub(1, -#suffix - 1)
      if decorations == "" or decorations:match("^ %(.*%)$") then
        return decorations, sha
      end
    end
  end
end

-- GV can include patches for the entire history. Only copy lines up to
-- the chunk containing the review base, keeping hunk state across reads.
local function buffer_lines(buf)
  local count = vim.api.nvim_buf_line_count(buf)
  local row, first, lines = 0, 0, {}
  return function()
    if row >= count then
      return
    end
    if row == first + #lines then
      first = row
      lines = vim.api.nvim_buf_get_lines(buf, first, math.min(first + 512, count), false)
    end
    row = row + 1
    return row, lines[row - first]
  end
end

local function refresh_review_base(indicators)
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
  local git_dir = vim.fn.FugitiveGitDir()
  local base = review_base.resolve(git_dir)
  -- Custom indicators can reuse standard markers, making the displayed hunk ambiguous.
  if not base or indicators then
    return base
  end

  -- Recognize the default header and a custom header that keeps the subject but omits the author.
  local suffixes = { " " .. base.summary, " " .. base.subject }
  -- matches_hash requires at least four hex digits, even in an old graph.
  local prefix = base.hash:sub(1, 4)
  local column, parents, remaining = 1, 1, 0
  for row, line in buffer_lines(buf) do
    if remaining > 0 then
      local cost = hunk_line_cost(line, column, parents)
      if not cost or cost > remaining then
        return base -- An unknown diff format cannot safely establish the next commit boundary.
      end
      remaining = remaining - cost
    else
      local graph, marker, ranges = line:match("^([ |/\\_.%-]*)(@@+) ([^@]+) %2")
      if marker then
        if indicators == nil then
          return base -- Without the original arguments, the hunk indicators are unknown.
        end
        column, parents = #graph + 1, #marker - 1
        for count in ranges:gmatch("[+-]%d+(,?%d*)") do
          remaining = remaining + (tonumber(count:sub(2)) or 1)
        end
      elseif line:find(prefix, 1, true) then
        local decorations, hash = header_decorations(line, base.hash, suffixes)
        if decorations and review_base.matches_hash(base, hash, git_dir) then
          if not has_review_base_ref(decorations) then
            vim.api.nvim_buf_set_extmark(buf, namespace, row - 1, 0, {
              virt_text = { { " (worktree/review-base)", "Special" } },
            })
          end
          return base, row
        end
      end
    end
  end
  return base
end

function gv.show_review_base()
  vim.b.gv_review_base_indicators = custom_indicators
  if custom_indicators then
    -- The graph cannot be annotated. Only an explicit jump needs the base for its warning.
    vim.api.nvim_buf_clear_namespace(0, namespace, 0, -1)
    return
  end
  refresh_review_base(custom_indicators)
end

function gv.jump_to_review_base()
  local base, row = refresh_review_base(vim.b.gv_review_base_indicators)
  if row then
    vim.cmd("normal! " .. row .. "G0")
  end
  return base, row
end

return gv
