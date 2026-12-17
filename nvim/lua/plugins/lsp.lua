-- Non-LSP tools that mason-lspconfig does not manage
local mason_tools = { "prettierd", "tree-sitter-cli" }

local ts_settings = {
  updateImportsOnFileMove = { enabled = "always" },
  inlayHints = {
    parameterNames = { enabled = "literals" },
    parameterTypes = { enabled = true },
    variableTypes = { enabled = false },
    propertyDeclarationTypes = { enabled = true },
    functionLikeReturnTypes = { enabled = true },
    enumMemberValues = { enabled = true },
  },
}

-- Apply the single code action of the given kind without prompting.
local function code_action(kind)
  return function()
    vim.lsp.buf.code_action({ apply = true, context = { only = { kind }, diagnostics = {} } })
  end
end

-- Jump to the implementation instead of the .d.ts declaration.
local function goto_source_definition(client, bufnr)
  local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
  client:request("workspace/executeCommand", {
    command = "typescript.goToSourceDefinition",
    arguments = { params.textDocument.uri, params.position },
  }, function(err, result)
    if err or not result or vim.tbl_isempty(result) then
      vim.notify("No source definition found", vim.log.levels.INFO)
      return
    end
    if #result == 1 then
      vim.lsp.util.show_document(result[1], client.offset_encoding, { focus = true })
      return
    end
    vim.fn.setqflist({}, " ", {
      title = "Source Definitions",
      items = vim.lsp.util.locations_to_items(result, client.offset_encoding),
    })
    Snacks.picker.qflist()
  end, bufnr)
end

-- vtsls delegates the destination prompt of "Move to file" to the client.
local function register_move_to_file(client)
  client.commands["_typescript.moveToFileRefactoring"] = function(command)
    local action, uri, range = unpack(command.arguments)
    local fname = vim.uri_to_fname(uri)

    local function move(target)
      client:request("workspace/executeCommand", {
        command = command.command,
        arguments = { action, uri, range, target },
      })
    end

    client:request("workspace/executeCommand", {
      command = "typescript.tsserverRequest",
      arguments = {
        "getMoveToRefactoringFileSuggestions",
        {
          file = fname,
          startLine = range.start.line + 1,
          startOffset = range.start.character + 1,
          endLine = range["end"].line + 1,
          endOffset = range["end"].character + 1,
        },
      },
    }, function(_, result)
      local files = result and result.body and result.body.files or {}
      table.insert(files, 1, "Enter new path...")
      vim.ui.select(files, {
        prompt = "Move to file",
        format_item = function(f) return vim.fn.fnamemodify(f, ":~:.") end,
      }, function(choice)
        if not choice then return end
        if choice ~= files[1] then return move(choice) end
        vim.ui.input({
          prompt = "Move to file: ",
          default = vim.fn.fnamemodify(fname, ":h") .. "/",
          completion = "file",
        }, function(target)
          if target and target ~= "" then move(target) end
        end)
      end)
    end)
  end
end

return {
  {
    "williamboman/mason.nvim",
    config = function()
      require("mason").setup()
      local registry = require("mason-registry")
      registry.refresh(function()
        for _, name in ipairs(mason_tools) do
          local ok, pkg = pcall(registry.get_package, name)
          if ok and not pkg:is_installed() and not pkg:is_installing() then pkg:install() end
        end
      end)
    end,
  },
  {
    "williamboman/mason-lspconfig.nvim",
    dependencies = {
      "williamboman/mason.nvim",
    },
    opts = {
      ensure_installed = { "basedpyright", "dockerls", "eslint", "graphql", "marksman", "ruff", "vtsls" },
      -- vtsls replaces ts_ls; never run both
      automatic_enable = { exclude = { "ts_ls" } },
    },
  },
  {
    "neovim/nvim-lspconfig",
    event = { "BufReadPre", "BufNewFile" },
    dependencies = {
      "williamboman/mason.nvim",
      "williamboman/mason-lspconfig.nvim",
    },
    config = function()
      vim.diagnostic.config({
        severity_sort = true,
        virtual_text = { current_line = true, source = "if_many" },
        float = { border = "rounded", source = true },
      })

      -- Keymaps on LSP attach ([d, ]d, grn, gra, grr and gri are Neovim defaults)
      vim.api.nvim_create_autocmd("LspAttach", {
        callback = function(ev)
          local client = assert(vim.lsp.get_client_by_id(ev.data.client_id))
          local function map(mode, lhs, rhs, desc)
            vim.keymap.set(mode, lhs, rhs, { buffer = ev.buf, desc = desc })
          end

          map("n", "K", function() vim.lsp.buf.hover({ border = "rounded" }) end, "Hover")
          map({ "n", "x" }, "<leader>ca", vim.lsp.buf.code_action, "Code Action")
          map("n", "<leader>rn", vim.lsp.buf.rename, "Rename Symbol")
          map("n", "gl", vim.diagnostic.open_float, "Show Line Diagnostics")
          map("n", "<leader>co", code_action("source.organizeImports"), "Organize Imports")

          if client.name == "vtsls" then
            map("n", "<leader>cm", code_action("source.addMissingImports.ts"), "Add Missing Imports")
            map("n", "<leader>cu", code_action("source.removeUnusedImports"), "Remove Unused Imports")
            map("n", "gD", function() goto_source_definition(client, ev.buf) end, "Goto Source Definition")
          end

          -- basedpyright owns hover for Python
          if client.name == "ruff" then
            client.server_capabilities.hoverProvider = false
          end
        end,
      })

      -- vtsls runs the workspace TypeScript through tsserver; revisit when projects move to TS7 (tsgo).
      vim.lsp.config("vtsls", {
        settings = {
          vtsls = {
            autoUseWorkspaceTsdk = true,
            enableMoveToFileCodeAction = true,
            experimental = {
              maxInlayHintLength = 30,
              completion = { enableServerSideFuzzyMatch = true },
            },
          },
          typescript = ts_settings,
          javascript = ts_settings,
        },
        on_attach = register_move_to_file,
      })
      vim.lsp.enable("vtsls")

      vim.lsp.config("eslint", {})
      vim.lsp.enable("eslint")

      vim.lsp.config("marksman", {})
      vim.lsp.enable("marksman")

      vim.lsp.config("basedpyright", {
        settings = {
          basedpyright = {
            -- ruff organizes imports
            disableOrganizeImports = true,
            analysis = { typeCheckingMode = "standard" },
          },
        },
        before_init = function(_, config)
          local python = config.root_dir and vim.fs.joinpath(config.root_dir, ".venv", "bin", "python")
          if python and vim.uv.fs_stat(python) then
            config.settings.python = { pythonPath = python }
          end
        end,
      })
      vim.lsp.enable("basedpyright")

      vim.lsp.config("ruff", {})
      vim.lsp.enable("ruff")

      vim.filetype.add({ extension = { gql = "graphql" } })
      vim.lsp.config("graphql", {
        filetypes = { "graphql" },
        root_dir = function(bufnr, on_dir)
          on_dir(vim.fs.root(bufnr, { "schema.gql" }))
        end,
        cmd = function(dispatchers, config)
          local root_dir = assert(config.root_dir)
          local config_dir = vim.fs.joinpath(vim.fn.stdpath("cache"), "graphql-lsp", vim.fn.sha256(root_dir))
          local config_path = vim.fs.joinpath(config_dir, "graphql.config.json")
          local config_json = vim.json.encode({ schema = vim.fs.joinpath(root_dir, "schema.gql") })

          vim.fn.mkdir(config_dir, "p")
          vim.fn.writefile({ config_json }, config_path)

          return vim.lsp.rpc.start(
            { "graphql-lsp", "server", "-m", "stream", "-c", config_dir },
            dispatchers,
            { cwd = root_dir }
          )
        end,
      })
      vim.lsp.enable("graphql")
    end,
  },
}
