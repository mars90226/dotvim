local async = require("diffview.async")
local grep = require("vimrc.plugins.diffview.grep")

local preview = {}
local ns = vim.api.nvim_create_namespace("vimrc.diffview.preview")

local function patch_entry(entry, lines, hit)
  return {
    cache_key = entry.kind .. ":" .. entry.path,
    title = ("%s (%s)"):format(vim.fn.strtrans(entry.path), entry.kind),
    filetype = "diff",
    content = lines,
    line = hit and hit.patch_row or 1,
    highlights = hit and hit.highlights,
  }
end

local function message(text)
  return { content = vim.split(text, "\n", { plain = true }), title = "Diffview" }
end

-- The file picker loads one patch on demand. Search hits already share their source patch.
function preview.new(view, resolve)
  local cache = {}
  local load_file = async.void(function(entry, done)
    local ok, patch, err = pcall(grep.file_patch, view, entry)
    if not ok or not patch then
      done(message(tostring(err or patch or "Diffview closed")))
      return
    end
    local lines = vim.split(patch, "\r?\n", { trimempty = true })
    if #lines == 0 then
      done(message("No changes to preview"))
      return
    end
    cache[entry] = lines
    done(patch_entry(entry, lines))
  end)

  local function constructor()
    local base = require("fzf-lua.previewer.builtin").buffer_or_file
    local Previewer = base:extend()

    function Previewer:clear_preview_buf(newbuf)
      -- fzf-lua checks this token after an async parse, including after a zero-match event.
      self._last_entry = nil
      return base.clear_preview_buf(self, newbuf)
    end

    function Previewer:parse_entry(candidate, done)
      local item = resolve(candidate)
      if not item then
        return message("No selection")
      end
      if item.patch then
        return patch_entry(item.entry, item.patch, item)
      end
      if view.adapter.config_key ~= "git" or item.kind == "conflicting" then
        return message("No two-way Git diff available")
      end
      if cache[item] then
        return patch_entry(item, cache[item])
      end
      load_file(item, done)
    end

    function Previewer:set_cursor_hl(entry)
      local buf = self.preview_bufnr
      self.bcache:reset_pos(buf)
      base.set_cursor_hl(self, entry)
      vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
      for _, mark in ipairs(entry.highlights or {}) do
        vim.api.nvim_buf_set_extmark(buf, ns, mark.row - 1, mark.col, {
          end_col = mark.end_col,
          hl_group = "IncSearch",
          priority = 200,
        })
      end
    end

    return Previewer
  end

  return { _ctor = constructor }
end

return preview
