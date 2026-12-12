local M = {}
local fs = require("files")
local TERMINAL = "com.superlogical.terminal"

function M.candidate(value)
  if value:find("[%c]") or value:match("^www%.") then return false end
  if value:find("://", 1, true) then return value:match("^file://") ~= nil end
  value = value:gsub(":%d+:%d+$", ""):gsub(":%d+$", "")
  return value:find("/", 1, true) ~= nil or value:match("^[%w_.%-]+%.[%w]+$") ~= nil
end

function M.resolver(ctx)
  local directories = {}
  local function listing(directory, prefix)
    local result, err = rex.block.call(TERMINAL, "list_dir", {
      block_id = ctx.block_id, path = directory, files = true, prefix = prefix,
    })
    if not result then error(err, 0) end
    local files = {}
    for _, entry in ipairs(result.entries or {}) do files[entry.name] = entry.file == true end
    return { path = result.path, files = files, truncated = result.truncated, status = result.status }
  end
  return function(value)
    if value:match("^file://") then
      local host, path = value:match("^file://([^/]*)(/.*)$")
      if host ~= "" and host ~= "localhost" then return end
      value = path:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
    end
    local path, line = value:match("^(.-):(%d+):%d+$")
    if not path then path, line = value:match("^(.-):(%d+)$") end
    path = path or value
    local requires_directory = path:sub(-1) == "/"
    path = path:gsub("/+$", "")
    if path == "" then path = "/" end
    if path == "/" or path == "~" or path == "." or path == ".." then
      if not directories[path] then directories[path] = listing(path) end
      local found = directories[path]
      if found.status == "ok" then return { path = found.path, directory = true } end
      return
    end
    local directory, name = path:match("^(.*)/([^/]+)$")
    if not directory then directory, name = ".", path end
    if directory == "" then directory = "/" end
    if not directories[directory] then directories[directory] = listing(directory) end
    local found = directories[directory]
    if found.files[name] == nil and found.truncated then found = listing(directory, name) end
    if found.files[name] == nil then return end
    if requires_directory and found.files[name] then return end
    return {
      path = found.path:gsub("/+$", "") .. "/" .. name,
      line = found.files[name] and tonumber(line) or nil, directory = not found.files[name],
    }
  end
end

function M.open(ctx, file)
  local command = { "nvim" }
  if file.line then command[#command + 1] = "+" .. file.line end
  command[#command + 1], command[#command + 2] = "--", file.path
  local window, err = rex.session.new_window({
    session_id = ctx.session_id,
    window_label = "nvim: " .. (file.path:match("[^/]+$") or "/"),
    layout = rex.layout.block({
      flavor = TERMINAL .. ".shell",
      options = { command = command, cwd = file.directory and file.path or (file.path:match("^(.+)/") or "/") },
    }),
  })
  if not window then error(err, 0) end
  -- Select through the owning host; the Mac does not follow server focus automatically.
  local select = { "rex", "do", "session.select", "session_id=" .. ctx.session_id, "window_id=" .. window.window_id }
  if ctx.server then
    table.insert(select, 2, ctx.server)
    table.insert(select, 2, "-S")
  end
  local env = fs.env()
  env.REX_SERVER, env.REX_SESSION, env.REX_BLOCK, env.REX_CLIENT = false, false, false, false
  local result, select_error = rex.exec(select, { env = env })
  if not result then error(select_error, 0) end
  if not result.ok then error(result.stderr, 0) end
  return window
end

return M
