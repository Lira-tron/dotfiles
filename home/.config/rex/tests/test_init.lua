-- Run from the Rex config directory: lua tests/test_init.lua
local actions, bindings, binding_args = {}, {}, {}
local pick_session = function() end
local previous_workspaces, previous_sessions = package.loaded.workspaces, package.loaded.sessions
package.loaded.workspaces = true
package.loaded.sessions = { pick = pick_session }
rex = {
  action = function(value) actions[value.name] = value end,
  bind = function(key, value, args)
    bindings[key], binding_args[key] = value, args
  end,
  mode = function() end,
}
dofile(arg[1] or "init.lua")
package.loaded.workspaces, package.loaded.sessions = previous_workspaces, previous_sessions
assert(bindings["shift+cmd+n"] == "create_session")
assert(actions.create_session.run == pick_session)
assert(actions.create_session.title == "Create Session…")
assert(bindings["shift+cmd+s"] == "session.switch")
assert(bindings["shift+cmd+a"] == "client.sidebar.activity.toggle")
assert(bindings["ctrl+a>shift+s"] == "session.new")
assert(bindings["ctrl+a>f"] == "session.switch")
assert(bindings["ctrl+a>g"] == "session.switch")
assert(bindings["ctrl+a>w"] == "session.switch")
print("PASS: session creation uses its own picker and existing shortcuts stay intact")

assert(bindings["shift+cmd+u"] == "url_picker_native")
assert(actions.url_picker_native.run == require("urls").pick)
assert(actions.url_picker_native.title == "Open or Copy URL or Path…")
print("PASS: Shift+Cmd+U opens the native URL picker")

local process, queued
rex.block = {
  call = function(creator, method, args)
    assert(creator == "com.superlogical.terminal" and method == "process")
    assert(args.block_id == "test-pane")
    return process
  end,
}
rex.client = {
  queue = function(action, args)
    assert(queued == nil, "a shortcut must queue only one action")
    queued = { action = action, args = args }
  end,
}
for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  local chord = "ctrl+shift+" .. key
  local args = binding_args[chord]
  assert(bindings[chord] == "smart_splits_swap", chord)
  assert(args.direction == direction and args.key == chord)
  assert(bindings["ctrl+" .. key] == "smart_splits_focus")
  assert(bindings["ctrl+" .. direction] == "smart_splits_resize")
  for _, foreground in ipairs({
    { name = "nvim", argv0 = "/usr/bin/nvim" },
    { name = "editor", argv0 = "/opt/bin/nvim" },
    { name = "vim", argv0 = "/usr/bin/vim" },
  }) do
    process, queued = { foreground = foreground }, nil
    actions.smart_splits_swap.run({ block_id = "test-pane" }, args)
    assert(queued.action == "pane.send_key" and queued.args.key == chord)
  end
  for _, proc in ipairs({ {}, { foreground = { name = "zsh", argv0 = "/bin/zsh" } } }) do
    process, queued = proc, nil
    actions.smart_splits_swap.run({ block_id = "test-pane" }, args)
    assert(queued.action == "pane.move" and queued.args.direction == direction)
  end
end
process, queued = nil, nil
assert(not pcall(actions.smart_splits_swap.run, { block_id = "test-pane" }, binding_args["ctrl+shift+h"]))
assert(queued == nil, "a failed process lookup must not move a pane")
print("PASS: Ctrl+Shift routes to Vim or Rex without replacing navigation and resize")
