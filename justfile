update_plugins:
	@echo 'Update plugins'
	git add lazy-lock.json
	git commit -m 'chore(lazy.nvim): update plugins'

[parallel]
test: _test_core_and_diffview _test_git_and_fzf _test_provider _test_glr test_reader

# Stagger preview processes and Git fixtures without serializing the full suite.
_test_core_and_diffview: _test_core _test_diffview
_test_git_and_fzf: _test_git_review_base _test_fzf

[parallel]
test_reader: (_reader_cases "draft existing-draft tags note.md note.markdown dynamic symlink alias-note") \
             (_reader_cases "parent marker strict rust limited-draft limited-tags main default-vault")

_reader_cases $scenarios:
	@set -eu; home="$(mktemp -d /tmp/nvim-reader.XXXXXX)"; \
	plugins="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/lazy"; \
	test -d "$plugins/lazy.nvim" || { echo "Missing installed plugins in $plugins" >&2; exit 1; }; \
	mkdir -p "$home/.vim" "$home/config" "$home/share/nvim" "$home/work" "$home/bin"; \
	printf '%s\n' '#!/bin/sh' 'echo "$READER_CASE ${0##*/}" >> "$HOME/downloads"' 'exit 1' > "$home/bin/curl"; \
	chmod +x "$home/bin/curl"; \
	ln -s curl "$home/bin/wget"; \
	export PATH="$home/bin:$PATH"; \
	for tool in curl wget; do \
	  if [ ! -x "$home/bin/$tool" ] || [ "$(command -v "$tool")" != "$home/bin/$tool" ]; then \
	    echo "Cannot intercept $tool with $home/bin/$tool" >&2; exit 1; \
	  fi; \
	done; \
	ln -s "$PWD" "$home/config/nvim"; \
	ln -s "$PWD/package.json" "$PWD/snippets" "$PWD/vimrc" "$home/.vim/"; \
	ln -s "$plugins" "$home/share/nvim/lazy"; \
	cp "$PWD/lazy-lock.json" "$home/lazy-lock.json"; \
	export HOME="$home" NVIM_APPNAME=nvim XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/share"; \
	export XDG_STATE_HOME="$home/state" XDG_CACHE_HOME="$home/cache" XDG_RUNTIME_DIR="$home" NVIM_LOG_FILE="$home/nvim.log"; \
	cd "$home/work"; \
	for scenario in $scenarios; do \
	  mode=reader; if [ "$scenario" = main ]; then mode=main; fi; \
	  VIM_MODE="$mode" READER_CASE="$scenario" timeout -k 2 20 nvim --headless -n -i NONE -u "$XDG_CONFIG_HOME/nvim/spec/reader_init.lua" \
	    -c 'lua local ok, err = pcall(dofile, vim.fn.stdpath("config") .. "/spec/reader_mode_check.lua"); if not ok then print(err); vim.cmd("cquit 1") end'; \
	done; \
	if [ -s "$home/downloads" ]; then \
	  echo "Unexpected reader downloads:" >&2; cat "$home/downloads" >&2; exit 1; \
	fi

_test_core:
	@busted
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-palette.XXXXXX)" timeout 10 nvim --headless -u NONE -i NONE -c 'luafile spec/command_palette_check.lua'
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-codesettings.XXXXXX)" timeout 30 nvim -u NONE -i NONE -n --headless -l spec/codesettings_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-lsp-signcolumn.XXXXXX)" timeout 10 nvim -u NONE -i NONE -n --headless -l spec/lsp_signcolumn_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-mason-install.XXXXXX)" timeout 10 nvim -u spec/mason_install_check.lua -i NONE -n --headless --noplugin
	@MASON_INSTALL_CASE=takeover XDG_STATE_HOME="$(mktemp -d /tmp/nvim-mason-install.XXXXXX)" timeout 10 nvim -u spec/mason_install_check.lua -i NONE -n --headless --noplugin
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-which-key.XXXXXX)" timeout 10 nvim -u NONE -i NONE -n --headless -l spec/which_key_timeout_check.lua
	@lualine_home="$(mktemp -d /tmp/nvim-lualine.XXXXXX)" && \
	  XDG_STATE_HOME="$lualine_home/state" XDG_RUNTIME_DIR="$lualine_home" \
	  timeout 10 nvim -u NONE -i NONE -n --headless -l spec/lualine_tabline_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-sidekick-quit.XXXXXX)" timeout 10 nvim -u NONE -i NONE -n --headless -l spec/sidekick_quit_check.lua
	@gitlab_test_home="$(mktemp -d /tmp/nvim-gitlab-browser.XXXXXX)" && \
	  XDG_STATE_HOME="$gitlab_test_home/state" XDG_CACHE_HOME="$gitlab_test_home/cache" \
	  timeout -k 2 10 nvim -u NONE -i NONE -n --headless -l spec/gitlab_browser_check.lua
	@gitlab_home="$(mktemp -d /tmp/nvim-gitlab-update.XXXXXX)" && \
	  XDG_STATE_HOME="$gitlab_home/state" XDG_CACHE_HOME="$gitlab_home/cache" XDG_RUNTIME_DIR="$gitlab_home" \
	  timeout -k 2 15 nvim -u NONE -i NONE -n --headless -l spec/gitlab_update_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-gitlab-discussions.XXXXXX)" timeout 10 nvim -u NONE -i NONE -n --headless -l spec/gitlab_discussions_cleanup_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-emmylua.XXXXXX)" timeout 10 nvim -u NONE -i NONE -n --headless -l spec/emmylua_bridge_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-smart-open.XXXXXX)" nvim -u NONE -i NONE -n --headless -l spec/smart_open_sqlite_check.lua

_test_fzf:
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-fzf-sync.XXXXXX)" timeout 15 nvim --headless -u NONE -i NONE -S spec/fzf_sync_spec.vim
	@fzf_home="$(mktemp -d /tmp/nvim-fzf-preview.XXXXXX)" && \
	  XDG_STATE_HOME="$fzf_home/state" XDG_CACHE_HOME="$fzf_home/cache" XDG_RUNTIME_DIR="$fzf_home" \
	  timeout -k 2 25 nvim --headless -u NONE -i NONE -n -l spec/fzf_preview_check.lua

_test_review: _test_git_review_base _test_diffview

_test_git_review_base:
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-git-review-base.XXXXXX)" timeout -k 2 10 nvim -u NONE -i NONE -n --headless -l spec/git_review_base_check.lua

_test_diffview:
	@diffview_test_home="$(mktemp -d /tmp/nvim-diffview-other.XXXXXX)" && \
	  XDG_STATE_HOME="$diffview_test_home/state" XDG_CACHE_HOME="$diffview_test_home/cache" \
	  timeout -k 2 15 nvim --headless -u NONE -i NONE -n -l spec/diffview_other_check.lua

_test_provider:
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-provider.XXXXXX)" timeout 30 nvim -u NONE -i NONE -n --headless -l spec/python_provider_check.lua

_test_glr:
	@set -eu; glr_home="$(mktemp -d /tmp/nvim-glr.XXXXXX)"; \
	  XDG_STATE_HOME="$glr_home/state" XDG_CACHE_HOME="$glr_home/cache" XDG_RUNTIME_DIR="$glr_home" \
	  GLR_TEST_STATE_FILE="$glr_home/state-path" \
	  timeout -k 2 25 nvim -u NONE -i NONE -n --headless -l spec/glr_check.lua; \
	  read -r state_dir < "$glr_home/state-path"; \
	  if [ -e "$state_dir" ]; then echo "GLR state left behind: $state_dir" >&2; exit 1; fi
