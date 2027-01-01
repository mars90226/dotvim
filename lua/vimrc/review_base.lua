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

function review_base.matches_hash(base, hash, git_dir)
  if not vim.startswith(base.hash, hash) or #hash < 4 then
    return false
  end
  if #hash >= #base.short then
    return true
  end
  -- An older graph may predate another object with the same abbreviated ID.
  local args = { "git", "--git-dir", git_dir, "rev-parse", "--disambiguate=" .. hash }
  local result = vim.system(args, { text = true }):wait()
  return result.code == 0 and vim.trim(result.stdout) == base.hash
end

local function fit_text(text, width)
  if width <= 0 then
    return ""
  end
  if vim.fn.strdisplaywidth(text) <= width then
    return text
  end
  local limit = width - vim.fn.strdisplaywidth("…")
  if limit <= 0 then
    return ""
  end
  local prefix = vim.fn.strcharpart(text, 0, limit, true)
  if vim.fn.strdisplaywidth(prefix) <= limit then
    return prefix .. "…"
  end

  -- Wide characters can overflow the cell budget even after truncating by character count.
  local low, high = 0, limit - 1
  while low < high do
    local mid = math.ceil((low + high) / 2)
    if vim.fn.strdisplaywidth(vim.fn.strcharpart(text, 0, mid, true)) <= limit then
      low = mid
    else
      high = mid - 1
    end
  end
  return vim.fn.strcharpart(text, 0, low, true) .. "…"
end

local function echo_base(base)
  local prefix = "worktree/review-base → " .. base.short
  local width = vim.v.echospace
  if vim.fn.strdisplaywidth(prefix) > width then
    prefix = fit_text(base.short, width)
  end

  local available = width - vim.fn.strdisplaywidth(prefix) - 1
  local subject = fit_text(base.subject:gsub("\t", " "), available)
  vim.api.nvim_echo({ { prefix, "Special" }, { subject ~= "" and " " .. subject or "" } }, false, {})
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
