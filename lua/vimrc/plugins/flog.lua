local flog = {}

local namespace = vim.api.nvim_create_namespace("vimrc_flog_review_base")

local function show_review_base(buf)
  vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
  local hash = vim.b[buf].flog_review_base_hash
  if not hash then
    return
  end
  local commit = vim.fn["flog#floggraph#commit#GetByHash"](hash)
  if not commit.line or commit.hash ~= hash then
    return
  end
  local refs = vim.split(commit.refs, ", ", { plain = true })
  if vim.tbl_contains(refs, "refs/worktree/review-base") or vim.tbl_contains(refs, "worktree/review-base") then
    return
  end
  vim.api.nvim_buf_set_extmark(buf, namespace, commit.line - 1, 0, {
    virt_text = { { " (worktree/review-base)", "Special" } },
  })
end

local function graph_hash(base, git_dir)
  local index = vim.fn["flog#floggraph#commit#GetIndexByHash"]
  if index(base.short) >= 0 then
    return base.short
  end

  -- Flog can use --abbrev independently of the repository default.
  for length = #base.hash, 4, -1 do
    local hash = base.hash:sub(1, length)
    if index(hash) >= 0 then
      if length >= #base.short then
        return hash
      end
      -- A shorter prefix in an old graph may have become ambiguous.
      local args = { "git", "--git-dir", git_dir, "rev-parse", "--verify", hash }
      local result = vim.system(args, { text = true }):wait()
      if result.code == 0 and vim.trim(result.stdout) == base.hash then
        return hash
      end
      return
    end
  end
end

local function refresh_review_base(buf)
  local git_dir = vim.fn["flog#backend#GetGitDir"]()
  local base = require("vimrc.review_base").resolve(git_dir)
  local hash = base and graph_hash(base, git_dir)
  vim.b[buf].flog_review_base_hash = hash
  show_review_base(buf)
  return base, hash
end

function flog.jump_to_review_base()
  local base, hash = refresh_review_base(vim.api.nvim_get_current_buf())
  return base, hash and vim.fn["flog#floggraph#nav#JumpToCommit"](hash)[1]
end

function flog.setup_review_base_label()
  local group = vim.api.nvim_create_augroup("vimrc_flog_review_base", { clear = true })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "FlogUpdate",
    callback = function(event)
      if vim.bo[event.buf].filetype ~= "floggraph" then
        return
      end
      refresh_review_base(event.buf)
    end,
  })
  -- Flog can redraw the existing commit list without firing FlogUpdate.
  vim.api.nvim_create_autocmd("TextChanged", {
    group = group,
    callback = function(event)
      if vim.bo[event.buf].filetype == "floggraph" then
        show_review_base(event.buf)
      end
    end,
  })
end

return flog
