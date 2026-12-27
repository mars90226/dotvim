update_plugins:
	@echo 'Update plugins'
	git add lazy-lock.json
	git commit -m 'chore(lazy.nvim): update plugins'

[parallel]
test: _test_core _test_provider _test_glr

_test_core:
	@busted
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-fzf-sync.XXXXXX)" timeout 15 nvim --headless -u NONE -i NONE -S spec/fzf_sync_spec.vim
	@fzf_home="$(mktemp -d /tmp/nvim-fzf-preview.XXXXXX)" && \
	  XDG_STATE_HOME="$fzf_home/state" XDG_CACHE_HOME="$fzf_home/cache" XDG_RUNTIME_DIR="$fzf_home" \
	  timeout -k 2 25 nvim --headless -u NONE -i NONE -n -l spec/fzf_preview_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-palette.XXXXXX)" timeout 10 nvim --headless -u NONE -i NONE -c 'luafile spec/command_palette_check.lua'
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-codesettings.XXXXXX)" timeout 30 nvim -u NONE -i NONE -n --headless -l spec/codesettings_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-lsp-signcolumn.XXXXXX)" timeout 10 nvim -u NONE -i NONE -n --headless -l spec/lsp_signcolumn_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-mason-install.XXXXXX)" timeout 10 nvim -u spec/mason_install_check.lua -i NONE -n --headless --noplugin
	@MASON_INSTALL_CASE=takeover XDG_STATE_HOME="$(mktemp -d /tmp/nvim-mason-install.XXXXXX)" timeout 10 nvim -u spec/mason_install_check.lua -i NONE -n --headless --noplugin
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-which-key.XXXXXX)" timeout 10 nvim -u NONE -i NONE -n --headless -l spec/which_key_timeout_check.lua
	@lualine_home="$(mktemp -d /tmp/nvim-lualine.XXXXXX)" && \
	  XDG_STATE_HOME="$lualine_home/state" XDG_RUNTIME_DIR="$lualine_home" \
	  timeout 10 nvim -u NONE -i NONE -n --headless -l spec/lualine_tabline_check.lua
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-git-review-base.XXXXXX)" timeout -k 2 10 nvim -u NONE -i NONE -n --headless -l spec/git_review_base_check.lua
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
	@diffview_test_home="$(mktemp -d /tmp/nvim-diffview-other.XXXXXX)" && \
	  XDG_STATE_HOME="$diffview_test_home/state" XDG_CACHE_HOME="$diffview_test_home/cache" \
	  timeout -k 2 15 nvim --headless -u NONE -i NONE -n -l spec/diffview_other_check.lua

_test_provider:
	@XDG_STATE_HOME="$(mktemp -d /tmp/nvim-provider.XXXXXX)" timeout 30 nvim -u NONE -i NONE -n --headless -l spec/python_provider_check.lua

_test_glr:
	@glr_home="$(mktemp -d /tmp/nvim-glr.XXXXXX)" && \
	  XDG_STATE_HOME="$glr_home/state" XDG_CACHE_HOME="$glr_home/cache" XDG_RUNTIME_DIR="$glr_home" \
	  timeout -k 2 25 nvim -u NONE -i NONE -n --headless -l spec/glr_check.lua
