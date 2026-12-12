local M = {}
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

function M.items(text)
  -- Keep OSC 8 targets even when the terminal displays a label instead of its URL.
  local function osc(body)
    local url = body:match("^8;[^;]*;(.*)$")
    return url and (" " .. url .. " ") or ""
  end
  text = text:gsub("\27%]([^\7\27]*)\27\\", osc):gsub("\27%]([^\7\27]*)\7", osc)
  text = text:gsub("\27%[[0-?]*[ -/]*[@-~]", "")
  local latest = {}
  for position, url in text:gmatch("()(%a[%w+.-]*://[^%s%c<>\"'`]+)") do
    latest[trim_url(url)] = position
  end
  for position, url in text:gmatch("()(www%.[^%s%c<>\"'`]+)") do
    if position == 1 or not text:sub(position - 1, position - 1):match("[%w_@./%-]") then
      url = "https://" .. trim_url(url)
      latest[url] = math.max(latest[url] or 0, position)
    end
  end
  local items = {}
  for url in pairs(latest) do
    items[#items + 1] = { id = url, title = url, icon = "link" }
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
  return M.items(table.concat(parts))
end

local function choose(items)
  local first, page_size = 1, 1998
  while true do
    local page = {}
    for i = first, math.min(first + page_size - 1, #items) do page[#page + 1] = items[i] end
    if first > 1 then page[#page + 1] = { id = "newer", title = "Newer URLs…" } end
    if first + page_size <= #items then page[#page + 1] = { id = "older", title = "Older URLs…" } end
    local choice, why, detail = rex.ui.pick({
      title = "URLs · newest first", placeholder = "Filter URLs", items = page,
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
  if #items == 0 then error("No URLs found in this pane's screen or retained scrollback.", 0) end
  local url = choose(items)
  if not url then return end
  local action, why, detail = rex.ui.pick({
    title = url,
    items = {
      { id = "open", title = "Open in browser", icon = "globe" },
      { id = "copy", title = "Copy URL", icon = "document" },
    },
  })
  if action == nil and why ~= "cancelled" then error(detail or why or "URL actions unavailable", 0) end
  if action == "open" then
    rex.client.queue("client.url.open", { url = url })
  elseif action == "copy" then
    local result, err = rex.exec({ "/usr/bin/pbcopy" }, { stdin = url })
    if not result then error(err, 0) end
    if not result.ok then error(result.stderr, 0) end
  end
end

return M
