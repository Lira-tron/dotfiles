-- Run from the Rex config directory: lua tests/test_paths.lua
local paths = dofile(arg[1] or "paths.lua")
local ctx = { block_id = "block:remote", session_id = "session:remote", server = "devbox" }
local calls, created, selected, selection_error

local function test(name, fn)
  local ok, err = pcall(fn)
  assert(ok, name .. ": " .. tostring(err))
  print("PASS: " .. name)
end

local function setup()
  calls, created, selected, selection_error = {}, nil, nil, nil
  rex = {
    block = { call = function(creator, method, args)
      assert(creator == "com.superlogical.terminal" and method == "list_dir")
      assert(args.block_id == ctx.block_id and args.files)
      calls[#calls + 1] = args
      return { path = "/remote/project/src", status = "ok", entries = {
        { name = "main.lua", file = true }, { name = "other.lua", file = true },
        { name = "my notes.md", file = true }, { name = "directory", file = false },
      }, truncated = false }
    end },
    layout = { block = function(value) return value end },
    session = { new_window = function(args) created = args; return { window_id = "window:new" } end },
    exec = function(argv, opts)
      if argv[1] == "/bin/zsh" then return { ok = true, stdout = "/usr/bin:/bin\n" } end
      selected = { argv = argv, opts = opts }
      return { ok = not selection_error, stderr = selection_error or "" }
    end,
  }
end

test("paths are distinguished from URLs and ordinary prose", function()
  for _, value in ipairs({ "/tmp/a", "~/notes/file.md", "src/main.lua:12:3", "README.md", "file:///tmp/a" }) do
    assert(paths.candidate(value), value)
  end
  for _, value in ipairs({ "https://example.com/a", "www.example.com/a", "hello", "foo\nbar" }) do
    assert(not paths.candidate(value), value)
  end
end)

test("relative paths resolve on the pane's host and reuse directory listings", function()
  setup()
  local resolve = paths.resolver(ctx)
  local first = resolve("src/main.lua:42:7")
  local second = resolve("src/other.lua")
  assert(first.path == "/remote/project/src/main.lua" and first.line == 42)
  assert(second.path == "/remote/project/src/other.lua" and second.line == nil)
  assert(#calls == 1 and calls[1].path == "src")
  assert(resolve("src/missing.lua") == nil)
  assert(resolve("src/main.lua/") == nil, "a trailing slash requires a directory")
  local directory = resolve("src/directory/")
  assert(directory.path == "/remote/project/src/directory" and directory.directory and directory.line == nil)
  assert(#calls == 1, "directory entries must reuse the parent listing")
end)

test("root and home directory paths resolve without a basename", function()
  setup()
  rex.block.call = function(_, _, args)
    return { path = args.path == "~" and "/home/remote" or "/", status = "ok", entries = {}, truncated = false }
  end
  local resolve = paths.resolver(ctx)
  assert(resolve("/").path == "/" and resolve("/").directory)
  assert(resolve("~/").path == "/home/remote" and resolve("~/").directory)
end)

test("file URLs decode spaces and remote authority is not treated as a local file", function()
  setup()
  local resolve = paths.resolver(ctx)
  local file = resolve("file://localhost/remote/project/src/my%20notes.md")
  assert(file.path == "/remote/project/src/my notes.md")
  assert(calls[1].path == "/remote/project/src")
  assert(resolve("file://other-host/tmp/main.lua") == nil and #calls == 1)
end)

test("truncated listings are narrowed to the requested filename", function()
  setup()
  rex.block.call = function(_, _, args)
    calls[#calls + 1] = args
    return { path = "/remote/project/src", entries = args.prefix and { { name = "main.lua", file = true } } or {},
      truncated = not args.prefix }
  end
  local file = paths.resolver(ctx)("src/main.lua")
  assert(file.path == "/remote/project/src/main.lua")
  assert(#calls == 2 and calls[2].prefix == "main.lua")
end)

test("Neovim opens in a new tab of the file's session using literal arguments", function()
  setup()
  local result = paths.open(ctx, { path = "/remote/project/a b.lua", line = 42 })
  assert(result.window_id == "window:new" and created.session_id == ctx.session_id)
  local command = created.layout.options.command
  assert(table.concat(command, "|") == "nvim|+42|--|/remote/project/a b.lua")
  assert(created.layout.options.cwd == "/remote/project")
  assert(table.concat(selected.argv, "|") == "rex|-S|devbox|do|session.select|session_id=session:remote|window_id=window:new")
  for _, name in ipairs({ "REX_SERVER", "REX_SESSION", "REX_BLOCK", "REX_CLIENT" }) do
    assert(selected.opts.env[name] == false, "selection must not inherit " .. name)
  end
  paths.open(ctx, { path = "/README.md" })
  assert(created.layout.options.cwd == "/")
end)

test("local files select the exact new local tab", function()
  setup()
  paths.open({ session_id = "session:local" }, { path = "/tmp/file.lua" })
  assert(table.concat(selected.argv, "|") == "rex|do|session.select|session_id=session:local|window_id=window:new")
end)

test("directories open Neovim with that directory as the working directory", function()
  setup()
  paths.open(ctx, { path = "/remote/project/src", directory = true })
  assert(created.layout.options.cwd == "/remote/project/src")
  assert(table.concat(created.layout.options.command, "|") == "nvim|--|/remote/project/src")
  assert(selected ~= nil)
  paths.open(ctx, { path = "/", directory = true })
  assert(created.window_label == "nvim: /" and created.layout.options.cwd == "/")
end)

test("selection failures are reported without creating another tab", function()
  setup()
  selection_error = "Client not available"
  local ok, err = pcall(paths.open, ctx, { path = "/tmp/file.lua" })
  assert(not ok and err == selection_error and created ~= nil)
end)

test("file-host and tab-creation failures are surfaced", function()
  setup()
  rex.block.call = function() return nil, "Host disconnected" end
  local ok, err = pcall(paths.resolver(ctx), "src/main.lua")
  assert(not ok and err == "Host disconnected")
  rex.session.new_window = function() return nil, "Cannot create tab" end
  ok, err = pcall(paths.open, ctx, { path = "/remote/project/main.lua" })
  assert(not ok and err == "Cannot create tab")
  assert(selected == nil, "a failed creation must not switch tabs")
end)
