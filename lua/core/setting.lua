local check = require("vimrc.check")
local plugin_utils = require("vimrc.plugin_utils")
local utils = require("vimrc.utils")

local opt = vim.opt
local map = vim.keymap.set

local settings = {}

local function setup_basic_options()
  if not check.os_is("synology") then
    plugin_utils.source_in_vim_home("vimrc/mswin.vim")
  end

  opt.hidden = true
  opt.modeline = true
  opt.spell = true
  opt.commentstring = "# %s" -- Filetype plugins can override this fallback.
  opt.autoread = true -- Pick up external edits from OpenCode and Sidekick.
  opt.updatetime = 200

  opt.mouse = "nvi"
  opt.mousemodel = "popup_setpos"
  vim.go.timeout = true
  vim.go.timeoutlen = 300

  if vim.fn.exists("+shellslash") == 1 then
    opt.shellslash = true
  end
  opt.scrollback = 10000
end

local function setup_display_options()
  opt.number = true
  opt.cursorline = true
  opt.ruler = true
  opt.laststatus = 2
  opt.showcmd = true
  opt.belloff = "all"

  opt.lazyredraw = true
  opt.scrolloff = 0
  opt.smoothscroll = true
  opt.splitkeep = "cursor"
  opt.fillchars = { diff = "⣿", fold = "-", vert = "│" }

  -- Snacks indent can cover the first tab character. Keep the second one distinct
  -- from spaces and leave spaces unmarked to preserve search highlighting.
  opt.list = true
  opt.listchars = { tab = "▸─", extends = "»", precedes = "«", nbsp = "␣", eol = "↴" }
  if utils.is_reader_mode() then
    opt.listchars:append({ trail = "•" })
  end
end

settings.diff = {
  algorithm = "histogram",
}

settings.use_diff_algorithm = function(algorithm)
  utils.toggle_list_option_flag(opt.diffopt, "algorithm:" .. settings.diff.algorithm)
  settings.diff.algorithm = algorithm
  utils.toggle_list_option_flag(opt.diffopt, "algorithm:" .. settings.diff.algorithm)
end

local function setup_diff_options()
  opt.diffopt = {
    "internal",
    "filler",
    "vertical",
    "closeoff",
    "algorithm:" .. settings.diff.algorithm,
    "hiddenoff",
    "linematch:60",
    "indent-heuristic",
    "inline:word",
  }
end

local function setup_completion_options()
  if vim.fn.exists("+pumborder") == 1 then
    opt.pumborder = "rounded"
  end
  opt.pumheight = 40
  opt.pumblend = 0

  opt.wildmenu = true
  opt.wildignore:append({ "*.a", "*.o", "*.pyc", "*~", "*.swp", "*.tmp", "*.mypy_cache*", "*.min.js", "*.min.css" })
  opt.wildmode = "full"
  opt.wildoptions = { "pum", "tagfile" }

  local dictionary = plugin_utils.get_dictionary()
  if dictionary then
    opt.dictionary = dictionary
  end

  -- Complete only the filename in option=filename.
  opt.isfname:remove("=")
end

local function setup_persistence_options()
  vim.g.backupdir = vim.env.HOME .. "/.local/share/nvim/backup"
  if vim.fn.isdirectory(vim.g.backupdir) == 0 then
    vim.fn.mkdir(vim.g.backupdir, "p")
  end

  opt.backup = true
  opt.backupdir = vim.g.backupdir .. ",." -- Fall back to the directory of the edited file.
  opt.undofile = true

  opt.sessionoptions = {
    "blank",
    "buffers",
    "curdir",
    "help",
    "tabpages",
    "winsize",
    "winpos",
    "terminal",
  }
end

local function setup_indent_options()
  opt.smarttab = true
  opt.expandtab = false
  opt.tabstop = 4
  opt.shiftwidth = 4
  opt.softtabstop = 4
  opt.autoindent = true
end

local function setup_search_options()
  opt.hlsearch = true
  opt.ignorecase = true
  opt.incsearch = true
  opt.smartcase = true
  opt.inccommand = "split"
  opt.maxmempattern = 2000 -- KiB
end

local function setup_search_mappings()
  -- Navigate matches during incremental search.
  map("c", "<C-J>", "<C-G>")
  map("c", "<C-K>", "<C-T>")
end

settings.setup_option_toggle = function()
  map("n", "cob", ":set buflisted!<CR>")
  map("n", "coc", ":set termguicolors!<CR>")
  map("n", "coe", ":set expandtab!<CR>")
  map("n", "com", ":set modifiable!<CR>")
  map("n", "coo", ":set readonly!<CR>")
  map("n", "cop", ":set paste!<CR>")
  map("n", "yoa", ":setlocal autoread!<CR>")

  map("n", "codp", function()
    settings.use_diff_algorithm("patience")
  end, { desc = "Toggle diff algorithm:patience" })
  map("n", "codh", function()
    settings.use_diff_algorithm("histogram")
  end, { desc = "Toggle diff algorithm:histogram" })
end

settings.setup_digraph = function()
  -- Use <M-K> in insert mode to enter a digraph. Neovim already defines ,_ and ._.
  vim.fn.digraph_setlist({
    { ",-", "，" },
    { ",:", "：" },
    { ",;", "；" },
    { ".!", "！" },
    { ".?", "？" },
  })
end

settings.setup_options = function()
  setup_basic_options()
  setup_display_options()
  setup_diff_options()
  setup_completion_options()
  setup_persistence_options()
  setup_indent_options()
  setup_search_options()
  setup_search_mappings()
end

settings.setup = function()
  settings.setup_options()
  settings.setup_option_toggle()
  settings.setup_digraph()
end

return settings
