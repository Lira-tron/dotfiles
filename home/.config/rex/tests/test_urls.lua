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

test("OSC hyperlinks survive while colors and terminal titles are removed", function()
  expect_urls("\27]0;https://title.invalid\7"
    .. "https://exa\27[31mmple.com/plain\27[0m\n"
    .. "\27]8;id=one;https://example.com/hidden\27\\Link label\27]8;;\27\\\n"
    .. "\27]8;;https://example.com/bell\7Another label\27]8;;\7", {
    "https://example.com/bell", "https://example.com/hidden", "https://example.com/plain",
  })
end)

test("URLs retain escaped characters and non-web schemes", function()
  expect_urls('file:///tmp/a%20b.txt ftp://files.example.net/a ssh://host/path', {
    "ssh://host/path", "ftp://files.example.net/a", "file:///tmp/a%20b.txt",
  })
  expect_urls("No links here.", {})
end)

local calls, picks, queued, copied, answers, capture, capture_error, chunks, copy_error, copy_result
local ctx = { block_id = "block:remote", session_id = "session:remote", server = "devbox" }
local function setup()
  calls, picks, queued, answers, chunks = {}, {}, {}, {}, {}
  copied, capture_error, copy_error = nil, nil, nil
  capture = { content = "https://old.test\nhttps://new.test" }
  copy_result = { ok = true }
  rex = {
    block = { call = function(creator, method, args)
      assert(creator == "com.superlogical.terminal" and args.block_id == ctx.block_id)
      calls[#calls + 1] = { method = method, args = args }
      if capture_error then return nil, capture_error end
      if method == "format" then return capture end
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
      assert(#argv == 1 and argv[1] == "/usr/bin/pbcopy", "copy must execute on the Mac")
      copied = opts.stdin
      if copy_error then return nil, copy_error end
      return copy_result
    end,
  }
end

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

test("opening uses the invoking client's browser action", function()
  setup()
  answers = { { id = "https://new.test" }, { id = "open" } }
  urls.pick(ctx)
  assert(#picks == 2 and picks[1].items[1].id == "https://new.test")
  assert(#queued == 1 and queued[1].action == "client.url.open")
  assert(queued[1].args.url == "https://new.test" and copied == nil)
end)

test("copy sends the exact URL as stdin without opening a browser", function()
  setup()
  local url = "https://example.com/?x=1&y=%24%28test%29"
  capture.content = url
  answers = { { id = url }, { id = "copy" } }
  urls.pick(ctx)
  assert(copied == url and #queued == 0)
end)

test("cancelling either native menu changes nothing", function()
  for _, chosen in ipairs({ false, true }) do
    setup()
    if chosen then answers = { { id = "https://new.test" } } end
    urls.pick(ctx)
    assert(#queued == 0 and copied == nil)
  end
end)

test("capture, empty results, UI, and clipboard errors are reported", function()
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
  capture.content = "no links"
  fails("No URLs found")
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
