" Run with: nvim --headless -u NONE -i NONE -S spec/fzf_sync_spec.vim
lua vim.opt.rtp:prepend(vim.fn.getcwd())

function! s:finish(opts, code, timer) abort
  call a:opts.exit(a:code)
  if a:code == 0
    call a:opts.sink('selected path')
  endif
endfunction

function! s:runner(opts) abort
  if get(a:opts, 'fail', 0)
    throw 'launch failed'
  endif
  if get(a:opts, 'async', 0)
    " Keep one selection pending beyond the first wait() interval.
    let delay = a:opts.code == 0 ? 20 : 0
    call timer_start(delay, function('s:finish', [a:opts, a:opts.code]))
  else
    call s:finish(a:opts, a:opts.code, 0)
  endif
  return []
endfunction

function! s:sink(results, value) abort
  call add(a:results, a:value)
endfunction

function! s:exit(codes, code) abort
  call add(a:codes, a:code)
endfunction

for s:async in [0, 1]
  for s:code in [0, 1, 2, 130]
    let s:results = []
    let s:codes = []
    let s:opts = {'async': s:async, 'code': s:code,
          \ 'sink': function('s:sink', [s:results]),
          \ 'exit': function('s:exit', [s:codes])}
    let s:Exit = s:opts.exit
    call assert_equal([], vimrc#fzf#call_sync(function('s:runner'), [s:opts], 0))
    call assert_equal(s:code == 0 ? ['selected path'] : [], s:results)
    call assert_equal([s:code], s:codes)
    call assert_equal(s:Exit, s:opts.exit)
  endfor
endfor

try
  call vimrc#fzf#call_sync(function('s:runner'), [{'fail': 1}], 0)
  call assert_report('Expected launch failure')
catch /launch failed/
endtry

function! s:terminal_runner(opts) abort
  enew
  call nvim_open_term(bufnr(), {})
  setfiletype fzf
  call timer_start(0, function('s:finish', [a:opts, 130]))
  return []
endfunction

" A terminal fallback must return to the input loop before fzf can exit.
let s:codes = []
let s:results = []
call vimrc#fzf#call_sync(function('s:terminal_runner'), [{
      \ 'exit': function('s:exit', [s:codes]),
      \ 'sink': function('s:sink', [s:results])}], 0)
call assert_equal([], s:codes, 'terminal fallback must not wait for exit')
call assert_equal('terminal', &buftype)
call assert_match('fzf could not open a tmux popup', execute('messages'))
call assert_equal(0, wait(1000, { -> !empty(s:codes) }, 10))
call assert_equal([130], s:codes)
call assert_equal([], s:results)
bwipeout!

" Exercise all value-returning helpers against an asynchronous fzf API.
lua vim.opt.rtp:prepend(vim.fn.getcwd() .. "/spec/fixtures/fzf")
let g:misc_fzf_action = {}
let g:fzf_action = {}
let g:fzf_tmux_layout = {'tmux': '90%,80%'}
let g:neomru#file_mru_path = tempname()
let g:neomru#directory_mru_path = tempname()
call writefile(['header'], g:neomru#file_mru_path)
call writefile(['header'], g:neomru#directory_mru_path)
lua package.loaded['vimrc.plugins.blink_cmp'] = {disable=function() end, enable=function() end}
source autoload/vimrc/fzf/mru.vim
source autoload/vimrc/fzf/git.vim
source autoload/vimrc/fzf/chinese.vim
source autoload/vimrc/rg.vim

" Only an unknown filename with a nonempty filetype needs rg --type-list.
let s:bin = tempname()
call mkdir(s:bin)
call writefile(['#!/bin/sh', 'echo "$@" >> "$0.log"', 'echo "rust: *.rs"'], s:bin . '/rg')
call setfperm(s:bin . '/rg', 'rwx------')
let s:path = $PATH
try
  let $PATH = s:bin . ':' . $PATH
  enew
  setlocal filetype=
  call assert_equal('', vimrc#rg#current_type_option())
  file example.lua
  call assert_equal('-tlua', vimrc#rg#current_type_option())
  call assert_false(filereadable(s:bin . '/rg.log'))
  file example.unknown
  setlocal filetype=rust
  call assert_equal('-trust', vimrc#rg#current_type_option())
  call assert_equal(['--type-list'], readfile(s:bin . '/rg.log'))
finally
  let $PATH = s:path
  bwipeout!
endtry

" The buffer-local commit picker resolves the Git root and runs git show with the current path.
" Use a small history even when the suite runs from an exported source tree.
try
  lua << EOF
local repo = vim.fn.tempname()
vim.fn.mkdir(repo, "p")
vim.fn.writefile({ "one", "two", "three", "four" }, repo .. "/sample")
vim.api.nvim_set_current_dir(repo)
-- Simulate a caller with an object store outside the temporary repository.
local external_objects = vim.fn.tempname()
vim.env.GIT_OBJECT_DIRECTORY = external_objects
vim.env.GIT_CONFIG_GLOBAL, vim.env.GIT_CONFIG_NOSYSTEM = "/dev/null", "1"
local overrides = vim.system({ "git", "rev-parse", "--local-env-vars" }, { text = true }):wait()
assert(overrides.code == 0, overrides.stderr)
for name in overrides.stdout:gmatch("%S+") do
  vim.env[name] = nil
end
for _, args in ipairs({
  { "init", "-q" },
  { "add", "sample" },
  { "-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "maintenance.auto=false", "commit", "-qm", "fixture" },
}) do
  local result = vim.system(vim.list_extend({ "git" }, args)):wait()
  assert(result.code == 0, result.stderr)
end
assert(not vim.uv.fs_stat(external_objects), "Git wrote to the caller's object store")
EOF
catch
  echomsg v:exception
  cquit
endtry
let s:helpers = [
      \ ['vimrc#fzf#files_in_commandline', [], 'path with spaces', 'path with spaces'],
      \ ['vimrc#fzf#shell_outputs_in_commandline', ['printf chosen'], 'chosen', 'chosen'],
      \ ['vimrc#fzf#choices_in_commandline', [['first', 'second']], 'second', 'second'],
      \ ['vimrc#fzf#mru#mru_in_commandline', [], 'recent', 'recent'],
      \ ['vimrc#fzf#mru#directory_mru_in_commandline', [], '/directory', '/directory'],
      \ ['vimrc#fzf#git#commits_in_commandline', [0, []], 'abcdef12 subject', 'abcdef12'],
      \ ['vimrc#fzf#git#branches_in_commandline', [], 'branch', 'branch'],
      \ ['vimrc#fzf#git#tags_in_commandline', [], 'tag', 'tag'],
      \ ['vimrc#fzf#git#diff_files_in_commandline', [], 'changed', 'changed'],
      \ ['vimrc#rg#types_in_commandline', [], 'python', '-tpy'],
      \ ['vimrc#fzf#chinese#punctuations_in_insert_mode', [], "comma\t，", '，']]
for s:helper in s:helpers
  for s:code in [0, 130]
    let g:fzf_test_code = s:code
    let g:fzf_test_selection = s:helper[2]
    call assert_equal(s:code == 0 ? s:helper[3] : '', call(s:helper[0], s:helper[1]), s:helper[0])
  endfor
endfor

try
  lua require("core.mapping").setup_mapping()
  lua require("vimrc.plugins.fzf").setup_mapping()
catch
  echomsg v:exception
  cquit
endtry

" Background callbacks must be able to redraw another buffer while fzf waits.
let s:tmux = getenv('TMUX')
let $TMUX = 'fixture'
let s:panel = nvim_create_buf(v:false, v:true)
function! s:refresh(timer) abort
  call nvim_buf_set_lines(s:panel, 0, -1, v:false, ['updated'])
endfunction

cnoremap <F6> <Cmd>let g:fzf_test_line = getcmdline()<CR>
let g:fzf_test_selection = '路 徑'
for g:fzf_test_code in [0, 130]
  let s:expected = g:fzf_test_code == 0 ? '前路 徑!後' : '前!後'
  for s:mode in ['i', ':']
    call nvim_buf_set_lines(s:panel, 0, -1, v:false, ['pending'])
    call timer_start(0, function('s:refresh'))
    let s:end = s:mode == 'i' ? "\<Esc>" : "\<F6>\<C-C>"
    call feedkeys(s:mode . "前後\<Left>\<C-G>\<C-F>!" . s:end, 'xt')
    call assert_equal(['updated'], getbufline(s:panel, 1))
    call assert_equal(s:expected, s:mode == 'i' ? getline(1) : g:fzf_test_line)
    %delete _
  endfor
endfor
cunmap <F6>
unlet g:fzf_test_line
let g:fzf_test_code = 0
let g:fzf_test_selection = "a\tb"
call feedkeys("A[\<C-G>\<C-F>]\<Esc>", 'xt')
let g:fzf_test_selection = 'must not reopen'
call feedkeys('.', 'xt')
call assert_equal("[a\tb][a\tb]", getline(1))
%delete _
let g:fzf_test_selection = "comma\t，"
for s:keys in ["\<M-x>\<M-p>", "\<M-x>\<M-c>"]
  call feedkeys('i字' . s:keys . "文\<Esc>", 'xt')
  call assert_equal('字，文', getline(1), keytrans(s:keys))
  enew!
endfor

" Never send the selection to a different input target after a background callback.
lua _G.fzf_test_notify = vim.notify
try
  lua << EOF
local warnings = {}
vim.notify = function(message, level)
  table.insert(warnings, { message, level })
end
local source = vim.api.nvim_get_current_buf()
local other = vim.api.nvim_create_buf(false, true)
vim.g.fzf_test_selection = "selected"
vim.schedule(function() vim.api.nvim_set_current_buf(other) end)
vim.fn.feedkeys(vim.keycode("i<C-G><C-F><Esc>"), "xt")
vim.fn.assert_equal(other, vim.api.nvim_get_current_buf())
vim.fn.assert_equal("", vim.api.nvim_get_current_line())
vim.api.nvim_set_current_buf(source)
vim.fn.assert_equal("", vim.api.nvim_get_current_line())

-- Only the window changes when two splits show the same buffer.
local original_win = vim.api.nvim_get_current_win()
vim.cmd.split()
local split = vim.api.nvim_get_current_win()
vim.schedule(function() vim.api.nvim_set_current_win(original_win) end)
vim.fn.feedkeys(vim.keycode("i<C-G><C-F><Esc>"), "xt")
vim.fn.assert_equal(original_win, vim.api.nvim_get_current_win())
vim.fn.assert_equal(source, vim.api.nvim_get_current_buf())
vim.fn.assert_equal("", vim.api.nvim_get_current_line())
vim.api.nvim_win_close(split, true)

-- Without tmux the picker would return before its sink runs.
vim.env.TMUX = nil
vim.g.fzf_test_file_calls = {}
vim.fn.feedkeys(vim.keycode("i<C-G><C-F><Esc>"), "xt")
vim.fn.assert_equal(0, #vim.g.fzf_test_file_calls)
vim.fn.assert_equal({
  { "fzf input target changed. Selection discarded.", vim.log.levels.WARN },
  { "fzf input target changed. Selection discarded.", vim.log.levels.WARN },
  { "fzf input completion requires tmux", vim.log.levels.WARN },
}, warnings)
EOF
catch
  call assert_report(v:exception)
finally
  lua vim.notify, _G.fzf_test_notify = _G.fzf_test_notify, nil
  unlet! g:fzf_test_file_calls
  call setenv('TMUX', s:tmux)
endtry

" Reject unnamed buffers and failed Git probes before opening a picker.
enew!
for s:path in ['', tempname()]
  if !empty(s:path)
    execute 'file ' . fnameescape(s:path)
  endif
  unlet! g:fzf_test_options
  call assert_equal('', vimrc#fzf#git#commits_in_commandline(1, []))
  call assert_false(exists('g:fzf_test_options'), 'Unexpected commit picker for ' . s:path)
endfor

" Commit pickers reserve Ctrl-S for sorting.
let g:fzf_action = {'ctrl-s': 'split', 'ctrl-x': 'split', 'ctrl-v': 'vsplit'}
let g:fzf_test_code = 0
let g:fzf_test_accept_key = 'ctrl-y'
let g:fzf_test_selection = 'abcdef12 subject'
edit sample
for s:buffer_local in [0, 1]
  let s:trace = tempname()
  let s:old_trace = getenv('GIT_TRACE')
  try
    let $GIT_TRACE = s:trace
    call assert_equal('abcdef12', vimrc#fzf#git#commits_in_commandline(s:buffer_local, []))
  finally
    call setenv('GIT_TRACE', s:old_trace)
  endtry
  let s:probes = filter(readfile(s:trace), { _, line -> line =~# 'git show ' })
  call assert_equal(s:buffer_local, len(s:probes))
  if s:buffer_local
    call assert_match('--no-patch --format=', get(s:probes, 0, ''))
  endif
  call assert_true(index(g:fzf_test_options, '--bind=ctrl-s:toggle-sort') >= 0)
  let s:expect = filter(copy(g:fzf_test_options), { _, option -> option =~# '^--expect=' })
  call assert_equal(1, len(s:expect))
  let s:keys = split(strpart(get(s:expect, 0, ''), len('--expect=')), ',')
  call assert_equal(s:buffer_local ? ['ctrl-d', 'ctrl-v', 'ctrl-x', 'ctrl-y']
        \ : ['ctrl-v', 'ctrl-x', 'ctrl-y'], sort(s:keys))
  call assert_equal('split', g:fzf_action['ctrl-s'])
endfor

lua require("vimrc.plugins.fzf").setup_command()
let s:actions = copy(g:fzf_action)
let s:commit_actions = {'ctrl-x': 'split', 'ctrl-v': 'vsplit'}
call cursor(4, 3)
let s:view = winsaveview()
unlet! g:fzf_test_commits
Commits --max-count=2
call assert_equal([0, 1, line('$'), '--max-count=2', {'placeholder': ''}, 0, s:commit_actions, s:view],
      \ get(g:, 'fzf_test_commits', []))
call assert_equal(s:actions, g:fzf_action)

let s:view = winsaveview()
unlet! g:fzf_test_commits
2,3BCommits! --all
call assert_equal([1, 2, 3, '--all', {'placeholder': ''}, 1, s:commit_actions, s:view],
      \ get(g:, 'fzf_test_commits', []))
call assert_equal(s:actions, g:fzf_action)

let g:fzf_test_commits_fail = 1
let s:view = winsaveview()
unlet! g:fzf_test_commits
try
  BCommits
  call assert_report('Expected commit picker launch failure')
catch /commit picker launch failed/
endtry
call assert_equal([1, 1, line('$'), '', {'placeholder': ''}, 0, s:commit_actions, s:view],
      \ get(g:, 'fzf_test_commits', []))
call assert_equal(s:actions, g:fzf_action)

" CustomFiles defaults omitted fields and keeps colons inside the pattern.
let s:fd_command = 'fd --no-ignore --hidden --follow'
for [s:command, s:folder, s:option, s:pattern, s:bang] in [
      \ ['CustomFiles', '', '', '', 0],
      \ ['CustomFiles nested folder', 'nested folder', '', '', 0],
      \ ['CustomFiles nested:--type f', 'nested', '--type f', '', 0],
      \ ["CustomFiles ::a:b's pattern", '', '', "a:b's pattern", 0],
      \ ['CustomFiles! nested:--type f:a:b', 'nested', '--type f', 'a:b', 1]]
  let g:fzf_test_file_calls = []
  try
    execute s:command
    call assert_equal([[s:folder, {'source': s:fd_command . ' ' . s:option . ' ' . shellescape(s:pattern)}, s:bang]],
          \ g:fzf_test_file_calls, s:command)
  catch
    call assert_report(s:command . ': ' . v:exception)
  endtry
endfor
unlet g:fzf_test_file_calls

" DirectoryFiles must chain after fzf's callback even if no DirChanged fires.
lua << EOF
package.loaded["vimrc.plugins.oil"] = {
  use_oil_fzf_action = function(open)
    vim.g.fzf_test_oil_files = true
    open()
  end,
}
EOF
let g:fzf_test_file_calls = []
let s:original_cwd = getcwd()
let s:cwd = tempname()
let s:selected = s:cwd . '/selected folder'
call mkdir(s:selected, 'p')
execute 'lcd ' . fnameescape(s:cwd)
DirectoryFiles
let s:first_picker = get(g:fzf_test_file_calls, 0, [])
call assert_equal(simplify(s:cwd . '/'), get(s:first_picker, 0, ''))
call s:first_picker[1].sinklist([])
call s:first_picker[1].sinklist(['other folder', 'selected folder'])
call assert_equal(1, len(g:fzf_test_file_calls))
call assert_equal(0, wait(1000, { -> len(g:fzf_test_file_calls) == 2 }))
if v:lua.require('vimrc.choose').is_enabled_plugin('oil.nvim')
  call assert_true(get(g:, 'fzf_test_oil_files', v:false))
endif
let s:second_picker = get(g:fzf_test_file_calls, 1, [])
call assert_equal(s:selected, get(s:second_picker, 0, ''))
call assert_equal(s:cwd, getcwd())
if has_key(get(s:second_picker, 1, {}), 'exit')
  call s:second_picker[1].exit(130)
  call assert_equal(s:cwd, getcwd())
  let s:source_win = win_getid()
  call s:second_picker[1].exit(0)
  execute 'lcd ' . fnameescape(s:selected)
  execute 'split ' . fnameescape(s:selected . '/result')
  execute 'lcd ' . fnameescape(s:cwd)
  call assert_equal(0, wait(1000, { -> getcwd() ==# s:selected }))
  call assert_equal(s:cwd, getcwd(win_id2win(s:source_win)))
  close
  let s:global_cwd = getcwd(-1, -1)
  execute 'tcd ' . fnameescape(s:cwd)
  call s:second_picker[1].exit(0)
  execute 'lcd ' . fnameescape(s:selected)
  " A symlink match can open a buffer whose resolved path is outside the picker directory.
  execute 'split ' . fnameescape(s:cwd . '/external result')
  execute 'tcd ' . fnameescape(s:cwd)
  call assert_equal(0, wait(1000, { -> getcwd() ==# s:selected }))
  call assert_equal(s:cwd, getcwd(win_id2win(s:source_win)))
  call assert_equal(1, haslocaldir(-1))
  call assert_equal(s:global_cwd, getcwd(-1, -1))
  close
else
  call assert_report('Missing DirectoryFiles exit callback')
endif
execute 'lcd ' . fnameescape(fnamemodify(s:cwd, ':h'))
call assert_equal(2, len(g:fzf_test_file_calls))
call vimrc#fzf#dir#directory_files_sink(0, s:selected)
call assert_equal(s:selected, get(get(g:fzf_test_file_calls, 2, []), 0, ''))
execute 'lcd ' . fnameescape(s:original_cwd)
call delete(s:selected, 'd')
call delete(s:cwd, 'd')
unlet g:fzf_test_file_calls

call delete(g:neomru#file_mru_path)
call delete(g:neomru#directory_mru_path)

if !empty(v:errors)
  for s:error in v:errors
    echom s:error
  endfor
  cquit
endif
echom 'fzf sync: selection, cancellation, errors, existing exit hook, option preservation passed'
qa!
