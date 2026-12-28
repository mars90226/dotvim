-- Run with just test_reader. Each scenario starts before VimEnter in a fresh process.
assert(vim.v.errmsg == "", vim.v.errmsg)
local lazy = require("lazy.core.config")
assert(lazy.options.install.missing == false, "test must not install shared plugins")
assert(lazy.options.lockfile == vim.env.HOME .. "/lazy-lock.json", "test must use a private lockfile")
for name, plugin in pairs(lazy.plugins) do
  assert(plugin._.installed, "Missing installed plugin: " .. name)
end

local loaded = require("vimrc.plugins.lazy").is_loaded
local scenario = assert(vim.env.READER_CASE):gsub("^limited%-", "")
local limited = require("vimrc.check").is_resource_limited()
if vim.startswith(vim.env.READER_CASE, "limited-") then
  assert(limited, "expected resource-limited configuration")
end
local root = vim.fn.stdpath("state") .. "/" .. vim.env.READER_CASE
local vault = root .. (scenario == "note.md" and "/projects[1]" or "/notes")
local workspace_name = "test"
if scenario == "default-vault" then
  vault = vim.env.HOME .. "/notes"
  workspace_name = "notes"
end
vim.fn.mkdir(vault .. "/sub", "p")
vim.fn.mkdir(root .. "/projects1", "p")
local path = vault
if scenario == "dynamic" then
  path = function()
    return vim.fs.root(0, "sub")
  end
elseif scenario == "symlink" or scenario == "alias-note" then
  local alias = root .. "/alias"
  assert(vim.uv.fs_symlink(vault, alias, { dir = true }))
  if scenario == "symlink" then
    path = alias
  end
elseif scenario == "marker" then
  vim.fn.mkdir(root .. "/shared", "p")
  assert(vim.uv.fs_symlink(root .. "/shared", vault .. "/.obsidian", { dir = true }))
  path = vault .. "/sub"
elseif scenario == "parent" or scenario == "strict" then
  vim.fn.mkdir(vault .. "/.obsidian", "p")
  path = vault .. "/sub"
end
if scenario == "default-vault" then
  -- Keep local workspaces out of this test even when the checkout has a private config.
  package.loaded["secret.obsidian"] = nil
  package.preload["secret.obsidian"] = function()
    error("no custom Obsidian workspaces")
  end
else
  package.loaded["secret.obsidian"] = {
    workspaces = { { name = "test", path = path, strict = scenario == "strict" } },
  }
end

local function edit(file)
  vim.cmd.edit(vim.fn.fnameescape(file))
end

local function pass()
  print("PASS: reader " .. vim.env.READER_CASE)
  vim.cmd("qa!")
end

if scenario == "main" then
  edit(root .. "/draft.md")
  assert(loaded("obsidian.nvim") and loaded("nvim-lspconfig") and loaded("grapple.nvim"))
  assert(require("grapple").app().settings.scope == "git_branch")
  assert(#vim.api.nvim_get_autocmds({ group = "obsidian_setup" }) > 0)
  vim.lsp.config("reader_test", {})
  assert(vim.lsp.config.reader_test.on_attach == require("vimrc.lsp").servers["*"].on_attach)
  return pass()
end

assert(require("vimrc.utils").is_reader_mode())
if scenario == "rust" then
  assert(not loaded("rustaceanvim") and not loaded("mason.nvim") and not loaded("codesettings.nvim"))
  if limited then
    assert(not lazy.plugins.rustaceanvim)
  else
    local project = root .. "/rust"
    vim.fn.mkdir(project .. "/.vscode", "p")
    assert(vim.fn.writefile({ '{"rust-analyzer.procMacro.enable":false}' }, project .. "/.vscode/settings.json") == 0)
    local bin = vim.fn.stdpath("data") .. "/mason/bin"
    vim.fn.mkdir(bin, "p")
    local analyzer = bin .. "/rust-analyzer"
    assert(vim.uv.fs_symlink(vim.v.progpath, analyzer))
    local source = project .. "/main.rs"
    assert(vim.fn.writefile({ "fn main() {}" }, source) == 0)
    -- Keep FileType and the Rust ftplugin in charge of startup. Requiring Rust modules here would load them early.
    vim.lsp.config("rust-analyzer", { lspmux = { enable = false } })
    package.loaded["rustaceanvim.cargo"] = {
      get_config_root_dir = function(_, file, callback)
        assert(file == source)
        callback(project)
      end,
    }
    local client
    vim.lsp.start = function(opts)
      client = opts
    end
    edit(source)
    assert(vim.bo.filetype == "rust" and loaded("rustaceanvim") and loaded("mason.nvim"))
    assert(client and client.name == "rust-analyzer", "opening main.rs did not start Rust LSP")
    assert(client.cmd[1] == analyzer, "Rust must use the Mason executable")
    assert(client.settings["rust-analyzer"].procMacro.enable == false, "missing Rust project settings")
    assert(client.before_init == require("vimrc.lsp").servers["*"].before_init, "missing common before_init")
    require("rustaceanvim.config.internal").dap.autoload_configurations = false
    client.on_attach({ server_capabilities = {} }, vim.api.nvim_get_current_buf())
    for _, key in ipairs({ "gd", "gR", "coi" }) do
      assert(vim.fn.maparg(key, "n", false, true).buffer == 1, "missing Rust mapping: " .. key)
    end
    assert(loaded("codesettings.nvim") and not loaded("nvim-lspconfig"))
  end
  return pass()
end

if scenario == "existing-draft" then
  assert(vim.fn.writefile({ "existing prompt" }, root .. "/draft.md") == 0)
elseif scenario ~= "draft" and scenario ~= "tags" then
  edit(root .. "/projects1/outside.md")
  assert(not loaded("obsidian.nvim"), "similar directory matched the vault")
  local note = vault .. "/sub/note.md"
  if scenario == "parent" or scenario == "strict" or scenario == "marker" then
    note = vault .. "/sibling.md"
  elseif scenario == "alias-note" then
    note = root .. "/alias/sub/new.md"
  elseif scenario == "note.markdown" then
    note = vault .. "/sub/note.markdown"
  end
  if scenario == "note.markdown" or scenario == "symlink" then
    assert(vim.fn.writefile({ "existing note" }, note) == 0)
  end
  edit(note)
  if scenario == "strict" then
    assert(not loaded("obsidian.nvim"), "strict workspace included a sibling")
    edit(vault .. "/sub/new.md")
  end
  assert(vim.b.obsidian_buffer and Obsidian.workspace.name == workspace_name, "missing vault attachment")
  if scenario == "note.md" then
    local opts = Obsidian.opts
    assert(opts.notes_subdir == "pages", "unexpected Obsidian notes directory")
    assert(opts.daily_notes.folder == "journals", "unexpected Obsidian daily notes directory")
    assert(opts.daily_notes.template == "pages/templates/daily.md", "unexpected Obsidian daily note template")
    assert(opts.legacy_commands == false, "Obsidian legacy commands should be disabled")
  end
  return pass()
end

edit(root .. "/draft.md")
assert(vim.bo.filetype == "markdown")
for _, name in ipairs({
  "nvim-lspconfig",
  "mason.nvim",
  "blink.cmp",
  "LuaSnip",
  "obsidian.nvim",
  "grapple.nvim",
  "telescope.nvim",
}) do
  assert(not loaded(name), name .. " loaded before VimEnter")
end

if scenario == "existing-draft" then
  assert(vim.api.nvim_get_current_line() == "existing prompt")
  return pass()
end

if scenario == "tags" then
  vim.cmd("Grapple toggle_tags")
  assert(loaded("grapple.nvim") and not loaded("telescope.nvim"))
  vim.cmd("Grapple toggle_tags")
  if limited then
    assert(not lazy.plugins["telescope.nvim"])
    return pass()
  end
  vim.cmd("Telescope grapple tags")
  assert(vim.bo.filetype == "TelescopePrompt")
  return pass()
end

assert(scenario == "draft")
vim.api.nvim_create_autocmd("TextChangedI", {
  callback = vim.schedule_wrap(function()
    local line = vim.api.nvim_get_current_line()
    if line == "cxr" then
      -- Blink schedules keymap setup after selecting the matcher.
      local ready = vim.wait(3000, function()
        return vim.startswith(vim.fn.maparg("<CR>", "i", false, true).desc or "", "blink.cmp")
      end)
      local config = require("blink.cmp.config")
      local use_luasnip = not limited
      local preset = use_luasnip and "luasnip" or "default"
      if
        not ready
        or config.fuzzy.implementation ~= "lua"
        or loaded("LuaSnip") ~= use_luasnip
        or loaded("nvim-lspconfig")
        or config.snippets.preset ~= preset
      then
        print("Reader completion did not initialize correctly")
        vim.cmd("cquit 1")
      end
      local cmp = require("blink.cmp")
      cmp.show({ initial_selected_item_idx = 1 })
      local selected = vim.wait(3000, function()
        if not cmp.is_menu_visible() then
          return false
        end
        for index, item in ipairs(cmp.get_items()) do
          if item.source_id == "snippets" and item.label == "cxr" then
            local current = cmp.get_selected_item_idx() or 0
            if current == index then
              return true
            end
            local select = current < index and cmp.select_next or cmp.select_prev
            select({ count = math.abs(index - current), auto_insert = false })
            return false
          end
        end
        return false
      end)
      if not selected then
        print("Missing cxr completion")
        vim.cmd("cquit 1")
      end
      vim.api.nvim_input("<CR>")
    elseif line == "Codex review: " then
      pass()
    end
  end),
})
vim.schedule(function()
  vim.api.nvim_input("icxr")
end)
