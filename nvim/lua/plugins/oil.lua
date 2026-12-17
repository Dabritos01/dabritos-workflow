return {
  "stevearc/oil.nvim",
  dependencies = { "nvim-tree/nvim-web-devicons" },
  lazy = false,
  opts = {
    default_file_explorer = true,
    keymaps = {
      ["gy"] = "actions.copy_to_system_clipboard",
      ["gp"] = "actions.paste_from_system_clipboard",
    },
  },
  init = function()
    -- Let language servers rewrite imports when files are renamed or moved in Oil
    vim.api.nvim_create_autocmd("User", {
      pattern = "OilActionsPost",
      callback = function(ev)
        if ev.data.err then return end
        for _, action in ipairs(ev.data.actions) do
          if action.type == "move" then
            local _, src = require("oil.util").parse_url(action.src_url)
            local _, dest = require("oil.util").parse_url(action.dest_url)
            if src and dest then Snacks.rename.on_rename_file(src, dest) end
          end
        end
      end,
    })
  end,
  keys = {
    { "-", "<cmd>Oil<cr>", desc = "Open parent directory" },
  },
}
