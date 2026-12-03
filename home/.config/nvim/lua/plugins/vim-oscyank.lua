return {
  'ojroques/vim-oscyank',
  init = function()
    vim.g.oscyank_term = 'default'
    vim.g.oscyank_silent = true
    vim.g.oscyank_max_length = 0
  end,
  config = function()
    -- Forward unnamed and clipboard-register operations to the terminal.
    vim.api.nvim_create_autocmd("TextYankPost", {
      pattern = "*",
      callback = function()
        local reg = vim.v.event.regname
        if not vim.g.neovide and (reg == "" or reg == "+" or reg == "*") then
          local text = table.concat(vim.v.event.regcontents, "\n")
          if vim.v.event.regtype == "V" then
            text = text .. "\n"
          end
          vim.fn.OSCYank(text)
        end
      end,
    })
    -- vim.keymap.set({ 'v', 'x' }, '<leader>y', ':OSCYankVisual<CR>', { silent = true, desc = 'OSC yank' })
    -- vim.keymap.set({ 'n' }, '<leader>y', '<Plug>OSCYank', { silent = true, desc = 'OSC yank' })
  end
}
