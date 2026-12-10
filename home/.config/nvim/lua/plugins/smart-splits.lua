return {
  "smart-splits-nvim/smart-splits.nvim",
  version = "^3.0.0",
  cond = vim.env.HERDR_ENV ~= "1",
  dependencies = {
    { "rawnly/smart-splits-backend-rex", opts = {} },
  },
  opts = {
    mux = {
      backend = "smart-splits-backend-rex",
      warn_if_unusable = false,
    },
  },
  init = function()
    local splits = require("smart-splits")
    local modes = { "n", "c", "v", "t" }

    -- resizing splits
    -- these keymaps will also accept a range,
    -- for example `10<A-h>` will `resize_left` by `(10 * config.resize.amount)`
    vim.keymap.set(modes, "<C-left>", splits.resize_left)
    vim.keymap.set(modes, "<C-down>", splits.resize_down)
    vim.keymap.set(modes, "<C-up>", splits.resize_up)
    vim.keymap.set(modes, "<C-right>", splits.resize_right)
    -- moving between splits
    vim.keymap.set(modes, "<C-h>", splits.move_cursor_left)
    vim.keymap.set(modes, "<C-j>", splits.move_cursor_down)
    vim.keymap.set(modes, "<C-k>", splits.move_cursor_up)
    vim.keymap.set(modes, "<C-l>", splits.move_cursor_right)
    vim.keymap.set(modes, "<C-,>", function()
      vim.cmd.wincmd("p")
    end)
    -- swapping buffers between windows
    vim.keymap.set("n", "<C-S-h>", splits.swap_buf_left)
    vim.keymap.set("n", "<C-S-j>", splits.swap_buf_down)
    vim.keymap.set("n", "<C-S-k>", splits.swap_buf_up)
    vim.keymap.set("n", "<C-S-l>", splits.swap_buf_right)
  end,
}
