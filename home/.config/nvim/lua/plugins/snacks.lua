return {
  "folke/snacks.nvim",
  init = function()
    -- Rex uses libghostty, but Snacks does not recognize its terminal name.
    if vim.env.TERM_PROGRAM == "rex" then
      vim.env.SNACKS_GHOSTTY = "true"
    end
  end,
  opts = {
    picker = {
      layout = {
        preset = "ivy",
        -- When reaching the bottom of the results in the picker, I don't want
        -- it to cycle and go back to the top
        cycle = false,
      },
      layouts = {
        ivy = {
          layout = {
            height = 0.8,
          },
        },
      },
      matcher = {
        frecency = true,
      },
    },
    lazygit = {
      theme = {
        selectedLineBgColor = { bg = "CursorLine" },
      },
      win = {
        width = 0,
        height = 0,
      },
    },
    image = {
      enabled = true,
      doc = {
        -- render files inline not just hover
        inline = true,
        -- only_render_image_at_cursor = vim.g.neovim_mode == "skitty" and false or true,
        -- render the image in a floating window
        -- only used if `opts.inline` is disabled
        float = true,
        -- Sets the size of the image
        -- max_width = 60,
        -- max_width = vim.g.neovim_mode == "skitty" and 20 or 60,
        -- max_height = vim.g.neovim_mode == "skitty" and 10 or 30,
        max_width = 60,
        max_height = 30,
        -- max_height = 30,
        -- Apparently, all the images that you preview in neovim are converted
        -- to .png and they're cached, original image remains the same, but
        -- the preview you see is a png converted version of that image
        --
        -- Where are the cached images stored?
        -- This path is found in the docs
        -- :lua print(vim.fn.stdpath("cache") .. "/snacks/image")
        -- For me returns `~/.cache/neobean/snacks/image`
        -- Go 1 dir above and check `sudo du -sh ./* | sort -hr | head -n 5`
      },
    },
    notifier = {
      enabled = true,
      top_down = false, -- place notifications from top to bottom
    },
  },
  keys = {
    { "<leader>e", false },
    { "<leader>E", false },
    { "<leader>gi", false },
    { "<leader>gI", false },
    { "<leader>gp", false },
    { "<leader>gP", false },

    {
      "<leader>gd",
      function()
        require("config.diff-scope").git_diff(true)
      end,
      desc = "Git Diff (scope, files)",
    },
    {
      "<leader>gD",
      function()
        require("config.diff-scope").git_diff(false)
      end,
      desc = "Git Diff (scope, hunks)",
    },

    -- Open git log in vertical view
    {
      "<leader>gl",
      function()
        Snacks.picker.git_log({
          finder = "git_log",
          format = "git_log",
          preview = "git_show",
          confirm = "git_checkout",
          layout = "vertical",
        })
      end,
      desc = "[G]it [L]og vertical view",
    },

    {
      "<leader>sN",
      function()
        Snacks.picker.grep({ title = "Grep Notes", cwd = vim.fn.expand("~/knowledge/notes") })
      end,
      desc = "Search Notes",
    },

    -- -- Iterate through incomplete tasks in Snacks_picker
    {
      "<leader>sti",
      function()
        Snacks.picker.grep({
          prompt = " ",
          -- pass your desired search as a static pattern
          search = "^\\s*- \\[ \\]",
          -- we enable regex so the pattern is interpreted as a regex
          regex = true,
          -- no “live grep” needed here since we have a fixed pattern
          live = false,
          -- restrict search to the current working directory
          dirs = { vim.g.notesdir },
          -- include files ignored by .gitignore
          args = { "--no-ignore" },
          -- Start in normal mode
          on_show = function()
            vim.cmd.stopinsert()
          end,
          finder = "grep",
          format = "file",
          show_empty = true,
          supports_live = false,
          layout = "ivy",
        })
      end,
      desc = "[S]earch for [T]asks [I]ncomplete",
    },
    -- -- Iterate throuth completed tasks in Snacks_picker lamw26wmal
    {
      "<leader>std",
      function()
        Snacks.picker.grep({
          prompt = " ",
          -- pass your desired search as a static pattern
          search = "^\\s*- \\[x\\] `done:",
          -- we enable regex so the pattern is interpreted as a regex
          regex = true,
          -- no “live grep” needed here since we have a fixed pattern
          live = false,
          -- restrict search to the current working directory
          dirs = { vim.g.notesdir },
          -- include files ignored by .gitignore
          args = { "--no-ignore" },
          -- Start in normal mode
          on_show = function()
            vim.cmd.stopinsert()
          end,
          finder = "grep",
          format = "file",
          show_empty = true,
          supports_live = false,
          layout = "ivy",
        })
      end,
      desc = "[S]earch for [T]asks [Done]",
    },
    {
      "<leader>stg",
      function()
        Snacks.picker.grep({
          prompt = " ",
          -- pass your desired search as a static pattern
          search = "TODO;",
          -- we enable regex so the pattern is interpreted as a regex
          regex = true,
          -- no “live grep” needed here since we have a fixed pattern
          live = false,
          -- restrict search to the current working directory
          dirs = { vim.g.notesdir },
          -- include files ignored by .gitignore
          args = { "--no-ignore" },
          -- Start in normal mode
          on_show = function()
            vim.cmd.stopinsert()
          end,
          finder = "grep",
          format = "file",
          show_empty = true,
          supports_live = false,
          layout = "ivy",
        })
      end,
      desc = "[S]earch for [T]ODOs [G]Completed in planning",
    },
    {
      "<leader>sp",
      function()
        Snacks.picker.spelling()
      end,
      desc = "[Search] for s[P]elling",
    },
    {
      "<M-esc>", mode = "t", [[<C-\><C-n>]], desc = "Normal terminal mode",
    },

    -- Open the image under the cursor full screen
    -- The inline `max_width`/`max_height` above do NOT apply here, image
    -- buffers are sized to the window they live in, so a full screen window
    -- means a full screen image. Press `q` or Escape to close it
    {
      "<leader>fif",
      function()
        local function open(src)
          local image_placement
          local win = Snacks.win({
            width = 0,
            height = 0,
            border = "none",
            -- The backdrop is a window with winblend, and blending breaks the
            -- unicode placeholders used to draw the image
            backdrop = false,
            wo = { winblend = 0 },
            bo = { bufhidden = "wipe" },
            keys = { ["<Esc>"] = "close" },
            on_close = function()
              if image_placement then
                Snacks.image.terminal.request({
                  a = "d",
                  d = "i",
                  i = image_placement.img.id,
                  p = image_placement.id,
                })
              end
            end,
          })
          Snacks.image.buf.attach(win.buf, {
            src = src,
            on_update = function(placement)
              image_placement = placement
              -- Draw directly so the full-screen image does not need underline colors.
              placement:render_fallback(placement:state())
            end,
          })
        end
        -- Already inside an image buffer, so just blow up that same image
        if vim.bo.filetype == "image" then
          return open(vim.api.nvim_buf_get_name(0))
        end
        -- Otherwise grab the image the cursor is sitting on in the document
        Snacks.image.doc.at_cursor(function(src)
          if not src then
            vim.notify("No image under the cursor", vim.log.levels.WARN)
            return
          end
          open(src)
        end)
      end,
      desc = "[F]ile [I]mage [F]ull screen",
    },
  },
}
