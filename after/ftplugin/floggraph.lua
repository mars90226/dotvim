vim.fn["vimrc#flog#mappings"]()
require("vimrc.review_base").map_jump(require("vimrc.plugins.flog").jump_to_review_base)
