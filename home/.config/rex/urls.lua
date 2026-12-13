local M = {}
local paths = require("paths")
local TERMINAL = "com.superlogical.terminal"

local function trim_url(url)
  url = url:gsub("[.,;:!?]+$", "")
  local opening = { [")"] = "(", ["]"] = "[", ["}"] = "{" }
  while opening[url:sub(-1)] do
    local close = url:sub(-1)
    local _, opened = url:gsub("%" .. opening[close], "")
    local _, closed = url:gsub("%" .. close, "")
    if closed <= opened then break end
    url = url:sub(1, -2):gsub("[.,;:!?]+$", "")
  end
  return url
end

local function inside_url(text, position)
  local first = position - 1
  while first > 0 and not text:sub(first, first):match("[%s%z\"'`<>()%[%]]") do first = first - 1 end
  return text:sub(first + 1, position - 1):find("://", 1, true) ~= nil
end

local function destination(url)
  if url:match("^www%.[%a][%w%.%-]*%.%a%a") then url = "https://" .. url end
  if url:match("^%a[%w+.-]*://[%w%[/]") then return url end
end

local function last_line(text, finish)
  finish = finish or #text
  while finish > 0 and text:sub(finish, finish):match("%s") do finish = finish - 1 end
  local start = finish
  while start > 0 do
    local char = text:sub(start, start)
    if char == "\r" or char == "\n" then break end
    start = start - 1
  end
  return start + 1, text:sub(start + 1, finish)
end

function M.items(text)
  -- Rex renders blank cells as cursor-forward escapes; keep those word boundaries.
  text = text:gsub("\27%[%d*C", " "):gsub("\27%[[0-?]*[ -/]*[@-~]", "")
  local footer_start, footer = last_line(text)
  if footer:match("^%s*←%s+for agents%s+·%s+%?%s+for shortcuts") then
    footer_start, footer = last_line(text, footer_start - 1)
  end
  local status_path = footer:match("Context%s+%d+%%%s+used%s+·%s+(.-)%s+·.-%s+Main%s+%[[^%]]+%]%s*$")
  local links = {}
  local function named(url, label)
    url = destination(url) or (paths.candidate(url) and url)
    if not url then return " " end
    links[#links + 1] = { url = url, label = label:gsub("%s+", " "):match("^%s*(.-)%s*$") }
    return "\0" .. #links .. "\0"
  end
  -- Mark named links before scanning plain text, so their labels cannot become URLs.
  text = text:gsub("\27%]([^\7\27]*)\27\\", "\27]%1\7")
  text = text:gsub("\27%]8;[^;\7]*;([^\7]+)\7(.-)\27%]8;[^;\7]*;\7", named)
  text = text:gsub("\27%]([^\7]*)\7", function(body)
    local url = body:match("^8;[^;]*;(.+)$")
    return url and named(url, "") or ""
  end)
  text = text:gsub("%[([^%]\r\n]+)%](%b())", function(label, target)
    target = target:sub(2, -2)
    local url = target:match("^<(.+)>$") or target:match("^(%S+)")
    if url and (destination(url) or paths.candidate(url)) then return named(url, label) end
  end)
  text = text:gsub("([\"'`])([^\r\n]-)%1", function(_, value)
    if paths.candidate(value) then return named(value, "") end
  end)

  local latest, titles = {}, {}
  local function add(position, url)
    url = destination(trim_url(url))
    if url and not inside_url(text, position) then latest[url] = math.max(latest[url] or 0, position) end
  end
  -- Follow sesh's scheme, character, and overlap rules; retain balanced Markdown parentheses.
  local characters = "[%w%-+&@#/%%?=~_|!:,.;()%[%]]+"
  for _, scheme in ipairs({ "https?", "ftp", "file", "ssh" }) do
    for position, url in text:gmatch("()(" .. scheme .. "://" .. characters .. ")") do add(position, url) end
  end
  for position, url in text:gmatch("()(www%." .. characters .. ")") do
    if position == 1 or not text:sub(position - 1, position - 1):match("[%w_@./%-]") then
      add(position, url)
    end
  end
  for position, value in text:gmatch("()([^%s%z<>\"'`]+)") do
    value = trim_url(value:gsub("^[%(%[{]+", ""))
    if paths.candidate(value) then latest[value] = position end
  end
  for position, index in text:gmatch("()%z(%d+)%z") do
    local link = links[tonumber(index)]
    latest[link.url] = math.max(latest[link.url] or 0, position)
    if link.label ~= "" and link.label ~= link.url then titles[link.url] = link.label end
  end
  local items = {}
  for url in pairs(latest) do
    local is_path = paths.candidate(url)
    items[#items + 1] = {
      id = url, label = titles[url], title = titles[url] or url, subtitle = titles[url] and url or nil,
      icon = is_path and "document" or "link", detail = is_path and "path" or "url",
      status_bar = is_path and url == status_path or nil,
    }
  end
  table.sort(items, function(a, b) return latest[a.id] > latest[b.id] end)
  return items
end

function M.collect(ctx)
  assert(ctx.block_id, "Focus a terminal pane to list its URLs.")
  -- Block calls follow ctx.server; the picker and clipboard stay on this Mac.
  local snapshot, err = rex.block.call(TERMINAL, "format", {
    block_id = ctx.block_id, format = "vt", unwrap = true, trim = true, max_bytes = 983040,
  })
  if not snapshot then error(err, 0) end
  local parts, offset = { snapshot.content }, #snapshot.content
  local id = snapshot.id
  while id and not snapshot.eof do
    snapshot, err = rex.block.call(TERMINAL, "blob_read", {
      block_id = ctx.block_id, id = id, offset = offset, max_bytes = 983040,
    })
    if not snapshot then error(err, 0) end
    parts[#parts + 1], offset = snapshot.data, offset + #snapshot.data
  end
  local items, seen, status_item = {}, {}, nil
  local resolve = paths.resolver(ctx)
  for _, item in ipairs(M.items(table.concat(parts))) do
    if item.detail == "path" then
      local file = resolve(item.id)
      if file then
        item.id, item.path, item.line = file.path, file.path, file.line
        item.directory = file.directory
        item.detail, item.icon = file.directory and "dir" or "files", file.directory and "folder" or "document"
        local filename = file.path:match("[^/]+$") or "/"
        item.title = filename
        if file.line then item.title = item.title .. ":" .. file.line end
        local directory = file.path:match("^(.+)/") or "/"
        local tail = directory:match("([^/]+/[^/]+/[^/]+/[^/]+)$")
        if tail and directory ~= "/" .. tail then directory = "…/" .. tail end
        local displayed_path = file.path == "/" and "/" or directory:gsub("/$", "") .. "/" .. filename
        item.subtitle = (item.label and (item.label .. " · ") or "") .. displayed_path
      else
        item = nil
      end
    end
    if item and not seen[item.id] then
      seen[item.id] = true
      if item.directory and item.status_bar then
        status_item = item
      else
        items[#items + 1] = item
      end
    end
  end
  if status_item then items[#items + 1] = status_item end
  return items
end

local function choose(items)
  local first, page_size = 1, 1998
  while true do
    local page = {}
    for i = first, math.min(first + page_size - 1, #items) do
      local item = items[i]
      page[#page + 1] = { id = item.id, title = item.title, subtitle = item.subtitle, icon = item.icon, detail = item.detail }
    end
    if first > 1 then page[#page + 1] = { id = "newer", title = "Newer URLs…" } end
    if first + page_size <= #items then page[#page + 1] = { id = "older", title = "Older URLs…" } end
    local choice, why, detail = rex.ui.pick({
      title = "URLs and paths", placeholder = "Url and Paths", items = page,
    })
    if choice == "older" then
      first = first + page_size
    elseif choice == "newer" then
      first = first - page_size
    else
      if choice == nil and why ~= "cancelled" then error(detail or why or "URL picker unavailable", 0) end
      return choice
    end
  end
end

function M.pick(ctx)
  local items = M.collect(ctx)
  local url = choose(items)
  if not url then return end
  local selected
  for _, item in ipairs(items) do if item.id == url then selected = item end end
  local is_path = selected.detail ~= "url"
  local action, why, detail = rex.ui.pick({
    title = selected.title,
    items = {
      { id = "copy", title = is_path and "Copy path" or "Copy URL", icon = "document" },
      { id = "open", title = is_path and "Open in Neovim" or "Open in browser", icon = is_path and "terminal" or "globe" },
    },
  })
  if action == nil and why ~= "cancelled" then error(detail or why or "URL actions unavailable", 0) end
  if action == "open" then
    if is_path then return paths.open(ctx, selected) end
    rex.client.queue("client.url.open", { url = url })
  elseif action == "copy" then
    local result, err = rex.exec({ "/usr/bin/pbcopy" }, { stdin = url })
    if not result then error(err, 0) end
    if not result.ok then error(result.stderr, 0) end
  end
end

return M
