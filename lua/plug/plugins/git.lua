local choose = require("vimrc.choose")
local utils = require("vimrc.utils")

local git = {
  -- vim-fugitive
  {
    "tpope/vim-fugitive",
    event = { "VeryLazy" },
    config = function()
      require("vimrc.plugins.fugitive").setup()

      -- HACK: Add GBrowse command to load fugitive :GBrowse plugins and open
      local original_gbrowse_opts = vim.api.nvim_get_commands({})["GBrowse"]
      original_gbrowse_opts.complete = original_gbrowse_opts.complete .. "," .. original_gbrowse_opts.complete_arg
      original_gbrowse_opts.range = true
      local gbrowse_opts = utils.table_filter_keys(
        original_gbrowse_opts,
        { "bang", "bar", "complete", "keepscript", "nargs", "range", "register" }
      )
      vim.api.nvim_create_user_command("GBrowse", function(opts)
        vim.api.nvim_create_autocmd("User", {
          pattern = "LazyLoad",
          once = true,
          callback = function()
            vim.api.nvim_create_user_command("GBrowse", original_gbrowse_opts.definition, gbrowse_opts)
            -- TODO: Perfectly simulate :GBrowse command
            -- Currently, it will open file with current commit sha even though it's on HEAD.
            vim.cmd((opts.line1 ~= 0 and opts.line1 .. "," .. opts.line2 or "") .. "GBrowse " .. opts.args)
          end,
        })

        require("lazy").load({ plugins = { "fugitive-gitlab.vim", "vim-fubitive", "vim-rhubarb" } })
      end, gbrowse_opts)
    end,
  },
  {
    "shumphrey/fugitive-gitlab.vim",
    dependencies = { "tpope/vim-fugitive" },
    lazy = true,
  },
  {
    "tommcdo/vim-fubitive",
    dependencies = { "tpope/vim-fugitive" },
    lazy = true,
  },
  {
    "tpope/vim-rhubarb",
    dependencies = { "tpope/vim-fugitive" },
    lazy = true,
  },

  {
    "junegunn/gv.vim",
    dependencies = { "tpope/vim-fugitive" },
    cmd = { "GV", "GVA", "GVD", "GVDA", "GVDE", "GVEA" },
    keys = {
      { "<Space>gv", ":call vimrc#gv#open({})<CR>", desc = "GV open" },
      {
        "<Space>gV",
        ":call vimrc#gv#open({'all': v:true})<CR>",
        desc = "GV open all branches",
      },
      {
        "<Leader>gv",
        ":call vimrc#gv#show_file('%', {})<CR>",
        desc = "GV show current file",
      },
      {
        "<Leader>gV",
        ":call vimrc#gv#show_file('%', {'author': g:company_domain})<CR>",
        desc = "GV show current file with company domain",
      },
      {
        "<Leader>g<C-V>",
        ":call vimrc#gv#show_file('%', {'author': g:company_email})<CR>",
        desc = "GV show current file with company email",
      },
    },
    config = function()
      vim.cmd([[command! -bang -nargs=* GVA GV<bang> --all <args>]])

      -- GV with company filter
      -- TODO: Add complete function, need to get gv.vim script id to use
      -- s:gvcomplete as complete function
      vim.cmd("command! -nargs=* GVD  GV --author=" .. (vim.g.company_domain or "") .. " <args>")
      vim.cmd("command! -nargs=* GVDA GV --author=" .. (vim.g.company_domain or "") .. " --all <args>")
      vim.cmd("command! -nargs=* GVE  GV --author=" .. (vim.g.company_email or "") .. " <args>")
      vim.cmd("command! -nargs=* GVEA GV --author=" .. (vim.g.company_email or "") .. " --all <args>")
    end,
  },

  {
    "rbong/vim-flog",
    dependencies = { "tpope/vim-fugitive" },
    cmd = {
      "Flog",
      "Floga",
      "Flogd",
      "Flogda",
      "Floge",
      "Flogea",
      "Flogsplit",
      "Floggit",
    },
    keys = {
      { "<Space>gf", ":call vimrc#flog#open({})<CR>", desc = "Flog open" },
      {
        "<Space>gF",
        ":call vimrc#flog#open({'all': v:true})<CR>",
        desc = "Flog open all branches",
      },
      {
        "<Leader>gf",
        ":call vimrc#flog#show_file('%', {})<CR>",
        desc = "Flog show current file",
      },
      {
        "<Leader>gF",
        ":call vimrc#flog#show_file('%', {'author': g:company_domain})<CR>",
        desc = "Flog show current file with company domain",
      },
      {
        "<Leader>g<C-F>",
        ":call vimrc#flog#show_file('%', {'author': g:company_email})<CR>",
        desc = "Flog show current file with company email",
      },
    },
    config = function()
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

      -- TODO: Require terminal emulator to be either kitty or using "Flog Symbols" font.
      -- Need to add a way to let terminal emulator to notify that it's supported.
      -- Ref: https://github.com/rbong/vim-flog/issues/135
      -- vim.g.flog_enable_extended_chars = 1

      -- TODO: Raise "max_count" to 10000 as vim-flog v3 has performance improvement?

      vim.cmd([[command! -nargs=* Floga Flog -all <args>]])

      -- GV with company filter
      vim.cmd(
        "command! -complete=customlist,flog#complete -nargs=* Flogd  Flog -author="
          .. (vim.g.company_domain or "")
          .. " <args>"
      )
      vim.cmd(
        "command! -complete=customlist,flog#complete -nargs=* Flogda Flog -author="
          .. (vim.g.company_domain or "")
          .. " -all <args>"
      )
      vim.cmd(
        "command! -complete=customlist,flog#complete -nargs=* Floge  Flog -author="
          .. (vim.g.company_email or "")
          .. " <args>"
      )
      vim.cmd(
        "command! -complete=customlist,flog#complete -nargs=* Flogea Flog -author="
          .. (vim.g.company_email or "")
          .. " -all <args>"
      )
    end,
  },

  {
    "lewis6991/gitsigns.nvim",
    cond = not utils.is_light_vim_mode(),
    event = { "BufReadPre", "BufNewFile" },
    dependencies = { "nvim-lua/plenary.nvim" },
    config = function()
      require("vimrc.plugins.gitsigns").setup()

      -- TODO: Move to gruvbox.nvim config
      -- ref: GruvboxFg4
      vim.cmd([[highlight GitSignsCurrentLineBlame ctermfg=243 guifg=#7c6f64]])
    end,
  },

  {
    "codeindulgence/vim-tig",
    cmd = { "Tig" },
    keys = {
      -- Add '' to open tig main view
      { [[\tr]], [[:Tig ''<CR>]], desc = "Tig - open main view" },
      { [[\tt]], [[:tabnew <Bar> Tig ''<CR>]], desc = "Tig - open main view in tab" },
      { [[\ts]], [[:new    <Bar> Tig ''<CR>]], desc = "Tig - open main view in split" },
      { [[\tv]], [[:vnew   <Bar> Tig ''<CR>]], desc = "Tig - open main view in vertical split" },

      -- Add non-follow version as --follow will include many merge commits
      { [[\tl]], [[:TigLogFileSplit!<CR>]], desc = "Tig - open log view for current file without follow in split" },
      { [[\tL]], [[:TigLogFileSplit! --follow<CR>]], desc = "Tig - open log view for current file in split" },
      {
        [[\t<C-L>]],
        [[:execute 'TigLogSplit! $(git log --format=format:%H --follow -- ' . expand('%:p') . ')'<CR>]],
        desc = "Tig - open log view",
      },
    },
    dependencies = { "rbgrouleff/bclose.vim" },
    config = function()
      require("vimrc.plugins.tig").setup()
    end,
  },

  -- NOTE: Use fork as original diffview.nvim is not maintained since 2024
  {
    "dlyongemallo/diffview.nvim",
    cmd = { "DiffviewOpen", "DiffviewFileHistory", "DiffviewReview" },
    keys = {
      {
        "<Space>gd",
        function()
          if next(require("diffview.lib").views) == nil then
            vim.cmd([[DiffviewOpen]])
          else
            vim.cmd([[DiffviewClose]])
          end
        end,
        desc = "Diffview toggle",
      },
      { "<Space>gD", [[<Cmd>DiffviewOpen<CR>]], desc = "Diffview open" },

      -- TODO: Add mapping for author filter & current file
      { "<Space>gh", "<Cmd>DiffviewFileHistory<CR>", desc = "Diffview file history" },
      { "<Space>gH", "<Cmd>DiffviewFileHistory --all<CR>", desc = "Diffview file history all branches" },
      { "<Leader>gh", "<Cmd>DiffviewFileHistory %<CR>", desc = "Diffview file history" },
    },
    config = function()
      local actions = require("diffview.actions")
      local diffview = require("vimrc.plugins.diffview")
      local other_diff = { "n", "<Leader>oo", diffview.open_other_diff, { desc = "Jump to paired diff" } }
      local pick_diff = { "n", "<Leader>of", diffview.pick_file, { desc = "Find Diffview files" } }
      require("diffview").setup({
        file_panel = {
          win_config = {
            width = vim.g.left_sidebar_width,
          },
        },
        keymaps = {
          view = {
            ["gl"] = false,
            { "n", "gL", actions.toggle_lfs_smudge, { desc = "Toggle git-LFS smudge" } },
            other_diff,
            pick_diff,
          },
          file_panel = {
            ["gl"] = false,
            { "n", "gL", actions.toggle_lfs_smudge, { desc = "Toggle git-LFS smudge" } },
            other_diff,
            pick_diff,
          },
        },
      })

      vim.cmd([[augroup diffview_settings]])
      vim.cmd([[  autocmd!]])
      -- diffview.nvim use nvim_buf_set_name() to change buffer name to
      -- corresponding file, so use BufFilePost event
      -- diffview buffer pattern: "^diffview/(\d+_)?(\w{7})_.*$"
      --                                     ^index ^sha    ^filename
      vim.cmd(
        [[  autocmd BufFilePost diffview/\(\d\\\{1,\}_\)\\\{0,1\}\w\\\{7\}_* call vimrc#diffview#buffer_mappings()]]
      )
      vim.cmd([[augroup END]])

      vim.api.nvim_create_user_command("DiffviewReview", function()
        vim.cmd.DiffviewOpen("refs/worktree/review-base..HEAD")
      end, {})
    end,
  },

  {
    "TimUntersberger/neogit",
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-telescope/telescope.nvim",
      "dlyongemallo/diffview.nvim",
    },
    cmd = { "Neogit" },
    keys = {
      { "<Leader>gn", "<Cmd>Neogit<CR>", desc = "Neogit" },
      {
        "<Leader>gN",
        function()
          require("neogit").open({ kind = "vsplit_left" })
        end,
        desc = "Neogit",
      },
    },
    config = function()
      require("neogit").setup({
        integrations = {
          telescope = true,
          diffview = true,
        },
      })
    end,
  },

  {
    "akinsho/git-conflict.nvim",
    cmd = { "GitConflictRefresh", "GitConflictNextConflict", "GitConflictPrevConflict" },
    keys = {
      { "<Leader>cr", [[<Cmd>GitConflictRefresh<CR>]], desc = "Git conflict - refresh" },
      { "<Leader>co", "<Plug>(git-conflict-ours)", desc = "Git conflict - choose ours" },
      { "<Leader>ct", "<Plug>(git-conflict-theirs)", desc = "Git conflict - choose theirs" },
      { "<Leader>cb", "<Plug>(git-conflict-both)", desc = "Git conflict - choose both" },
      { "<Leader>c0", "<Plug>(git-conflict-none)", desc = "Git conflict - choose none" },

      -- TODO: Use [x, ]x and handle conflict with unimpaired
      { "[v", "<Plug>(git-conflict-prev-conflict)", desc = "Git conflict - prev conflict" },
      { "]v", "<Plug>(git-conflict-next-conflict)", desc = "Git conflict - next conflict" },
    },
    config = function()
      require("git-conflict").setup({
        default_mappings = false,
      })
    end,
  },

  -- GitLab
  {
    -- NOTE: Use our fork to pass the auth token through the environment instead of the
    -- server's command-line arguments, which every user can read via ps.
    -- Ref: https://github.com/harrisoncramer/gitlab.nvim/issues/583
    -- "harrisoncramer/gitlab.nvim",
    -- branch = "develop",
    "mars90226/gitlab.nvim",
    branch = "develop",
    cond = choose.is_enabled_plugin("gitlab.nvim"),
    dependencies = {
      "MunifTanjim/nui.nvim",
      "nvim-lua/plenary.nvim",
      "dlyongemallo/diffview.nvim",
      -- Defined in file_explorer.lua
      -- "folke/snacks.nvim", -- Recommended but not required. Better UI for pickers.
      "nvim-tree/nvim-web-devicons", -- Recommended but not required. Icons in discussion tree.
    },
    build = function()
      require("gitlab.server").build(true)
    end, -- Builds the Go binary
    -- TODO: Fill complete gitlab.nvim keys
    keys = { "gls", "glS", "glc", "glrc", "glo" },
    config = function()
      require("vimrc.plugins.gitlab").setup()
    end,
  },
}

return git
