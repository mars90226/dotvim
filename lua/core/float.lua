local utils = require("vimrc.utils")

local map = vim.keymap.set
local command = vim.api.nvim_create_user_command

local float = {}

local function setup_zoom_mappings()
  map("n", "<Leader>zz", function()
    require("core.zoom").zoom()
  end, { silent = true, desc = "Toggle window zoom in a tab" })
  map("x", "<Leader>zz", function()
    require("core.zoom").selected(utils.get_visual_selection())
  end, { silent = true, desc = "Open selection in a new tab" })

  map("n", "<Leader>zf", function()
    require("core.zoom").float()
  end, { silent = true, desc = "Open current file in a float or hide float" })
  map("x", "<Leader>zf", function()
    require("core.zoom").float_selected(utils.get_visual_selection())
  end, { silent = true, desc = "Open selection in a float" })
  map("n", "<Leader>zF", function()
    require("core.zoom").into_float()
  end, { silent = true, desc = "Move current buffer into a float or hide float" })
end

local function setup_commands()
  command("VimrcFloatToggle", [[call vimrc#float#toggle(<q-args>, <bang>0)]], { bang = true, nargs = "?" })
  command("VimrcFloatNew", [[call vimrc#float#new(<q-args>, <bang>0)]], {
    bang = true,
    nargs = "?",
    complete = "command",
  })
  command("VimrcFloatPrev", [[call vimrc#float#prev()]], {})
  command("VimrcFloatNext", [[call vimrc#float#next()]], {})
  command("VimrcFloatRemove", [[call vimrc#float#remove()]], {})

  -- TODO: Consider vim-floaterm with g:floaterm_autoclose = 'never' for non-interactive commands.
  command("VimrcFloatermNew", [[call vimrc#float#new('TermOpen '.<q-args>, <bang>0)]], {
    bang = true,
    nargs = "?",
    complete = "command",
  })
end

local function setup_float_mappings()
  local prefix = "<M-,>"
  local function map_float(key, rhs, desc)
    local opts = { silent = true, desc = desc }
    map("n", prefix .. key, rhs, opts)
    map("t", "<M-q>" .. prefix .. key, [[<C-\><C-N>]] .. rhs, opts)
  end

  local new_float = [[:execute 'VimrcFloatNew '.input('command: ', '', 'command')<CR>]]
  local new_float_bang = [[:execute 'VimrcFloatNew! '.input('command: ', '', 'command')<CR>]]
  local new_terminal = [[:execute 'VimrcFloatermNew '.input('command: ', '', 'shellcmd')<CR>]]
  local new_terminal_bang = [[:execute 'VimrcFloatermNew! '.input('command: ', '', 'shellcmd')<CR>]]

  map_float("<M-l>", ":VimrcFloatToggle<CR>", "Toggle float")
  map_float("<M-n>", new_float, "Run command in a new float")
  map_float("<M-m>", new_float_bang, "Run command then move its buffer into a float")
  map_float("<M-j>", ":VimrcFloatPrev<CR>", "Show previous float")
  map_float("<M-k>", ":VimrcFloatNext<CR>", "Show next float")
  map_float("<M-r>", ":VimrcFloatRemove<CR>", "Force-delete current float buffer")

  map("i", prefix .. "<M-l>", "<Esc>:VimrcFloatToggle<CR>", { silent = true, desc = "Toggle float" })
  map("n", prefix .. "<M-x>", new_terminal, { silent = true, desc = "Run shell command in a new float" })
  map(
    "n",
    prefix .. "<M-c>",
    new_terminal_bang,
    { silent = true, desc = "Run shell command then move terminal into a float" }
  )
end

float.setup = function()
  setup_zoom_mappings()
  setup_commands()
  setup_float_mappings()
end

return float
