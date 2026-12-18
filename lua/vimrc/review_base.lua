local review_base = {}

function review_base.resolve(git_dir)
  if git_dir == "" then
    return
  end

  local args = {
    "git",
    "--git-dir",
    git_dir,
    "show",
    "--no-patch",
    "--no-notes",
    "--no-show-signature",
    "--format=%H%n%h%n%s%n%s (%an)",
    "refs/worktree/review-base^{commit}",
  }
  local result = vim.system(args, { text = true }):wait()
  if result.code ~= 0 then
    return
  end
  local base, short, subject, summary = vim.trim(result.stdout):match("^([0-9a-f]+)\n([0-9a-f]+)\n([^\n]*)\n(.+)$")
  if base then
    return { hash = base, short = short, subject = subject, summary = summary }
  end
end

function review_base.map_jump(jump)
  vim.keymap.set("n", "<Leader>rj", function()
    local base, row = jump()
    if not base then
      vim.notify("Cannot resolve worktree/review-base", vim.log.levels.WARN)
    elseif not row or row < 1 then
      vim.notify("Cannot locate worktree/review-base (" .. base.short .. ") in this graph", vim.log.levels.WARN)
    else
      vim.cmd("normal! zvzz")
      vim.api.nvim_echo({
        { "worktree/review-base → " .. base.short, "Special" },
        { " " .. base.subject },
      }, false, {})
    end
  end, { buffer = true, desc = "Jump to worktree/review-base" })
end

return review_base
