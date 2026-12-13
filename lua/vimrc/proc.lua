local proc = {}

local ENOENT = 2

--- Read selected fields from Linux /proc/<pid>/stat. Keep start time as a string for identity checks.
---@param pid integer
---@return {state: string, foreground_group: integer?, start_time: string}? stat
---@return boolean missing
proc.read_stat = function(pid)
  local file, _, errno = io.open(("/proc/%d/stat"):format(pid), "r")
  if not file then
    return nil, errno == ENOENT
  end
  local stat = file:read("*a")
  file:close()

  -- The command name can contain spaces and parentheses, so match through its last ')'.
  local tail = stat and stat:match("^%d+ %(.*%) (.*)$")
  local fields = tail and vim.split(tail, "%s+", { trimempty = true })
  if not fields or not fields[20] then
    return nil, false
  end

  -- The tail starts at stat field 3 (state), followed later by fields 8 (tpgid) and 22 (starttime).
  return {
    state = fields[1],
    foreground_group = tonumber(fields[6]),
    start_time = fields[20],
  }, false
end

return proc
