local flog = {}

function flog.setup_review_base_label()
  local group = vim.api.nvim_create_augroup("vimrc_flog_review_base", { clear = true })
  local namespace = vim.api.nvim_create_namespace("vimrc_flog_review_base")

  local function show_review_base(buf)
    vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
    local hash = vim.b[buf].flog_review_base_hash
    if not hash then
      return
    end
    local commit = vim.fn["flog#floggraph#commit#GetByHash"](hash)
    if not commit.line then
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

  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "FlogUpdate",
    callback = function(event)
      if vim.bo[event.buf].filetype ~= "floggraph" then
        return
      end
      local git_dir = vim.fn["flog#backend#GetGitDir"]()
      local args =
        { "git", "--git-dir", git_dir, "rev-parse", "--short", "--verify", "refs/worktree/review-base^{commit}" }
      local result = vim.system(args, { text = true }):wait()
      vim.b[event.buf].flog_review_base_hash = result.code == 0 and vim.trim(result.stdout) or nil
      show_review_base(event.buf)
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
