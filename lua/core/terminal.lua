local utils = require("vimrc.utils")

local map = vim.keymap.set
local command = vim.api.nvim_create_user_command
local augroup = vim.api.nvim_create_augroup
local autocmd = vim.api.nvim_create_autocmd

local terminal = {}

local terminal_normal = [[<C-\><C-N>]]
-- Double <C-\> to forward the escape sequence to the nested Neovim.
local nested_normal = [[<C-\><C-\><C-N>]]

local open_shell_tab = ":call vimrc#terminal#open_current_shell('tabnew')<CR>"
local paste_register = [[:execute 'normal! "'.v:lua.require("vimrc.utils").get_char_string().'pi'<CR>]]
local search_prefix = "<Plug>(search-prefix)"

local function setup_terminal_commands()
  command("TermOpen", [[call vimrc#terminal#open_current_folder('edit', <q-args>)]], { nargs = "*" })
end

local function setup_shell_mappings()
  local prefix = "<Leader><Tab>"
  map(
    "n",
    prefix .. "e",
    [[:call vimrc#terminal#open_current_shell('edit')<CR>]],
    { silent = true, desc = "Open shell in current buffer" }
  )
  map("n", prefix .. "t", open_shell_tab, { silent = true, desc = "Open shell in new tab" })
  map(
    "n",
    prefix .. "s",
    [[:call vimrc#terminal#open_current_shell('new')<CR>]],
    { silent = true, desc = "Open shell in horizontal split" }
  )
  map(
    "n",
    prefix .. "v",
    [[:call vimrc#terminal#open_current_shell('vnew')<CR>]],
    { silent = true, desc = "Open shell in vertical split" }
  )
  map(
    "n",
    prefix .. "b",
    [[:call vimrc#terminal#open_current_shell('rightbelow vnew')<CR>]],
    { silent = true, desc = "Open shell in right below vertical split" }
  )
  map(
    "n",
    prefix .. "d",
    [[:call vimrc#terminal#open_shell('new', input('Folder: ', '', 'dir'))<CR>]],
    { silent = true, desc = "Open shell with input folder" }
  )
  map(
    "n",
    prefix .. "D",
    [[:call vimrc#terminal#open_shell('tabnew', input('Folder: ', '', 'dir'))<CR>]],
    { silent = true, desc = "Open shell with input folder in new tab" }
  )
end

local function setup_terminal_function_keys()
  -- Under tmux, Neovim may receive <M-F1> through <M-F12> as <F49> through <F60>.
  -- https://github.com/neovim/neovim/issues/8317
  local function map_meta_fn(number, action, desc)
    for _, key in ipairs(utils.meta_fn_key(number)) do
      map("t", key, terminal_normal .. action, { desc = desc })
    end
  end

  map_meta_fn(1, "", "Leave terminal mode")
  map_meta_fn(2, open_shell_tab, "Open shell in new tab")
  map_meta_fn(3, ":Windows<CR>", "List windows")
end

local function setup_terminal_navigation()
  map("t", "<M-C-Q>", terminal_normal, { desc = "Leave terminal mode" })

  map("t", "<M-S-h>", terminal_normal .. "<C-W>h", { desc = "Switch to left window" })
  map("t", "<M-S-j>", terminal_normal .. "<C-W>j", { desc = "Switch to window below" })
  map("t", "<M-S-k>", terminal_normal .. "<C-W>k", { desc = "Switch to window above" })
  -- FIXME: Conflicts with M-L in tmux.
  map("t", "<M-S-l>", terminal_normal .. "<C-W>l", { desc = "Switch to right window" })

  map("t", "<M-C-J>", terminal_normal .. "gT", { desc = "Previous tab" })
  map("t", "<M-C-K>", terminal_normal .. "gt", { desc = "Next tab" })
  -- :LastTab also works with fzf.
  map("t", "<M-1>", terminal_normal .. ":LastTab<CR>", { desc = "Switch to last visited tab" })
end

local function setup_terminal_actions()
  map("t", "<M-r>", terminal_normal .. paste_register, { desc = "Paste from register" })
  map("t", "<M-r><M-r>", "<M-r>", { desc = "Send <M-r> to terminal" })
  map("t", "<M-C-Z>", terminal_normal .. ":suspend<CR>", { desc = "Suspend Neovim" })
  map("t", "<M-PageUp>", terminal_normal .. "<PageUp>", { desc = "Page up" })
  map("t", "<M-PageDown>", terminal_normal .. "<PageDown>", { desc = "Page down" })

  map(
    "t",
    "<M-s>",
    terminal_normal .. search_prefix,
    { remap = true, desc = "Search terminal output (prefix: f/y/u/i)" }
  )
  map("t", "<M-s><M-s>", "<M-s>", { desc = "Send <M-s> to terminal" })
end

local hop_word = [=[:lua require('hop').hint_patterns({}, [[\v\k+]])<CR>]=]
local hop_WORD = [=[:lua require('hop').hint_patterns({}, [[\v\S+]])<CR>]=]
local hop_file = ":lua require('vimrc.plugins.hop').search_patterns({}, 'file')<CR>"
local hop_hash = ":lua require('vimrc.plugins.hop').search_patterns({}, 'hash')<CR>"
local hop_url = ":lua require('vimrc.plugins.hop').search_patterns({}, 'url')<CR>"
local hop_ip = ":lua require('vimrc.plugins.hop').search_patterns({}, 'ip')<CR>"
local flash_jump = ":lua require('flash').jump()<CR>"

local function setup_terminal_jumps()
  map("t", "<M-m>w", terminal_normal .. hop_word, { desc = "Hop to word" })
  map("t", "<M-m>W", terminal_normal .. hop_WORD, { desc = "Hop to WORD" })
  map("t", "<M-m>f", terminal_normal .. hop_file, { desc = "Hop to file" })
  map("t", "<M-m>y", terminal_normal .. hop_hash, { desc = "Hop to hash" })
  map("t", "<M-m>u", terminal_normal .. hop_url, { desc = "Hop to URL" })
  map("t", "<M-m>i", terminal_normal .. hop_ip, { desc = "Hop to IP address" })
  map("t", "<M-m><M-,>", terminal_normal .. flash_jump, { desc = "Jump with Flash" })
  map("t", "<M-m><M-/>", terminal_normal .. ":Pounce<CR>", { desc = "Jump with Pounce" })
end

terminal.setup_terminal = function()
  setup_terminal_commands()
  setup_shell_mappings()
  setup_terminal_function_keys()
  setup_terminal_navigation()
  setup_terminal_actions()
  setup_terminal_jumps()
end

local function setup_nested_mappings()
  map("t", "<M-q>1", nested_normal, { desc = "Leave nested terminal mode" })
  map("t", "<M-q>2", nested_normal .. open_shell_tab, { desc = "Open nested shell in new tab" })
  map("t", "<M-q>3", nested_normal .. ":Windows<CR>", { desc = "List nested windows" })
  map("t", "<M-q><M-C-Q>", nested_normal, { desc = "Leave nested terminal mode" })

  map("t", "<M-q><M-h>", nested_normal .. "<C-W>h", { desc = "Switch to nested window on the left" })
  map("t", "<M-q><M-j>", nested_normal .. "<C-W>j", { desc = "Switch to nested window below" })
  map("t", "<M-q><M-k>", nested_normal .. "<C-W>k", { desc = "Switch to nested window above" })
  map("t", "<M-q><M-l>", nested_normal .. "<C-W>l", { desc = "Switch to nested window on the right" })

  map("t", "<M-q><C-J>", nested_normal .. "gT", { desc = "Previous nested tab" })
  map("t", "<M-q><C-K>", nested_normal .. "gt", { desc = "Next nested tab" })
  map("t", "<M-q><M-1>", nested_normal .. ":LastTab<CR>", { desc = "Switch to last visited nested tab" })

  map("t", "<M-q><M-r>", nested_normal .. paste_register, { desc = "Paste from nested register" })
  map("t", "<M-q><C-Z>", nested_normal .. ":suspend<CR>", { desc = "Suspend nested Neovim" })
  map("t", "<M-q><PageUp>", nested_normal .. "<PageUp>", { desc = "Page up in nested terminal" })
  map("t", "<M-q><PageDown>", nested_normal .. "<PageDown>", { desc = "Page down in nested terminal" })
  -- FIXME: Cannot send a literal <M-s> to nested Neovim.
  map("t", "<M-q><M-s>", nested_normal .. search_prefix, { remap = true, desc = "Search nested terminal output" })
end

local function setup_nested_dispatcher()
  -- From the second <M-q> onward, the dispatcher builds the escape sequence for the requested depth.
  map("t", "<M-q><M-q>", [[vimrc#terminal#nested_neovim#start("\<M-q>", 2)]], {
    expr = true,
    silent = true,
    desc = "Send a command to a deeper Neovim session",
  })

  local register = vim.fn["vimrc#terminal#nested_neovim#register"]
  register("1", "")
  register("2", open_shell_tab)
  register("3", ":Windows<CR>")
  register("<M-C-Q>", "")

  register("<M-h>", "<C-W>h")
  register("<M-j>", "<C-W>j")
  register("<M-k>", "<C-W>k")
  register("<M-l>", "<C-W>l")

  register("<C-J>", "gT")
  register("<C-K>", "gt")
  register("<M-1>", ":LastTab<CR>")

  register("<M-r>", [[:execute 'normal! "'.v:lua.require('vimrc.utils').get_char_string().'pi'<CR>]])
  register("<C-Z>", ":suspend<CR>")
  register("<PageUp>", "<PageUp>")
  register("<PageDown>", "<PageDown>")
  register("<M-s>", search_prefix)

  register("<M-m>w", hop_word)
  register("<M-m>W", hop_WORD)
  register("<M-m>f", hop_file)
  register("<M-m>y", hop_hash)
  register("<M-m>u", hop_url)
  register("<M-m>i", hop_ip)
  register("<M-m><M-,>", flash_jump)
  register("<M-m><M-/>", ":Pounce<CR>")

  register("<M-m><M-m>", ":Telescope command_palette<CR>")
  register("<M-m><M-M>", ":CommandPalette<CR>")
end

terminal.setup_nested_neovim = setup_nested_mappings
terminal.setup_nested_nested_neovim = setup_nested_dispatcher

terminal.setup_autocmd = function()
  local group = augroup("terminal_settings", {})
  autocmd("TermOpen", {
    group = group,
    desc = "Configure terminal buffer options and mappings",
    callback = function()
      vim.fn["vimrc#terminal#settings"]()
      vim.fn["vimrc#terminal#mappings"]()
    end,
  })

  -- TODO: Resume terminal mode after cancelling :Windows or selecting another terminal buffer.
  autocmd({ "BufWinEnter", "WinEnter" }, {
    group = group,
    pattern = "term://*",
    desc = "Enter terminal mode unless a plugin opts out",
    callback = function()
      if vim.bo.buftype ~= "terminal" then
        return
      end
      if require("vimrc.terminal").is_startinsert_ignored() then
        return
      end
      vim.cmd.startinsert()
    end,
  })

  autocmd("BufLeave", {
    group = group,
    pattern = "term://*",
    desc = "Leave terminal mode when leaving the buffer",
    callback = function()
      if vim.bo.buftype == "terminal" then
        vim.cmd.stopinsert()
      end
    end,
  })

  -- The Vimscript helper excludes fzf and Floaterm wrappers.
  autocmd("TermClose", {
    group = group,
    pattern = "term://*",
    desc = "Dismiss the exit prompt for shells and interactive processes",
    callback = function(event)
      if vim.b[event.buf].keep_terminal_exit_prompt then
        return -- The review job keeps failed updates visible.
      end
      vim.fn["vimrc#terminal#close_result_buffer"](vim.fn.expand("<afile>"))
    end,
  })
end

terminal.setup = function()
  terminal.setup_terminal()
  setup_nested_mappings()
  setup_nested_dispatcher()
  terminal.setup_autocmd()
end

return terminal
