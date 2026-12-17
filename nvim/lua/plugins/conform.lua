local prettier = { "prettierd", "prettier", stop_after_first = true }

-- Keeps prettier away from markdown/yaml/json outside JS projects.
local function in_node_project(_, ctx)
  return vim.fs.root(ctx.buf, "package.json") ~= nil
end

-- Runs before the formatter so prettier always has the last word.
local function eslint_fix(bufnr)
  local client = vim.lsp.get_clients({ bufnr = bufnr, name = "eslint" })[1]
  if not client then return end
  client:request_sync("workspace/executeCommand", {
    command = "eslint.applyAllFixes",
    arguments = {
      {
        uri = vim.uri_from_bufnr(bufnr),
        version = vim.lsp.util.buf_versions[bufnr],
      },
    },
  }, 3000, bufnr)
end

return {
  "stevearc/conform.nvim",
  event = "BufWritePre",
  config = function()
    require("conform").setup({
      formatters_by_ft = {
        typescript = prettier,
        typescriptreact = prettier,
        javascript = prettier,
        javascriptreact = prettier,
        json = prettier,
        jsonc = prettier,
        css = prettier,
        scss = prettier,
        html = prettier,
        graphql = prettier,
        markdown = prettier,
        yaml = prettier,
        python = { "ruff_format" },
      },
      formatters = {
        prettierd = { condition = in_node_project },
        prettier = { condition = in_node_project },
      },
      format_on_save = function(bufnr)
        eslint_fix(bufnr)
        return { timeout_ms = 2000, lsp_format = "fallback" }
      end,
    })
  end,
}
