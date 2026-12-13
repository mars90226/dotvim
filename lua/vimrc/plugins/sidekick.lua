local sidekick = {}

local review_unique_instructions = [[請用繁體中文回答，忽略 agent plan。

請先確認目前的 HEAD 等於指定的 head SHA，再用 `glab mr view --comments`（不指定編號，使用目前 branch 對應的 MR）讀取討論。若 HEAD 已變更，請先回報並跟我確認 MR 編號。
若本對話已 review 過同一個 MR，請接續該 MR 的審查脈絡，以本輪固定範圍為準。
若 MR 討論或本對話中有本次指定範圍內的既有 review 意見，逐項依目前程式與 MR 討論重新確認：
- 已修正或 MR 明確決定不修：排除。
- 仍成立、尚未修正且未決定不修：保留在本次報告，標示「既有未解決」。
- 無法確認：列出待確認原因，不得默認已解決。

若沒有既有 review 意見，直接進行本次 review，不必尋找或要求提供前次結果。

曾出現在本對話、前次 AI review 或其他 reviewer 報告中，不是排除理由。
這項要求優先於 review skill 排除 already-known findings 的預設。
同根因問題只合併一次；報告須涵蓋新增問題及既有未解決問題。

若 MR 已 merged 或 closed，請先跟我確認。]]

sidekick.prompts = {
  git_branch = "{git_branch}",
  git_branch_selected = "{git_branch_selected}",
  review_from_base = "/review {review_scope}\n請用繁體中文回答",
  review_unique = "/review {review_scope}\n\n" .. review_unique_instructions,
  review_unique_instructions = review_unique_instructions,
  rebase_from_base = "請重新 rebase 指定範圍內的 commit。\n{review_scope}\n執行前請確認目前的 HEAD 仍等於範圍的 head SHA。",
  chinese = "請用繁體中文回答",
}

local selected_git_branch

sidekick.create_new_tools = function(name, ...)
  local sidekick_config = require("sidekick.config")
  local tool = { cmd = { ... } }
  sidekick_config.cli.tools[name] = tool
end

local function git(cwd, args)
  local result = vim.system(vim.list_extend({ "git" }, args), { cwd = cwd, text = true }):wait()
  if result.code ~= 0 then
    return nil
  end
  return vim.trim(result.stdout)
end

sidekick.review_scope = function(ctx)
  local revisions = git(ctx.cwd, { "rev-parse", "refs/worktree/review-base^{commit}", "HEAD^{commit}" })
  if not revisions then
    return false
  end
  local base, head = revisions:match("^([0-9a-f]+)\n([0-9a-f]+)$")
  if not base then
    return false
  end
  return ("`worktree/review-base..@`。本輪以固定範圍 `%s..%s` 為準。"):format(base, head)
end

sidekick.current_git_branch = function(ctx)
  local cwd = ctx and ctx.cwd or vim.fn.getcwd(0)
  local branch = git(cwd, { "branch", "--show-current" })
  if branch and branch ~= "" then
    return branch
  end

  local commit = git(cwd, { "rev-parse", "--short", "HEAD" })
  if commit and commit ~= "" then
    return "detached HEAD @ " .. commit
  end

  return false
end

sidekick.get_selected_git_branch = function()
  return selected_git_branch or false
end

local function branch_from_item(item)
  if not item then
    return nil
  end
  if item.branch and item.branch ~= "" then
    return item.branch
  end
  if item.commit and item.commit ~= "" then
    return item.commit
  end
end

sidekick.send_git_branch_from_picker = function(picker)
  local item = picker:selected({ fallback = true })[1]
  local branch = branch_from_item(item)
  picker:close()

  if not branch then
    return
  end

  selected_git_branch = branch
  require("sidekick.cli").send({ msg = branch })
end

sidekick.select_git_branch = function(opts)
  opts = opts or {}
  local context = require("sidekick.cli.context").ctx()

  Snacks.picker.git_branches({
    all = opts.all ~= false,
    cwd = context.cwd,
    confirm = sidekick.send_git_branch_from_picker,
  })
end

sidekick.quit_with_attached_agents = function()
  require("vimrc.plugins.sidekick.quit")()
end

return sidekick
