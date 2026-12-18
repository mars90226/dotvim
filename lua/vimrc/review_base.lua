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

local function echo_base(base)
  local prefix = "worktree/review-base → " .. base.short
  local width = vim.v.echospace
  if vim.fn.strdisplaywidth(prefix) > width then
    prefix = base.short
  end

  local subject = " " .. base.subject:gsub("\t", " ")
  local available = width - vim.fn.strdisplaywidth(prefix)
  if vim.fn.strdisplaywidth(subject) > available then
    local limit = available - vim.fn.strdisplaywidth("…")
    if limit <= 1 then
      subject = ""
    else
      local count = limit
      while vim.fn.strdisplaywidth(vim.fn.strcharpart(subject, 0, count, true)) > limit do
        count = count - 1
      end
      subject = vim.fn.strcharpart(subject, 0, count, true) .. "…"
    end
  end
  vim.api.nvim_echo({ { prefix, "Special" }, { subject } }, false, {})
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
      echo_base(base)
    end
  end, { buffer = true, desc = "Jump to worktree/review-base" })
end

return review_base
