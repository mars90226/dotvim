vim.fn["vimrc#gv#mappings"]()
require("vimrc.plugins.gv").show_review_base()
require("vimrc.review_base").map_jump(require("vimrc.plugins.gv").jump_to_review_base)
