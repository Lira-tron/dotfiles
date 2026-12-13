-- Run from the Rex config directory: lua tests/test_urls.lua
local urls = dofile(arg[1] or "urls.lua")

local function test(name, fn)
  local ok, err = pcall(fn)
  assert(ok, name .. ": " .. tostring(err))
  print("PASS: " .. name)
end

local function expect_urls(text, expected)
  local items = urls.items(text)
  assert(#items == #expected, "unexpected URL count: " .. #items)
  for i, url in ipairs(expected) do
    assert(items[i].id == url, "unexpected URL at " .. i .. ": " .. items[i].id)
  end
end

test("URLs are unique and ordered by their latest occurrence", function()
  expect_urls("https://old.test\nhttps://repeated.test\nhttps://middle.test\nhttps://repeated.test", {
    "https://repeated.test", "https://middle.test", "https://old.test",
  })
end)

test("punctuation is excluded without losing URL queries or balanced parentheses", function()
  expect_urls('(<https://example.com/a?x=1&y=2#part>), [docs](https://example.org/wiki/Test_(example)).', {
    "https://example.org/wiki/Test_(example)", "https://example.com/a?x=1&y=2#part",
  })
  expect_urls("[See (https://example.com/path)].", { "https://example.com/path" })
end)

test("bare www addresses normalize without duplicating full URLs", function()
  expect_urls("https://www.example.com/a\nwww.other.org/path\nwww.example.com/a", {
    "https://www.example.com/a", "https://www.other.org/path",
  })
  expect_urls("https://www.example.com/a", { "https://www.example.com/a" })
end)

test("sesh-style recognition excludes placeholders and URLs embedded in URLs", function()
  expect_urls("https://… while https://... https://...,while https:// www. not-a-scheme://example.com", {})
  expect_urls("see https://example.com/a?b=1, and https://example.com/a?b=1 again", {
    "https://example.com/a?b=1",
  })
  expect_urls("https://www.example.com/?next=ftp://files.example.org/path", {
    "https://www.example.com/?next=ftp://files.example.org/path",
  })
  expect_urls("Thepickershouldshowhttps://example.com/latest", { "https://example.com/latest" })
end)

test("VT cursor-forward spaces keep surrounding prose out of URLs", function()
  for _, gap in ipairs({ "\27[1C", "\27[C", "\27[12C" }) do
    expect_urls("The" .. gap .. "picker" .. gap .. "should" .. gap .. "show" .. gap
      .. "https://example.com/latest" .. gap .. "first.", { "https://example.com/latest" })
    expect_urls("https://example.com/first" .. gap .. "https://example.com/latest", {
      "https://example.com/latest", "https://example.com/first",
    })
  end
end)

test("OSC hyperlinks survive while colors and terminal titles are removed", function()
  expect_urls("\27]0;https://title.invalid\7"
    .. "https://exa\27[31mmple.com/plain\27[0m\n"
    .. "\27]8;id=one;https://example.com/hidden\27\\Link label\27]8;;\27\\\n"
    .. "\27]8;;https://example.com/bell\7Another label\27]8;;\7", {
    "https://example.com/bell", "https://example.com/hidden", "https://example.com/plain",
  })
end)

test("named terminal links show their label above the destination", function()
  local url = "https://example.com/markdown-test"
  local items = urls.items("\27]8;;" .. url .. "\27\\\27[1mExample\27[1Cpage\27[0m\27]8;;\27\\")
  assert(#items == 1 and items[1].id == url)
  assert(items[1].title == "Example page" and items[1].subtitle == url)
end)

test("literal Markdown labels and balanced URL parentheses are preserved", function()
  local url = "https://example.org/wiki/Test_(example)"
  local items = urls.items("[Example page](" .. url .. ")")
  assert(#items == 1 and items[1].id == url)
  assert(items[1].title == "Example page" and items[1].subtitle == url)
end)

test("deduplication keeps the latest label across rendered and literal Markdown", function()
  local url = "https://example.com/page"
  local rendered = "\27]8;;" .. url .. "\7Rendered label\27]8;;\7"
  local literal = "[Literal label](" .. url .. ")"
  local items = urls.items(literal .. "\nhttps://middle.test\n" .. rendered)
  assert(#items == 2 and items[1].id == url and items[1].title == "Rendered label" and items[1].subtitle == url)
  items = urls.items(rendered .. "\nhttps://middle.test\n" .. literal)
  assert(#items == 2 and items[1].id == url and items[1].title == "Literal label" and items[1].subtitle == url)
  items = urls.items("\27]8;;" .. url .. "\7" .. url .. "\27]8;;\7")
  assert(#items == 1 and items[1].title == url and items[1].subtitle == nil, "a URL label must not repeat the URL")
  items = urls.items(url)
  assert(items[1].title == url and items[1].subtitle == nil, "an unlabeled link uses the URL itself")
end)

test("URLs retain escaped characters and non-web schemes", function()
  expect_urls('file:///tmp/a%20b.txt ftp://files.example.net/a ssh://host/path', {
    "ssh://host/path", "ftp://files.example.net/a", "file:///tmp/a%20b.txt",
  })
  expect_urls("No links here.", {})
end)

local calls, picks, queued, copied, answers, capture, capture_error, chunks, copy_error, copy_result, file_listings, created, selected_tab
local ctx = { block_id = "block:remote", session_id = "session:remote", server = "devbox" }
local function setup()
  calls, picks, queued, answers, chunks = {}, {}, {}, {}, {}
  copied, capture_error, copy_error = nil, nil, nil
  file_listings, created, selected_tab = {}, nil, nil
  capture = { content = "https://old.test\nhttps://new.test" }
  copy_result = { ok = true }
  rex = {
    block = { call = function(creator, method, args)
      assert(creator == "com.superlogical.terminal" and args.block_id == ctx.block_id)
      calls[#calls + 1] = { method = method, args = args }
      if capture_error then return nil, capture_error end
      if method == "format" then return capture end
      if method == "list_dir" then
        return file_listings[args.path] or { path = args.path, entries = {}, status = "missing" }
      end
      assert(method == "blob_read")
      return table.remove(chunks, 1)
    end },
    call = function() error("native capture must not forward an interactive action") end,
    ui = { pick = function(opts)
      picks[#picks + 1] = opts
      local answer = table.remove(answers, 1)
      if not answer then return nil, "cancelled" end
      return answer.id, answer.reason, answer.detail
    end },
    client = { queue = function(action, args)
      queued[#queued + 1] = { action = action, args = args }
    end },
    exec = function(argv, opts)
      if argv[1] == "/bin/zsh" then return { ok = true, stdout = "/usr/bin:/bin\n" } end
      if argv[1] == "rex" then
        selected_tab = argv
        return { ok = true, stdout = "" }
      end
      assert(#argv == 1 and argv[1] == "/usr/bin/pbcopy", "copy must execute on the Mac")
      copied = opts.stdin
      if copy_error then return nil, copy_error end
      return copy_result
    end,
    layout = { block = function(value) return value end },
    session = { new_window = function(args) created = args; return { window_id = "window:new" } end },
  }
end

local status_bar = "  \27[33mGPT-6-Astra (Global) xhigh\27[0m · Context 50% used · "
  .. "\27[32m/remote/project\27[0m · main · No changes · Main [default]\n"

test("the status-bar directory is last while all other entries stay newest first", function()
  setup()
  capture.content = "https://old.test\n/remote/project/main.lua\n/remote/project/folder/\nhttps://new.test\n" .. status_bar
  file_listings["/remote"] = { path = "/remote", entries = { { name = "project", file = false } } }
  file_listings["/remote/project"] = { path = "/remote/project", entries = {
    { name = "main.lua", file = true }, { name = "folder", file = false },
  } }
  local items = urls.collect(ctx)
  local expected = { "https://new.test", "/remote/project/folder", "/remote/project/main.lua", "https://old.test", "/remote/project" }
  assert(#items == #expected)
  for i, id in ipairs(expected) do assert(items[i].id == id, "unexpected ordering at " .. i .. ": " .. items[i].id) end
end)

test("a repeated status-bar directory stays last without a duplicate row", function()
  setup()
  capture.content = "https://old.test\n./project/\nhttps://new.test\n" .. status_bar
  local listing = { path = "/remote", entries = { { name = "project", file = false } } }
  file_listings["/remote"], file_listings["."] = listing, listing
  local items = urls.collect(ctx)
  assert(#items == 3 and items[1].id == "https://new.test" and items[2].id == "https://old.test")
  assert(items[3].id == "/remote/project" and items[3].detail == "dir")
  capture.content = status_bar
  items = urls.collect(ctx)
  assert(#items == 1 and items[1].id == "/remote/project", "the status directory must remain available")
end)

test("the status directory stays last above the terminal shortcut-hint row", function()
  setup()
  capture.content = "https://old.test\nhttps://new.test\n" .. status_bar
    .. "  \27[1m←\27[0m for agents · ? for shortcuts\27[80CVim: Insert · 1 warning · f2 to view\n"
  file_listings["/remote"] = { path = "/remote", entries = { { name = "project", file = false } } }
  local items = urls.collect(ctx)
  assert(#items == 3 and items[1].id == "https://new.test" and items[2].id == "https://old.test")
  assert(items[3].id == "/remote/project")
end)

test("ordinary directories and status-like body text keep their chronological order", function()
  setup()
  file_listings["/remote"] = { path = "/remote", entries = { { name = "project", file = false } } }
  capture.content = "https://old.test\n/remote/project\n"
  local items = urls.collect(ctx)
  assert(items[1].id == "/remote/project" and items[2].id == "https://old.test")
  capture.content = "https://old.test\n" .. status_bar .. "https://new.test\n"
  items = urls.collect(ctx)
  assert(items[1].id == "https://new.test" and items[2].id == "/remote/project" and items[3].id == "https://old.test")
end)

test("capture follows the requested remote pane and reads every chunk", function()
  setup()
  capture = { content = "https://old.test\nhttps://new.", id = 42, eof = false }
  chunks = { { data = "test", eof = false }, { data = "/end", eof = true } }
  local items = urls.collect(ctx)
  assert(#items == 2 and items[1].id == "https://new.test/end")
  assert(calls[1].args.unwrap and calls[1].args.format == "vt" and calls[1].args.max_bytes > 0)
  assert(calls[2].args.id == 42 and calls[2].args.offset == #capture.content)
  assert(calls[3].args.id == 42 and calls[3].args.offset == #capture.content + 4)
end)

test("a pane without URLs still opens an empty picker", function()
  for _, content in ipairs({ "no links", "", " \r\n " }) do
    setup()
    capture.content = content
    urls.pick(ctx)
    assert(#picks == 1 and #picks[1].items == 0)
    assert(#queued == 0 and copied == nil)
  end
end)

test("URL actions list copy first and open second, opening through the client", function()
  setup()
  answers = { { id = "https://new.test" }, { id = "open" } }
  urls.pick(ctx)
  assert(#picks == 2 and picks[1].items[1].id == "https://new.test")
  assert(picks[1].items[1].detail == "url")
  assert(#picks[2].items == 2)
  assert(picks[2].items[1].id == "copy" and picks[2].items[2].id == "open")
  assert(#queued == 1 and queued[1].action == "client.url.open")
  assert(queued[1].args.url == "https://new.test" and copied == nil)
end)

test("copy sends the exact URL as stdin without opening a browser", function()
  setup()
  local url = "https://example.com/?x=1&y=%24%28test%29"
  capture.content = "[Example page](" .. url .. ")"
  answers = { { id = url }, { id = "copy" } }
  urls.pick(ctx)
  assert(picks[1].items[1].title == "Example page" and picks[1].items[1].subtitle == url)
  assert(copied == url and #queued == 0)
end)

test("existing paths join URLs with type labels and copy is the first path action", function()
  setup()
  capture.content = 'https://example.com\n[Source](src/main.lua:42)\nmissing.lua'
  file_listings.src = { path = "/remote/project/src", entries = { { name = "main.lua", file = true } } }
  answers = { { id = "/remote/project/src/main.lua" }, { id = "copy" } }
  urls.pick(ctx)
  assert(#picks[1].items == 2 and picks[1].items[1].detail == "files" and picks[1].items[2].detail == "url")
  assert(picks[1].items[1].title == "main.lua:42" and picks[1].items[1].subtitle == "Source · /remote/project/src/main.lua")
  assert(picks[2].items[1].title == "Copy path" and picks[2].items[2].title == "Open in Neovim")
  assert(copied == "/remote/project/src/main.lua" and #queued == 0 and created == nil)
end)

test("long path display preserves the filename and copies the full path", function()
  setup()
  local directory = "/Volumes/workplace/project/src/project/dotfiles/dotfiles/home/.config/rex"
  local path = directory .. "/urls.lua"
  capture.content = path
  file_listings[directory] = { path = directory, entries = { { name = "urls.lua", file = true } } }
  answers = { { id = path }, { id = "copy" } }
  urls.pick(ctx)
  assert(picks[1].items[1].title == "urls.lua" and picks[1].items[1].subtitle == "…/dotfiles/home/.config/rex/urls.lua")
  assert(picks[1].items[1].detail == "files" and copied == path)
end)

test("directories appear as dir alongside files and URLs with Copy path first", function()
  setup()
  capture.content = "https://example.com\n/remote/project/main.lua\n/remote/project/folder/"
  file_listings["/remote/project"] = { path = "/remote/project", status = "ok", entries = {
    { name = "main.lua", file = true }, { name = "folder", file = false },
  } }
  answers = { { id = "/remote/project/folder" }, { id = "copy" } }
  urls.pick(ctx)
  assert(#picks[1].items == 3)
  assert(picks[1].items[1].detail == "dir" and picks[1].items[1].icon == "folder")
  assert(picks[1].items[1].title == "folder" and picks[1].items[1].subtitle == "/remote/project/folder")
  assert(picks[1].items[2].detail == "files" and picks[1].items[3].detail == "url")
  assert(picks[2].items[1].title == "Copy path" and picks[2].items[2].title == "Open in Neovim")
  assert(copied == "/remote/project/folder" and created == nil and #queued == 0)
end)

test("no URLs or existing filesystem entries still shows an empty picker", function()
  setup()
  capture.content = "/missing/file.lua /missing/directory/"
  urls.pick(ctx)
  assert(#picks == 1 and #picks[1].items == 0 and copied == nil and #queued == 0)
end)

test("quoted paths with spaces open in Neovim on the pane's host", function()
  setup()
  capture.content = '"/remote/project/my notes.md"'
  file_listings["/remote/project"] = { path = "/remote/project", entries = { { name = "my notes.md", file = true } } }
  answers = { { id = "/remote/project/my notes.md" }, { id = "open" } }
  urls.pick(ctx)
  assert(created.session_id == ctx.session_id)
  assert(table.concat(created.layout.options.command, "|") == "nvim|--|/remote/project/my notes.md")
  assert(table.concat(selected_tab, "|") == "rex|-S|devbox|do|session.select|session_id=session:remote|window_id=window:new")
  assert(copied == nil and #queued == 0)
end)

test("different spellings of a file deduplicate by resolved path", function()
  setup()
  capture.content = 'src/main.lua:10\n/remote/project/src/main.lua:42'
  local listing = { path = "/remote/project/src", entries = { { name = "main.lua", file = true } } }
  file_listings.src, file_listings["/remote/project/src"] = listing, listing
  local items = urls.collect(ctx)
  assert(#items == 1 and items[1].id == "/remote/project/src/main.lua" and items[1].line == 42)
end)

test("cancelling either native menu changes nothing", function()
  for _, chosen in ipairs({ false, true }) do
    setup()
    if chosen then answers = { { id = "https://new.test" } } end
    urls.pick(ctx)
    assert(#queued == 0 and copied == nil)
  end
end)

test("capture, UI, and clipboard errors are reported", function()
  local function fails(message)
    local ok, err = pcall(urls.pick, ctx)
    assert(not ok and tostring(err):find(message, 1, true), tostring(err))
    assert(#queued == 0)
  end
  setup()
  capture_error = "Remote pane disappeared"
  fails(capture_error)
  assert(#picks == 0)
  setup()
  answers = { { reason = "unsupported" } }
  fails("unsupported")
  setup()
  answers = { { id = "https://new.test" }, { reason = "failed", detail = "Prompt failed" } }
  fails("Prompt failed")
  setup()
  answers = { { id = "https://new.test" }, { id = "copy" } }
  copy_error = "pbcopy unavailable"
  fails(copy_error)
  setup()
  answers = { { id = "https://new.test" }, { id = "copy" } }
  copy_result = { ok = false, stderr = "clipboard unavailable" }
  fails(copy_result.stderr)
end)

test("older pages remain reachable beyond the native 2000-item limit", function()
  setup()
  local lines = {}
  for i = 1, 4000 do lines[#lines + 1] = "https://example.com/" .. i end
  capture.content = table.concat(lines, "\n")
  answers = { { id = "older" }, { id = "newer" }, { id = "older" }, { id = "older" },
    { id = "https://example.com/1" }, { id = "open" } }
  urls.pick(ctx)
  for _, opts in ipairs(picks) do assert(#opts.items <= 2000) end
  assert(picks[1].items[1].id == "https://example.com/4000")
  assert(picks[3].items[1].id == "https://example.com/4000")
  assert(queued[1].args.url == "https://example.com/1")
end)
