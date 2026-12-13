local check = require("vimrc.check")
local choose = require("vimrc.choose")

local map = vim.keymap.set
local command = vim.api.nvim_create_user_command

local mapping = {}

-- TODO: Check mini.basics mappings

local function setup_tab_mappings()
  map("n", "<Space><Tab>l", "<Cmd>tablast<CR>", { desc = "Goto last tab" })
  map("n", "<Space><Tab>o", "<Cmd>tabonly<CR>", { desc = "Close other tabs" })
  map("n", "<Space><Tab>f", "<Cmd>tabfirst<CR>", { desc = "Goto first tab" })
  map("n", "<Space><Tab><Tab>", "<Cmd>tabnew<CR>", { desc = "New tab" })
  map("n", "<Space><Tab>]", "<Cmd>tabnext<CR>", { desc = "Goto next tab" })
  map("n", "<Space><Tab>[", "<Cmd>tabprevious<CR>", { desc = "Goto previous tab" })
  map("n", "<Space><Tab>d", "<Cmd>tabclose<CR>", { desc = "Close tab" })
  map("n", "<Space><Tab>)", "<Cmd>tabmove +1<CR>", { desc = "Move tab to next" })
  map("n", "<Space><Tab>(", "<Cmd>tabmove -1<CR>", { desc = "Move tab to previous" })
  map("n", "<Space><Tab>0", "<Cmd>tabmove 0<CR>", { desc = "Move tab to first" })
  map("n", "<Space><Tab>$", "<Cmd>tabmove $<CR>", { desc = "Move tab to last" })

  map("n", "<C-J>", "gT", { desc = "Previous tab" })
  map("n", "<C-K>", "gt", { desc = "Next tab" })

  map("n", "<Leader>t<", ":tabmove -1<CR>", { desc = "Move tab to previous" })
  map("n", "<Leader>t>", ":tabmove +1<CR>", { desc = "Move tab to next" })

  map("n", "<Leader>t0", ":tabmove 0<CR>", { desc = "Move tab to first" })
  map("n", "<Leader>t$", ":tabmove $<CR>", { desc = "Move tab to last" })

  map("n", "g4", ":tablast<CR>", { desc = "Goto last tab" })
end

local function setup_window_mappings()
  map("n", "<M-h>", "<C-W>h", { desc = "Switch to left window" })
  map("n", "<M-j>", "<C-W>j", { desc = "Switch to below window" })
  map("n", "<M-k>", "<C-W>k", { desc = "Switch to above window" })
  map("n", "<M-l>", "<C-W>l", { desc = "Switch to right window" })

  map("n", "<Leader>yt", ":tab split<CR>", { desc = "Split in new tab" })
  map("n", "<Leader>ys", ":split<CR>", { desc = "Split in new window" })
  map("n", "<Leader>yv", ":vertical split<CR>", { desc = "Split in new vertical window" })

  map("n", "<C-W><Space>-", "<C-W>10-", { desc = "Decrease window height by 10" })
  map("n", "<C-W><Space>+", "<C-W>10+", { desc = "Increase window height by 10" })
  map("n", "<C-W><Space><", "<C-W>10<", { desc = "Decrease window width by 10" })
  map("n", "<C-W><Space>>", "<C-W>10>", { desc = "Increase window width by 10" })
  map("n", "<C-W><Space>=", ":call vimrc#utility#window_equal()<CR>", { desc = "Make all windows equal" })
  map("n", "<C-W><Space>x", "<C-W>_<C-W><Bar>", { desc = "Maximize current window" })
  map(
    "x",
    "<C-W><Space>_",
    ":call vimrc#utility#resize_height_to_selected()<CR>",
    { desc = "Resize height to selected text lines" }
  )
  map(
    "x",
    "<C-W><Space><Bar>",
    ":call vimrc#utility#resize_width_to_selected()<CR>",
    { desc = "Resize width to selected text columns" }
  )
  map(
    "x",
    "<C-W><Space>x",
    ":call vimrc#utility#resize_to_selected()<CR>",
    { desc = "Resize to selected text lines & columns" }
  )
  map("n", "<C-W><Space>s", ":call vimrc#utility#reset_sidebar_size()<CR>", { desc = "Reset sidebar size" })
end

local function setup_editor_mappings()
  map("n", "<Leader>ee", "<Cmd>edit<CR>", { desc = "Edit" })

  map("n", "<Space><C-Z>", ":suspend<CR>", { desc = "Suspend" })

  map("n", "<C-S>", ":update<CR>", { desc = "Save" })
  map("n", "<Space><C-S>", ":wall<CR>", { desc = "Save all" })
  map("n", "<Leader><C-S>", ":noautocmd write<CR>", { desc = "Save without triggering autocommand" })

  map("n", "<Space>q", ":quit<CR>", { desc = "Quit" })
  map("n", "<Space>Q", ":call vimrc#utility#quit_tab()<CR>", { desc = "Quit tab" })
  map("n", "<Space><C-Q>", ":qall!<CR>", { desc = "Quit all" })

  map("n", "<Space><C-G>", "2<C-G>", { desc = "Show file status" })

  map("n", "<Leader>du", ":lcd ..<CR>", { desc = "Change current window working directory to parent folder" })

  map(
    "n",
    "<Leader>d5",
    ":lcd %:h<CR>",
    { desc = "Change current window working directory to folder containing current buffer" }
  )

  map("n", "<Leader>dg", function()
    if vim.fn["FugitiveIsGitDir"]() == 0 then
      vim.notify("Not in a git repository: " .. vim.fn.expand("%:p"))
      return
    end

    local git_root_folder = vim.fn["FugitiveWorkTree"]()
    vim.cmd.lcd(git_root_folder)
  end, { desc = "Change current window working directory to git root folder" })

  map("n", "<Leader><F10>", ":syntax sync fromstart<CR>", { desc = "Sync syntax highlight from start" })

  -- :Man is defined in $VIMRUNTIME/plugin/man.vim which is loaded after .vimrc
  -- TODO Move this to 'after' folder
  -- TODO Detect goyo mode and use normal :Man
  map("n", "<Leader><F1>", ":Man<Space>")
  map("n", "<Leader><F2>", ":VimrcFloatNew! Man<Space>")

  -- Inspect
  map("n", "<Space>hi", "<Cmd>Inspect<CR>")
  map("n", "<Space>ht", "<Cmd>InspectTree<CR>")

  -- TODO: Do not leave visual mode, use vim.notify
  map("x", "g<C-G>", "g<C-G>:<C-U>lua vim.notify(vim.v.statusmsg)<CR>")
end

local function setup_navigation_mappings()
  map({ "n", "x" }, "<M-[>", "<C-U>", { desc = "Scroll half page up" })
  map({ "n", "x" }, "<M-]>", "<C-D>", { desc = "Scroll half page down" })

  map({ "n", "x" }, "<C-5>", "<C-]>", { desc = "Follow tag" })

  -- Alternative for ergonomic keyboards.
  map("n", "<C-W><C-G>", "<C-W>]", { desc = "Open tag in split window" })

  -- Horizontally scroll to center of window, like horizontal 'zz'
  map("n", "zc", "zszH", { desc = "Horizontally scroll to center of window" })

  map(
    "n",
    "zT",
    [['zt' . float2nr(winheight(0) * 0.25) . "\<C-Y>"]],
    { expr = true, desc = "Scroll to 1/4 top of window" }
  )
  map(
    "n",
    "zB",
    [['zb' . float2nr(winheight(0) * 0.25) . "\<C-E>"]],
    { expr = true, desc = "Scroll to 1/4 bottom of window" }
  )
end

local function setup_editing_mappings()
  map("n", "sx", "ciw", { desc = "Change current word" })
  map("n", "sX", "ciW", { desc = "Change current WORD" })

  map("n", "<M-o>", "o <C-U>", { desc = "Create new line below and remove indent & prefix" })
  map("n", "<M-S-o>", "O <C-U>", { desc = "Create new line above and remove indent & prefix" })

  -- TODO: Check https://github.com/echasnovski/mini.nvim/issues/235
  -- Ref: https://github.com/echasnovski/mini.nvim/blob/c65901227e5a3671dbcb054745566a1c78f9f0c8/lua/mini/basics.lua#L558-L559
  map("n", "[<Space>", "<Cmd>call append(line('.') - 1, repeat([''], v:count1))<CR>", { desc = "Put empty line above" })
  map("n", "]<Space>", "<Cmd>call append(line('.'),     repeat([''], v:count1))<CR>", { desc = "Put empty line below" })

  -- Sort
  map("x", "<Space>ss", [[d:execute 'normal i'.vimrc#utility#sort_copied_words()<CR>]], { silent = true })

  -- Retab
  map("n", "<Space>r5", ":%retab!<CR>")

  -- Select Mode
  map("s", "<CR>", "<C-O>c")
  map("s", "<M-a>", "<Esc>A")
  map("s", "<M-i>", "<C-O>o<Esc>i")

  -- Smart dd
  -- Ref: https://www.reddit.com/r/neovim/comments/w0jzzv/smart_dd/
  map("n", "dd", [[v:lua.require("vimrc.mapping").smart_dd()]], { expr = true })

  -- Repeat or execute macro on all visually selected lines
  map("x", "<Leader>.", ":normal .<CR>")
  map("x", "<Leader>@", ":normal Q<CR>")
end

local function setup_clipboard_mappings()
  -- TODO: This overrides jump to mark.
  map("n", "y'", [[""yiw]], { desc = "Yank current word" })
  map("n", [[y"]], [[""yiW]], { desc = "Yank current WORD" })
  map("n", "y=", [["+yiw]], { desc = "Yank current word to system clipboard" })
  map("n", "y+", [["+yiW]], { desc = "Yank current WORD to system clipboard" })
  -- Alternative for ergonomic keyboards.
  map("n", [[y\]], [["+yiw]], { desc = "Yank current word to system clipboard" })
  map("n", "y|", [["+yiW]], { desc = "Yank current WORD to system clipboard" })

  -- TODO: Make this respect indent
  -- Ref: https://github.com/echasnovski/mini.nvim/issues/235#issuecomment-1458079353
  map({ "n", "x" }, "[p", '<Cmd>exe "put! " . v:register<CR>', { desc = "Paste Above" })
  map({ "n", "x" }, "]p", '<Cmd>exe "put "  . v:register<CR>', { desc = "Paste Below" })

  -- TODO: This overrides jump to mark.
  -- TODO: Vimwiki also maps '=' and '+'.
  -- Match the built-in Y mapping (y$) for both shortcuts.
  map({ "n", "x" }, "=y", [["+y]], { desc = "Yank to system clipboard" })
  map("n", "=Y", [["+y$]], { desc = "Yank to the line end to system clipboard" })
  -- Alternative for ergonomic keyboards.
  map({ "n", "x" }, [[\y]], [["+y]], { desc = "Yank to system clipboard" })
  map("n", [[\Y]], [["+y$]], { desc = "Yank to the line end to system clipboard" })

  map({ "n", "x" }, "+p", [["+p]], { desc = "Paste after from system clipboard" })
  map({ "n", "x" }, "+P", [["+P]], { desc = "Paste before from system clipboard" })
  map({ "n", "x" }, "+gp", [["+gp]], { desc = "Paste after from system clipboard and leave cursor after new text" })
  map({ "n", "x" }, "+gP", [["+gP]], { desc = "Paste before from system clipboard and leave cursor after new text" })

  map("n", "<p", [["+[p]], { desc = "Paste before from system clipboard and adjust indent" }, { remap = true })
  map("n", ">p", [["+]p]], { desc = "Paste after from system clipboard and adjust indent" }, { remap = true })

  map("n", "<Leader>y6", [[:let @" = expand('%:t')<CR>]], { desc = "Yank current filename" })
  map("n", "<Leader>y5", [[:let @" = expand('%:t:r')<CR>]], { desc = "Yank current filename without extension" })
  map(
    "n",
    "<Leader>y%",
    [[:let @" = @%<CR>]],
    { desc = "Yank current filename with relative path to current working directoy" }
  )
  map("n", "<Leader>y4", [[:let @" = expand('%:p')<CR>]], { desc = "Yank current filename with full path" })

  map("n", "<Leader>yd", [[:let @" = getcwd()<CR>]], { desc = "Yank current directory" })

  map("n", "<Space>sr", [[:let @+ = @"<CR>]], { desc = "Copy unnamed register to system clipboard" })
  map("n", "<Space>sR", [[:let @" = @+<CR>]], { desc = "Copy system clipboard to unnamed register" })

  -- Trim system clipboard to 7 chars (for git commit sha)
  map("n", "<Space>s7", [[:let @+ = @+[0:6]<CR>]], { desc = "Trim system clipboard to 7 chars" })
end

local function setup_insert_mappings()
  map("i", "kj", "<Esc>", { desc = "Leave insert mode" })

  map("i", "<M-K>", "<C-K>", { desc = "Insert diagraph" })

  -- Start a new undo block so <C-U> can be undone separately from the preceding insert.
  map("i", "<C-U>", "<C-G>u<C-U>")

  map("i", "<M-o>", "<C-O>o", { desc = "Create new line below" })
  map("i", "<M-S-o>", "<C-O>O", { desc = "Create new line above" })

  map("i", "<M-5>", "<C-O>%", { desc = "Go to matched bracket" }, { remap = true })

  map("i", "<M-E>", "<Esc>Ea", { desc = "Go to WORD end" })
end

local function setup_shared_input_mappings()
  map({ "c", "i" }, "<C-G><C-G>", "<C-G>", { desc = "Insert <C-G>" })
  map({ "c", "i" }, "<C-G><C-F>", "vimrc#fzf#files_in_commandline()", { expr = true, desc = "Fill files" })

  -- xterm can send the same key code for <BS> and <C-H>.
  map({ "c", "i" }, "<C-G><BS>", "vimrc#fzf#mru#mru_in_commandline()", { expr = true, desc = "Fill MRU" })
  map({ "c", "i" }, "<C-G><C-H>", "vimrc#fzf#mru#mru_in_commandline()", { expr = true, desc = "Fill MRU" })
  map(
    { "c", "i" },
    "<C-G><C-M>",
    "vimrc#fzf#mru#directory_mru_in_commandline()",
    { expr = true, desc = "Fill directory MRU" }
  )

  map(
    { "c", "i" },
    "<C-G><C-P>",
    "vimrc#rg#current_type_option()",
    { expr = true, desc = "Fill current type option for ripgrep" }
  )
  map({ "c", "i" }, "<C-G><C-L>", "vimrc#rg#types_in_commandline()", { expr = true, desc = "Fill types for ripgrep" })

  -- TODO: Use one key to invoke fzf and expand to different filenames
  map({ "c", "i" }, "<C-G><C-^>", [[expand('%:t')]], { expr = true, desc = "Expand filename" })
  -- Alternative for ergonomic keyboards.
  map({ "c", "i" }, "<C-G><C-[>", [[expand('%:t')]], { expr = true, desc = "Expand filename" })
  map({ "c", "i" }, "<C-G><C-5>", [[expand('%:t:r')]], { expr = true, desc = "Expand filename without extension" })
  map({ "c", "i" }, "<C-G><C-4>", [[expand('%:p')]], { expr = true, desc = "Expand buffer folder with full path" })
  map({ "c", "i" }, "<C-G><C-R>", [[expand('%:h')]], { expr = true, desc = "Expand buffer folder" })

  map({ "c", "i" }, "<C-G><C-Y>", "vimrc#fugitive#commit_sha()", { expr = true, desc = "Fill commit sha" })
  map(
    { "c", "i" },
    "<C-G><C-I>",
    [[vimrc#fzf#git#commits_in_commandline(0, [])]],
    { expr = true, desc = "Fill commits" }
  )
  map(
    { "c", "i" },
    "<C-G><C-O>",
    [[vimrc#fzf#git#commits_in_commandline(1, [])]],
    { expr = true, desc = "Fill buffer commits" }
  )
  map({ "c", "i" }, "<C-X>b", "vimrc#git#get_current_branch()", { expr = true, desc = "Fill current branch" })
  map({ "c", "i" }, "<C-G><C-B>", "vimrc#fzf#git#branches_in_commandline()", { expr = true, desc = "Fill branches" })
  map({ "c", "i" }, "<C-G><C-T>", "vimrc#fzf#git#tags_in_commandline()", { expr = true, desc = "Fill tags" })
  map(
    { "c", "i" },
    "<C-G><C-X>",
    "vimrc#fzf#git#diff_files_in_commandline()",
    { expr = true, desc = "Fill diff files" }
  )
  map({ "c", "i" }, "<C-G><C-E>", "vimrc#git#get_email()", { expr = true, desc = "Fill git email" })

  map({ "c", "i" }, "<C-G>4", [[<C-R>=fnamemodify(@", ':p')<CR>]], { desc = "Insert register content with full path" })
  map(
    { "c", "i" },
    "<C-G>5",
    [[<C-R>=fnamemodify(@", ':t:r')<CR>]],
    { desc = "Insert register content without extension" }
  )
  map({ "c", "i" }, "<C-G>6", [[<C-R>=fnamemodify(@", ':t')<CR>]], { desc = "Insert register content filename" })
  map({ "c", "i" }, "<C-G>r", [[<C-R>=fnamemodify(@", ':h')<CR>]], { desc = "Insert register content folder" })

  map({ "c", "i" }, "<C-G>D", [[<C-R>=systemlist('env LC_ALL=C date +"%Y/%m/%d"')[0]<CR>]], { desc = "Insert date" })
  map(
    { "c", "i" },
    "<C-X><C-X>",
    "vimrc#fzf#shell_outputs_in_commandline()",
    { expr = true, desc = "Insert shell output" }
  )
end

local function setup_cmdline_mappings()
  map("c", "<M-n>", "<Down>", { desc = "Next command-line history" })
  map("c", "<M-p>", "<Up>", { desc = "Previous command-line history" })

  -- Use \b for grep and \<…\> for Vim searches.
  map(
    "c",
    "<C-G><C-W>",
    [["\\b" . expand('<cword>') . "\\b"]],
    { expr = true, desc = "Expand word with regex boundary" }
  )
  map(
    "c",
    "<C-G><C-A>",
    [["\\b" . expand('<cWORD>') . "\\b"]],
    { expr = true, desc = "Expand WORD with regex boundary" }
  )
  map("c", "<C-G>b", [["\<C-B>\\b\<C-E>\\b"]], { expr = true, desc = "Wrap word with regex boundary" })
  map("c", "<C-G>B", [["\<C-B>\\<\<C-E>\\>"]], { expr = true, desc = "Wrap word with vim boundary" })

  map("c", "<C-G><C-V>", "vimrc#utility#get_visual_selection()", { expr = true, desc = "Get visual selection" })

  -- Separate <C-\>e from the following expression with <Space>.
  map(
    "c",
    "<C-G>t",
    [[<C-\>e<Space>v:lua.require("vimrc.insert").trim_cmdline()<CR>]],
    { desc = "Trim command line content" }
  )
  map(
    "c",
    "<C-G>w",
    [[<C-\>e<Space>v:lua.require("vimrc.insert").delete_whole_word()<CR>]],
    { desc = "Delete whole word" }
  )
  map(
    "c",
    "<C-X><C-B>",
    [[<C-\>e<Space>v:lua.require("vimrc.cmdline").delete_subword()<CR>]],
    { desc = "Delete subword" }
  )

  map("c", "<C-G>d", "g:company_domain", { expr = true, desc = "Insert company domain" })
  map("c", "<C-G>e", "g:company_email", { expr = true, desc = "Insert company email" })

  -- Some buffers map q to :quit.
  map("n", [[\q:]], "q:", { desc = "Ex mode for command line history" })
  map("n", [[\q/]], "q/", { desc = "Ex mode for forward search history" })
  map("n", [[\q?]], "q?", { desc = "Ex mode for backward search history" })

  -- @: does not repeat commands run through vimrc#execute_and_save().
  map("n", "<M-x><M-x>", ":<C-P><CR>", { desc = "Execute last command" })
end

local function setup_search_mappings()
  map("x", "<M-s>", [[:s/\%V]], { desc = "Substitute visual selection" })

  map("n", "<M-s>", "<Plug>(search-prefix)", { remap = true })
  map("n", "<M-s><M-s>", "<M-s>")
  map("", "<Plug>(search-prefix)", "<NOP>")
  map("n", "<Plug>(search-prefix)f", "<Cmd>call vimrc#search#search_file(0)<CR>")
  map("n", "<Plug>(search-prefix)y", "<Cmd>call vimrc#search#search_hash(0)<CR>")
  map("n", "<Plug>(search-prefix)u", "<Cmd>call vimrc#search#search_url(0)<CR>")
  map("n", "<Plug>(search-prefix)i", "<Cmd>call vimrc#search#search_ip(0)<CR>")

  -- Search within visual selection
  map("x", "<M-/>", [[<Esc>/\%V]])
  map("x", "<M-?>", [[<Esc>?\%V]])

  -- Search in function
  map("", "<Space>sF", "vaf<M-/>", { remap = true })

  -- Find non-ASCII character
  map("", "<M-x>", "<Plug>(non-ascii-find)", { remap = true })
  map("", "<Plug>(non-ascii-find)", "<NOP>")
  map("n", "<Plug>(non-ascii-find)<M-n>", [[/[^\x00-\x7F]<CR>:nohlsearch<CR>]], { silent = true })
  map({ "x", "o" }, "<Plug>(non-ascii-find)<M-n>", [[/[^\x00-\x7F]<CR>]], { silent = true })
  map("n", "<Plug>(non-ascii-find)<M-p>", [[?[^\x00-\x7F]<CR>:nohlsearch<CR>]], { silent = true })
  map({ "x", "o" }, "<Plug>(non-ascii-find)<M-p>", [[?[^\x00-\x7F]<CR>]], { silent = true })
  map("x", "<Plug>(non-ascii-find)<M-s>", [[?[^\x00-\x7F]<CR>lo/[^\x00-\x7F]<CR>]], { silent = true })
  map("o", "<Plug>(non-ascii-find)<M-s>", ":<C-U>call vimrc#textobj#inner_surround_unicode()<CR>", { silent = true })
  map("x", "<Plug>(non-ascii-find)<M-S>", [[?[^\x00-\x7F]<CR>o/[^\x00-\x7F]<CR>l]], { silent = true })
  map("o", "<Plug>(non-ascii-find)<M-S>", ":<C-U>call vimrc#textobj#around_surround_unicode()<CR>", { silent = true })

  -- Find character past specified character
  map("n", "<M-p>", [[:<C-U>call vimrc#textobj#past_character(v:count1, 'n', v:true)<CR>]], { silent = true })
  map("x", "<M-p>", [[:<C-U>call vimrc#textobj#past_character(v:count1, 'v', v:true)<CR>]], { silent = true })
  map("o", "<M-p>", [[:<C-U>call vimrc#textobj#past_character(v:count1, 'o', v:true)<CR>]], { silent = true })
  map("n", "<M-P>", [[:<C-U>call vimrc#textobj#past_character(v:count1, 'n', v:false)<CR>]], { silent = true })
  map("x", "<M-P>", [[:<C-U>call vimrc#textobj#past_character(v:count1, 'v', v:false)<CR>]], { silent = true })
  map("o", "<M-P>", [[:<C-U>call vimrc#textobj#past_character(v:count1, 'o', v:false)<CR>]], { silent = true })
end

local function setup_text_object_mappings()
  -- ie = inner entire buffer
  map("o", "ie", ':exec "normal! ggVG"<CR>')
  map("x", "ie", ':<C-U>exec "normal! ggVG"<CR>')

  -- iV = current viewable text in the buffer
  map("o", "iV", ':exec "normal! HVL"<CR>')
  map("x", "iV", ':<C-U>exec "normal! HVL"<CR>')
end

local function setup_diff_mappings()
  map("n", "<M-d>t", ":windo diffthis<CR>")
  map("n", "<M-d>o", ":windo diffoff<CR>")
  map("n", "<M-d>h", ":diffthis<CR>:wincmd l<CR>:diffthis<CR>:2wincmd h<CR>:diffthis<CR>")
  map("n", "<M-d>v", ":diffthis<CR>:wincmd j<CR>:diffthis<CR>:2wincmd k<CR>:diffthis<CR>")
  if choose.is_enabled_plugin("vim-floaterm") then
    map("n", "<M-d>f", function()
      require("vimrc.diff").diff_in_delta()
    end)
  end
end

mapping.setup_mapping = function()
  setup_tab_mappings()
  setup_window_mappings()
  setup_editor_mappings()
  setup_navigation_mappings()
  setup_editing_mappings()
  setup_clipboard_mappings()
  setup_insert_mappings()
  setup_shared_input_mappings()
  setup_cmdline_mappings()
  setup_search_mappings()
  setup_text_object_mappings()
  setup_diff_mappings()
end

-- TODO: Think of a better way to organize functions, commands, and mappings
mapping.setup_command = function()
  command("HelptagsAll", [[lua require('vimrc.utils').helptags_all()]], {})

  command("ToggleIndent", [[lua require('vimrc.toggle').toggle_indent()]], {})
  command("ToggleFold", [[lua require('vimrc.toggle').toggle_fold_method()]], {})
  map("n", "cof", ":ToggleFold<CR>")

  -- LastTab
  command("LastTab", [[call vimrc#last_tab#jump(<count>)]], { count = true, bar = true })
  map("n", "<M-1>", ":call vimrc#last_tab#jump(v:count)<CR>")

  local last_tab_augroup_id = vim.api.nvim_create_augroup("last_tab_settings", {})
  vim.api.nvim_create_autocmd({ "TabLeave" }, {
    group = last_tab_augroup_id,
    pattern = "*",
    callback = function()
      local tabpage = vim.api.nvim_get_current_tabpage()
      vim.fn["vimrc#last_tab#insert"](vim.api.nvim_tabpage_get_number(tabpage))
    end,
  })
  vim.api.nvim_create_autocmd({ "TabClosed" }, {
    group = last_tab_augroup_id,
    pattern = "*",
    callback = function()
      vim.fn["vimrc#last_tab#clear_invalid"]()
    end,
  })

  -- Toggle parent folder tag
  command("ToggleParentFolderTag", [[lua require('vimrc.toggle').toggle_parent_folder_tag()]], {})
  map("n", "yoP", ":ToggleParentFolderTag<CR>", { silent = true })

  -- Display file size
  command("FileSize", [[call vimrc#utility#file_size(<q-args>)]], { nargs = 1, complete = "file" })

  -- Set tab size
  command("SetTabSize", [[call vimrc#utility#set_tab_size(<q-args>)]], { nargs = 1 })

  command("GetCursorSyntax", [[echo vimrc#utility#get_cursor_syntax()]], {})

  -- Find the cursor
  command("FindCursor", [[call vimrc#utility#blink_cursor_location()]], {})

  command("ClearWinfixsize", [[call vimrc#clear_winfixsize()]], {})

  command("ClearRegisters", [[call vimrc#utility#clear_registers(<q-args>)]], { nargs = 1 })

  command("MakeTodo", function(opts)
    require("vimrc.todo").make_todo(opts.line1, opts.line2)
  end, { range = true })

  -- Convenient command to see the difference between the current buffer and the
  -- file it was loaded from, thus the changes you made.
  -- Only define it when not defined already.
  if vim.fn.exists(":DiffOrig") ~= 2 then
    command("DiffOrig", [[call vimrc#utility#diff_original()]], {})
  end

  -- Delete inactive buffers
  command("Bdi", function(opts)
    local args = opts.fargs
    if opts.bang then
      table.insert(args, "bang")
    end

    require("vimrc.buffer").delete_inactive_buffers(unpack(args))
  end, { bang = true, nargs = "*" })
  map("n", "Zd", [[:Bdi<CR>]])
  map("n", "ZD", [[:Bdi!<CR>]])
  map("n", "Z<C-D>", [[:Bdi! include_modified<CR>]])
  map("n", "Zw", [[:Bdi wipeout<CR>]])
  map("n", "ZW", [[:Bdi! wipeout<CR>]])
  map("n", "Z<C-W>", [[:Bdi! wipeout include_modified<CR>]])

  -- Delete scratch buffers
  command("Bds", function()
    require("vimrc.buffer").delete_hidden_scratch_buffers()
  end, {})
  map("n", "Zs", [[<Cmd>Bds<CR>]])

  command("TrimWhitespace", [[call vimrc#utility#trim_whitespace()]], {})

  command("ReplaceNulWithNewline", function()
    vim.cmd([[%s/\^@/\r/g]])
  end, {})

  command("DisplayChar", [[lua require("vimrc.utils").display_char()]], {})

  -- TODO: Use lazy.nvim to reload neovim config

  command("QuickfixOutput", [[call vimrc#quickfix#execute(<f-args>)]], { nargs = 1, complete = "command" })
  map("n", "<Leader>oq", [[:execute 'QuickfixOutput '.input('OuickfixOutput: ', '', 'command')<CR>]])
  command("LocationOutput", [[call vimrc#quickfix#loc_execute(<f-args>)]], { nargs = 1, complete = "command" })
  map("n", "<Leader>ol", [[:execute 'LocationOutput '.input('LocationOutput: ', '', 'command')<CR>]])

  command("QuickfixFromCurrentBuffer", [[call vimrc#quickfix#build_from_buffer(bufnr())]], {})
  command("QuickfixFromBuffer", [[call vimrc#quickfix#build_from_buffer(<f-args>)]], { nargs = 1 })

  if not check.os_is("windows") then
    command("Args", [[echo system("ps -o command= -p " . getpid())]], {})
  end

  -- TODO: Check if this can be replaced with `:drop`
  command("Switch", function(opts)
    require("vimrc.open").switch(opts.args, "edit")
  end, { nargs = 1, complete = "file" })
  -- TODO: Check if this can be replaced with `:tab drop`
  command("TabSwitch", function(opts)
    require("vimrc.open").switch(opts.args, "tabedit")
  end, { nargs = 1, complete = "file" })
  command("TabOpen", function(opts)
    require("vimrc.open").tab(opts.args)
  end, { nargs = 1, complete = "file" })
  command("InspectObject", function(opts)
    require("vimrc.inspect").inspect(vim.fn.luaeval(opts.args))
  end, { nargs = "*", complete = "lua" })
  command("InspectEvalString", function(opts)
    local inspect = require("vimrc.inspect")
    inspect.inspect_eval_string(opts.args)
  end, { nargs = "*", complete = "lua" })
  command("InspectLsp", function(opts)
    local lsp_server_name = opts.args
    local inspect = require("vimrc.inspect")
    inspect.inspect_eval_string("vim.lsp.get_clients({name='" .. lsp_server_name .. "'})")
  end, { nargs = 1 })

  command("ToggleOpenUrlForceLocal", function()
    require("vimrc.mapping").toggle_open_url_force_local()
  end, {})

  local initial_working_directory = vim.fn.getcwd()
  command("ResetWorkingDirectory", function()
    vim.cmd.cd(initial_working_directory)
  end, {})

  -- Add space between English word and Chinese word
  command("AddSpaceBetweenEnglishAndChinese", function()
    -- NOTE: English word: [\da-zA-Z]
    -- NOTE: Chinese word: [\u4E00-\u9FA5]
    vim.cmd([[%s/[\da-zA-Z]\zs\ze[\u4E00-\u9FA5]/ /g]]) -- Add space between English word and Chinese word
    vim.cmd([[%s/[\u4E00-\u9FA5]\zs\ze[\da-zA-Z]/ /g]]) -- Add space between Chinese word and English word
  end, {})

  command("Weather", function(opts)
    local url = "https://wttr.in/" .. opts.args .. "?T"
    vim.cmd("! curl " .. url)
  end, { nargs = 1 })
end

mapping.setup_secret_mapping = function()
  local has_secret_mapping, secret_mapping = pcall(require, "secret.mapping")

  if has_secret_mapping then
    secret_mapping.setup()
  end
end

mapping.setup = function()
  mapping.setup_command()
  mapping.setup_mapping()
  mapping.setup_secret_mapping()
end

return mapping
