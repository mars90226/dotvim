local choose = require("vimrc.choose")
local utils = require("vimrc.utils")

local file_navigation = {
  -- Sources
  -- TODO: Raise neomru limit
  {
    "Shougo/neomru.vim",
    config = function()
      vim.g["neomru#do_validate"] = 0
      vim.g["neomru#update_interval"] = 60 -- NOTE: 60 seconds
    end,
  },
  -- Yank
  {
    "gbprod/yanky.nvim",
    cond = not utils.is_light_vim_mode(),
    -- TODO: Only lazy load in WSL
    event = { "FocusLost", "CursorHold", "CursorHoldI" },
    keys = {
      {
        "<Space>py",
        mode = { "n", "x" },
        function()
          Snacks.picker.yanky()
        end,
        desc = "Open Yank History",
      },
    },
    config = function()
      require("yanky").setup({
        system_clipboard = {
          -- Avoid clipboard reads on focus changes when X11/SSH access is slow or unavailable.
          -- Explicit clipboard copy/paste still works; external copies won't enter history automatically.
          sync_with_ring = false,
        },
        highlight = {
          on_put = false,
          on_yank = false,
        },
      })

      if choose.is_enabled_plugin("telescope.nvim") then
        require("telescope").load_extension("yank_history")

        vim.keymap.set("n", [[<Space>tn]], [[<Cmd>Telescope yank_history<CR>]], { desc = "Telescope yank_history" })
      end
    end,
  },

  -- Finders
  -- fzf
  -- fzf#install() only install binary
  -- TODO: This install fzf inside lazy.nvim plugin folder
  -- Need to change corresponding script that try to use fzf in ~/.fzf
  {
    "junegunn/fzf",
    build = function()
      vim.fn["fzf#install"]()
    end,
    config = function()
      require("vimrc.plugins.fzf").setup()
    end,
  },
  "junegunn/fzf.vim",
  "stsewd/fzf-checkout.vim",

  -- telescope.nvim
  {
    "nvim-telescope/telescope.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    cmd = utils.is_reader_mode() and "Telescope" or nil,
    event = { "VeryLazy" },
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-telescope/telescope-symbols.nvim",
    },
    config = function()
      require("vimrc.plugins.telescope").setup()
    end,
  },
  {
    "nvim-telescope/telescope-file-browser.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    keys = {
      {
        "<Space>t0",
        [[<Cmd>Telescope file_browser<CR>]],
        desc = "Telescope file_browser",
      },
      {
        "<Space>t)",
        [[<Cmd>execute 'Telescope file_browser path='.expand('%:h')<CR>]],
        desc = "Telescope file_browser in current file folder",
      },
    },
    config = function()
      require("telescope").load_extension("file_browser")
    end,
  },
  {
    "nvim-telescope/telescope-project.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    -- TODO: May need to adjust key mapping as used for project bookmark
    keys = {
      { "<Space>t<C-P>", [[<Cmd>Telescope project<CR>]], desc = "Telescope project" },
    },
    config = function()
      require("telescope").load_extension("project")
    end,
  },
  {
    "jvgrootveld/telescope-zoxide",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    keys = {
      { "<Space>tz", [[<Cmd>Telescope zoxide list<CR>]], desc = "Telescope zoxide list" },
    },
    config = function()
      require("telescope").load_extension("zoxide")
    end,
  },
  {
    "sudormrfbin/cheatsheet.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    cmd = { "Cheatsheet", "CheatsheetEdit" },
    keys = {
      { "<Leader><Tab><Tab>", [[<Cmd>Cheatsheet<CR>]], desc = "Cheatsheet" },
    },
  },
  {
    "TC72/telescope-tele-tabby.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    keys = {
      { "<Space>tw", [[<Cmd>Telescope tele_tabby list<CR>]], desc = "Telescope tele-tabby list" },
    },
    config = function()
      require("telescope").load_extension("tele_tabby")
    end,
  },
  {
    "nvim-telescope/telescope-live-grep-args.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    keys = {
      { "<Space>tI", [[<Cmd>Telescope live_grep_args<CR>]], desc = "Telescope live_grep_args" },
    },
    config = function()
      require("telescope").load_extension("live_grep_args")
    end,
  },
  -- Retain the predefined command menu; which-key serves keymap discovery.
  {
    "mars90226/telescope-command-palette.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    keys = {
      -- Normal mode
      {
        "<Space>mm",
        function()
          require("vimrc.plugins.command_palette").open("telescope")
        end,
        desc = "Telescope command_palette",
      },

      -- Command-line mode
      {
        "<C-X><C-Z>",
        mode = { "c" },
        function()
          return require("vimrc.plugins.command_palette").open_from_cmdline("telescope")
        end,
        expr = true,
        desc = "Telescope command_palette",
      },
      {
        "<C-X><C-S>",
        mode = { "c" },
        function()
          return require("vimrc.plugins.command_palette").open_from_cmdline("fzf")
        end,
        expr = true,
        desc = "Telescope command palette",
      },

      -- Terminal mode
      {
        "<M-m><M-m>",
        mode = { "t" },
        [[<C-\><C-N><Cmd>lua require("vimrc.plugins.command_palette").open("telescope")<CR>]],
        desc = "Telescope command_palette",
      },
      {
        "<M-m><M-M>",
        mode = { "t" },
        [[<C-\><C-N><Cmd>lua require("vimrc.plugins.command_palette").open("fzf")<CR>]],
        desc = "CommandPalette",
      },

      -- Terminal mode in nested neovim
      {
        "<M-q><M-m>",
        mode = { "t" },
        [[<C-\><C-\><C-N>:lua require("vimrc.plugins.command_palette").open("telescope")<CR>]],
        desc = "Telescope command_palette in nested neovim",
      },
      {
        "<M-q><M-M>",
        mode = { "t" },
        [[<C-\><C-\><C-N>:lua require("vimrc.plugins.command_palette").open("fzf")<CR>]],
        desc = "CommandPalette in nested neovim",
      },
    },
    config = function()
      local has_secret_command_palette, secret_command_palette = pcall(require, "secret.command_palette")

      require("telescope").load_extension("command_palette")

      if has_secret_command_palette then
        secret_command_palette.setup()
      end

      require("vimrc.plugins.command_palette").setup()
    end,
  },
  {
    "debugloop/telescope-undo.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    keys = {
      { "<Space>tU", [[<Cmd>Telescope undo<CR>]], desc = "Telescope undo" },
    },
    config = function()
      require("telescope").load_extension("undo")
    end,
  },
  {
    "molecule-man/telescope-menufacture",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    event = { "VeryLazy" },
    keys = {
      {
        [[<Space>tf]],
        [[<Cmd>Telescope menufacture find_files<CR>]],
        desc = "Telescope menufacture find_files",
      },
      {
        [[<Space>ti]],
        [[<Cmd>Telescope menufacture live_grep<CR>]],
        desc = "Telescope menufacture live_grep",
      },
      {
        [[<Space>te]],
        [[<Cmd>execute 'Telescope menufacture grep_string use_regex=true search_dirs='.input('Folder: ').' search='.input('Rg: ')<CR>]],
        desc = "Telescope menufacture grep_string with folder & pattern",
      },
      {
        [[<Space>tk]],
        [[<Cmd>execute 'Telescope menufacture grep_string use_regex=true search='.expand('<cword>')<CR>]],
        desc = "Telescope menufacture grep_string with cword or visual selection",
      },
      {
        [[<Space>tk]],
        mode = { "x" },
        [[:<C-U>execute 'Telescope menufacture grep_string use_regex=true search='.vimrc#utility#get_visual_selection()<CR>]],
        desc = "Telescope menufacture grep_string with cword or visual selection",
      },
      {
        [[<Space>tK]],
        [[<Cmd>execute 'Telescope menufacture grep_string use_regex=true search='.expand('<cWORD>')<CR>]],
        desc = "Telescope menufacture grep_string with cWORD",
      },
      {
        [[<Space>t8]],
        [[<Cmd>execute 'Telescope menufacture grep_string use_regex=true search=\b'.expand('<cword>').'\b'<CR>]],
        desc = "Telescope menufacture grep_string with cword or visual selection with word boundary",
      },
      {
        [[<Space>t8]],
        mode = { "x" },
        [[:<C-U>execute 'Telescope menufacture grep_string use_regex=true search=\b'.vimrc#utility#get_visual_selection().'\b'<CR>]],
        desc = "Telescope menufacture grep_string with cword or visual selection with word boundary",
      },
      {
        [[<Space>t*]],
        [[<Cmd>execute 'Telescope menufacture grep_string use_regex=true search=\b'.expand('<cWORD>').'\b'<CR>]],
        desc = "Telescope menufacture grep_string with cWORD with word boundary",
      },
      {
        [[<Space>tr]],
        [[<Cmd>execute 'Telescope menufacture grep_string use_regex=true search='.input('Rg: ')<CR>]],
        desc = "Telescope menufacture grep_string with pattern",
      },
    },
    config = function()
      require("telescope").load_extension("menufacture")
    end,
  },
  {
    "aaronhallaert/advanced-git-search.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    cmd = { "AdvancedGitSearch" },
    keys = {
      {
        [[<Space>vb]],
        [[<Cmd>AdvancedGitSearch diff_branch_file<CR>]],
        desc = "AdvancedGitSearch diff_branch_file",
      },
      {
        [[<Space>vl]],
        [[<Cmd>AdvancedGitSearch diff_commit_line<CR>]],
        desc = "AdvancedGitSearch diff_commit_line",
      },
      {
        [[<Space>vl]],
        mode = { "x" },
        [[:<C-U>AdvancedGitSearch diff_commit_line<CR>]],
        desc = "AdvancedGitSearch diff_commit_line",
      },
      {
        [[<Space>vf]],
        [[<Cmd>AdvancedGitSearch diff_commit_file<CR>]],
        desc = "AdvancedGitSearch diff_commit_file",
      },
      {
        [[<Space>vs]],
        [[<Cmd>AdvancedGitSearch search_log_content<CR>]],
        desc = "AdvancedGitSearch search_log_content",
      },
      {
        [[<Space>vS]],
        [[<Cmd>AdvancedGitSearch search_log_content_file<CR>]],
        desc = "AdvancedGitSearch search_log_content_file",
      },
      {
        [[<Space>vr]],
        [[<Cmd>AdvancedGitSearch checkout_reflog<CR>]],
        desc = "AdvancedGitSearch checkout_reflog",
      },
      {
        [[<Space>va]],
        [[<Cmd>AdvancedGitSearch show_custom_functions<CR>]],
        desc = "AdvancedGitSearch show_custom_functions",
      },
    },
    config = function()
      require("telescope").load_extension("advanced_git_search")
    end,
    dependencies = {
      "nvim-telescope/telescope.nvim",
      -- to show diff splits and open commits in browser
      "tpope/vim-fugitive",
    },
  },
  {
    "nvim-telescope/telescope-fzf-native.nvim",
    cond = choose.is_enabled_plugin("telescope-fzf-native.nvim"),
    event = { "VeryLazy" },
    build = "make",
    config = function()
      require("telescope").load_extension("fzf")
    end,
  },
  {
    "Marskey/telescope-sg",
    cond = choose.is_enabled_plugin("telescope-sg"),
    keys = {
      { "<Space>st", [[<Cmd>Telescope ast_grep<CR>]], desc = "Telescope ast_grep" },
    },
  },
  -- TODO: Upgrade to 0.3.x
  -- When upgrading to 0.3.x, the SQLite3 synchronous pragma is set to NORMAL, and WAL mode is enabled.
  -- This cause the "locking protocol" error when opening multiple neovim instances.
  {
    "danielfalk/smart-open.nvim",
    cond = choose.is_enabled_plugin("telescope.nvim"),
    branch = "0.2.x",
    event = { "VeryLazy" },
    keys = {
      { "<Space><CR>", [[<Cmd>Telescope smart_open<CR>]], desc = "Telescope smart_open" },
    },
    config = function()
      local telescope = require("telescope")
      local history = require("telescope._extensions.smart_open.history")
      local handle_open = history.handle_open
      -- smart-open 0.2.x imports oldfiles without checking for virtual buffers such as man://.
      history.handle_open = function(self, filepath, batch_mode, now)
        if batch_mode and filepath:match("^%a[%w+.-]+://") then
          return
        end
        return handle_open(self, filepath, batch_mode, now)
      end
      telescope.load_extension("smart_open")
    end,
    dependencies = {
      {
        "kkharji/sqlite.lua",
        config = function()
          if vim.g.sqlite_clib_path or vim.env.LIBSQLITE then
            return
          end

          local os = vim.uv.os_uname()
          if os.sysname ~= "Darwin" or os.machine ~= "x86_64" then
            return
          end

          -- sqlite.lua defaults to this legacy Homebrew path on Intel Macs.
          if vim.uv.fs_stat("/usr/local/opt/sqlite3/lib/libsqlite3.dylib") then
            return
          end

          local brew_sqlite = (vim.env.HOMEBREW_PREFIX or "/usr/local") .. "/opt/sqlite/lib/libsqlite3.dylib"
          vim.g.sqlite_clib_path = vim.uv.fs_stat(brew_sqlite) and brew_sqlite or "/usr/lib/libsqlite3.dylib"
        end,
      },
      {
        "nvim-telescope/telescope-fzf-native.nvim",
        cond = choose.is_enabled_plugin("telescope-fzf-native.nvim"),
        build = "make",
      },
    },
  },

  -- fzf-lua
  {
    "ibhagwan/fzf-lua",
    event = { "VeryLazy" },
    dependencies = { "nvim-tree/nvim-web-devicons" },
    config = function()
      require("vimrc.plugins.fzf_lua").setup()
    end,
  },

  -- mini.nvim
  -- NOTE: mini.nvim has many modules, currently the most used is mini.pick, so place it here.
  {
    "echasnovski/mini.nvim",
    version = false,
    config = function()
      require("vimrc.plugins.mini").setup()
    end,
  },

  -- Snacks
  -- NOTE: snacks.nvim has many modules, currently the most used is snacks.picker, so place it here.
  {
    "folke/snacks.nvim",
    priority = 1000,
    lazy = false,
    opts = require("vimrc.plugins.snacks").opts,
    keys = require("vimrc.plugins.snacks").keys,
    init = function()
      vim.api.nvim_create_autocmd("User", {
        pattern = "VeryLazy",
        callback = function()
          -- Setup some globals for debugging (lazy-loaded)
          _G.dd = function(...)
            Snacks.debug.inspect(...)
          end
          _G.bt = function()
            Snacks.debug.backtrace()
          end
          vim.print = _G.dd -- Override print to use snacks for `:=` command
        end,
      })
    end,
    config = function(_, opts)
      require("vimrc.plugins.snacks").setup(opts)
    end,
  },

  -- fff.nvim
  -- Has Typo-Resistant Fuzzy Finder
  -- But it's slow on large folder as it need to wait for indexing
  {
    "dmtrKovalenko/fff.nvim",
    -- TODO: Disabled due to crashing neovim when upgrading
    enabled = false,
    cond = choose.is_enabled_plugin("fff.nvim"),
    build = function()
      -- this will download prebuild binary or try to use existing rustup toolchain to build from source
      -- (if you are using lazy you can use gb for rebuilding a plugin if needed)
      require("fff.download").download_or_build_binary()
    end,
    opts = { -- (optional)
      -- default prompt is '🪿 '
      prompt = "🦆 ", -- Replace the default prompt of goose emoji with duck emoji
      keymaps = {
        -- Multiple bindings supported
        move_up = { "<Up>", "<C-P>", "<C-K>" },
        move_down = { "<Down>", "<C-N>", "<C-J>" },
      },
      debug = {
        enabled = true, -- we expect your collaboration at least during the beta
        show_scores = true, -- to help us optimize the scoring system, feel free to share your scores!
      },
    },
    -- No need to lazy-load with lazy.nvim.
    -- This plugin initializes itself lazily.
    lazy = false,
    keys = {
      {
        "<Space>f<CR>",
        function()
          require("fff").find_files()
        end,
        desc = "FFFind files",
      },
    },
  },

  -- Bookmarks
  {
    "cbochs/grapple.nvim",
    dependencies = {
      { "nvim-tree/nvim-web-devicons", lazy = true },
    },
    opts = {
      scope = "git_branch",
    },
    event = not utils.is_reader_mode() and { "BufReadPost", "BufNewFile" } or nil,
    cmd = "Grapple",
    keys = {
      { "<Leader>mm", "<cmd>Grapple toggle<cr>", desc = "Grapple toggle tag" },
      { "<Leader>mt", "<cmd>Grapple toggle_tags<cr>", desc = "Grapple open tags window" },
      {
        "<Leader>ms",
        function()
          if choose.is_enabled_plugin("telescope.nvim") then
            vim.cmd("Telescope grapple tags")
          else
            vim.notify("telescope.nvim is not loaded", vim.log.levels.WARN, { title = "grapple.nvim" })
          end
        end,
        desc = "Grapple select tags by Telescope",
      },
      { "]h", "<cmd>Grapple cycle_tags next<cr>", desc = "Grapple cycle next tag" },
      { "[h", "<cmd>Grapple cycle_tags prev<cr>", desc = "Grapple cycle previous tag" },
    },
    config = function(_, opts)
      require("grapple").setup(opts)

      if not utils.is_reader_mode() and choose.is_enabled_plugin("telescope.nvim") then
        require("telescope").load_extension("grapple")
      end
    end,
  },

  -- Goto Definitions
  {
    "pechorin/any-jump.nvim",
    cmd = { "AnyJump", "AnyJumpArg", "AnyJumpVisual" },
    keys = {
      { "<Leader>aj", "<Cmd>AnyJump<CR>", desc = "AnyJump" },
      { "<Leader>ak", "<Cmd>AnyJumpArg<Space>", desc = "AnyJump with args" },
      { "<Leader>aj", ":AnyJumpVisual<CR>", mode = { "x" }, desc = "AnyJump visual" }, -- NOTE: Need to use `:` to make it work in visual mode
      { "<Leader>ab", "<Cmd>AnyJumpBack<CR>", desc = "AnyJump back" },
      { "<Leader>a'", "<Cmd>AnyJumpLastResults<CR>", desc = "AnyJump last results" },
    },
    config = function()
      vim.g.any_jump_window_width_ratio, vim.g.any_jump_window_height_ratio =
        unpack(vim.fn["vimrc#float#get_default_ratio"]())
      vim.g.any_jump_window_top_offset = vim.fn["vimrc#float#calculate_pos_from_ratio"](
        vim.g.any_jump_window_width_ratio,
        vim.g.any_jump_window_height_ratio
      )[2]

      vim.g.any_jump_disable_default_keybindings = 1
    end,
  },

  -- Automatically update tags
  {
    "ludovicchabant/vim-gutentags",
    cond = choose.is_enabled_plugin("vim-gutentags"),
    event = { "VeryLazy" },
    init = function()
      -- Don't update cscope, workload is too heavy
      vim.g.gutentags_modules = { "ctags" }
      vim.g.gutentags_ctags_exclude =
        { ".git", "node_modules", ".ccls-cache", "*.mypy_cache*", ".venv", "*.min.js", "*.min.css", ".obsidian" }

      if vim.g.gutentags_secret_ctags_exclude ~= nil then
        vim.g.gutentags_ctags_exclude =
          utils.table_concat(vim.g.gutentags_ctags_exclude, vim.g.gutentags_secret_ctags_exclude)
      end

      -- Only index files git knows about, as a recursive scan also walks ignored build outputs and
      -- copies (e.g. `.tmp/`), which can take minutes in large repositories.
      -- Disable path quoting so that `ctags -L` receives literal non-ASCII filenames.
      vim.g.gutentags_file_list_command = {
        markers = { [".git"] = "git -c core.quotePath=false ls-files --cached --others --exclude-standard" },
      }
    end,
  },

  -- Search/Replace
  -- TODO: Update key mapping to use new flags
  {
    "MagicDuck/grug-far.nvim",
    keys = {
      {
        "<Space>go",
        mode = { "n", "v" },
        [[<Cmd>GrugFar<CR>]],
        desc = "grug-far - open",
      },
      {
        "<Space>gw",
        function()
          require("grug-far").open({ prefills = { search = vim.fn.expand("<cword>") } })
        end,
        desc = "grug-far - search current word",
      },
      {
        "<Space>gw",
        mode = { "v" },
        function()
          require("grug-far").with_visual_selection({})
        end,
        desc = "grug-far - search current word",
      },
      {
        "<Space>g5",
        function()
          require("grug-far").open({ prefills = { paths = vim.fn.expand("%") } })
        end,
        desc = "grug-far - search in current file",
      },
      {
        "<Space>g'",
        function()
          require("grug-far").open({ prefills = { search = vim.fn.expand("<cword>"), paths = vim.fn.expand("%") } })
        end,
        desc = "grug-far - search on current file",
      },
      -- NOTE: It seems to use '< and '> to get visual selection, so cannot use lua function as it will use the last visual selection.
      {
        "<Space>g'",
        [[:<C-U>lua require('grug-far').with_visual_selection({ prefills = { paths = vim.fn.expand("%") } })<CR>]],
        mode = { "v" },
        desc = "grug-far - search on current file",
      },
    },
    config = function()
      require("grug-far").setup({})
    end,
  },

  -- Window Switching
  {
    "s1n7ax/nvim-window-picker",
    name = "window-picker",
    version = "2.*",
    keys = {
      {
        "=-",
        function()
          local window_id = require("window-picker").pick_window()
          if window_id == nil then
            return
          end
          vim.api.nvim_set_current_win(window_id)
        end,
        silent = true,
        desc = "Switch to window by window-picker",
      },
      -- Alternative key mapping for those key mappings that are hard to type in ergonomic keyboard.
      {
        "<Space>pw",
        function()
          local window_id = require("window-picker").pick_window()
          if window_id == nil then
            return
          end
          vim.api.nvim_set_current_win(window_id)
        end,
        silent = true,
        desc = "Switch to window by window-picker",
      },
    },
    config = function()
      require("window-picker").setup({
        hint = "floating-big-letter",
      })
    end,
  },

  -- Alternative buffer
  {
    "rgroli/other.nvim",
    cmd = { "Other", "OtherTabNew", "OtherSplit", "OtherVSplit", "OtherClose" },
    keys = {
      { "<Leader>oo", "<Cmd>:Other<CR>", silent = true, desc = "other.nvim - open" },
      { "<Leader>os", "<Cmd>:OtherSplit<CR>", silent = true, desc = "other.nvim - open in split" },
      { "<Leader>ov", "<Cmd>:OtherVSplit<CR>", silent = true, desc = "other.nvim - open in vsplit" },
      { "<Leader>oc", "<Cmd>:OtherClear<CR>", silent = true, desc = "other.nvim - clear the internal reference" },
    },
    config = function()
      require("vimrc.plugins.other").setup()
    end,
  },
}

return file_navigation
