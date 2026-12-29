-- Mason only installs binaries; servers are configured with the native
-- vim.lsp API using the configs that ship with nvim-lspconfig.
local tools = {
    "lua-language-server", "rust-analyzer", "gopls", "basedpyright", "ruff", "clangd",
    "html-lsp", "css-lsp", "json-lsp", "emmet-language-server", "yaml-language-server",
    "gh-actions-language-server", "bash-language-server", "marksman", "roslyn-language-server",
    "stylua", "goimports", "csharpier", "prettier", "xmlformatter", "shfmt",
    "delve", "debugpy", "codelldb", "netcoredbg",
}

local servers = {
    "lua_ls", "rust_analyzer", "gopls", "basedpyright", "ruff", "clangd", "html", "cssls",
    "jsonls", "emmet_language_server", "yamlls", "gh_actions_ls", "bashls", "marksman",
    "texlab", "roslyn_ls",
}

-- Mason bundles a runtime or TypeScript copy with each of these. Skip its
-- package where a smaller system one is already on PATH.
local system_tools = {
    ["html-lsp"] = "vscode-html-language-server",
    ["css-lsp"] = "vscode-css-language-server",
    ["json-lsp"] = "vscode-json-language-server",
    ["basedpyright"] = "basedpyright-langserver",
    ["clangd"] = "clangd",
    ["codelldb"] = "gdb", -- see the gdb adapter in debug.lua
}
tools = vim.tbl_filter(function(name)
    local bin = system_tools[name]
    return not (bin and vim.fn.executable(bin) == 1)
end, tools)

-- Loading the registry costs memory every session, so only do it when a
-- package directory is actually missing.
local function install_missing()
    local packages = vim.fn.stdpath("data") .. "/mason/packages/"
    local missing = vim.iter(tools):any(function(name)
        return not vim.uv.fs_stat(packages .. name)
    end)
    if not missing then
        return
    end
    local registry = require("mason-registry")
    registry.refresh(function()
        for _, name in ipairs(tools) do
            local ok, pkg = pcall(registry.get_package, name)
            if ok and not pkg:is_installed() then
                pkg:install()
            end
        end
    end)
end

return {
    {
        "mason-org/mason.nvim",
        cmd = "Mason",
        opts = {},
    },
    {
        "neovim/nvim-lspconfig",
        event = { "BufReadPre", "BufNewFile" },
        dependencies = { "mason-org/mason.nvim", "saghen/blink.cmp" },
        config = function()
            require("mason").setup()
            install_missing()

            vim.lsp.config("*", { capabilities = require("blink.cmp").get_lsp_capabilities() })

            -- Indexing $VIMRUNTIME roughly doubles lua_ls memory; only Neovim
            -- configs and plugins need it.
            local nvim_config = vim.fn.resolve(vim.fn.stdpath("config"))
            vim.lsp.config("lua_ls", {
                before_init = function(_, config)
                    local root = config.root_dir and vim.fn.resolve(config.root_dir) or ""
                    if vim.startswith(root, nvim_config) or vim.startswith(nvim_config, root .. "/")
                        or vim.uv.fs_stat(root .. "/lua") then
                        config.settings.Lua.workspace.library = { vim.env.VIMRUNTIME }
                    end
                end,
                settings = {
                    Lua = {
                        runtime = { version = "LuaJIT" },
                        workspace = { checkThirdParty = false },
                    },
                },
            })

            -- rust-analyzer is the biggest memory user. Skip indexing every
            -- dependency at startup and keep fewer parsed files cached.
            vim.lsp.config("rust_analyzer", {
                settings = {
                    ["rust-analyzer"] = {
                        cachePriming = { enable = false },
                        lru = { capacity = 64 },
                        files = { excludeDirs = { "target", "node_modules", ".git" } },
                    },
                },
            })

            vim.lsp.config("gopls", {
                settings = { gopls = { usePlaceholders = false } },
            })

            vim.lsp.config("basedpyright", {
                settings = {
                    basedpyright = {
                        disableOrganizeImports = true, -- ruff does this
                        analysis = { typeCheckingMode = "standard" },
                    },
                },
            })

            vim.lsp.config("clangd", {
                -- Precompiled headers live on disk instead of in RAM.
                cmd = { "clangd", "--background-index", "--clang-tidy", "--header-insertion=never", "--pch-storage=disk" },
            })

            vim.lsp.config("html", { filetypes = { "html", "templ" } })

            vim.lsp.config("yamlls", {
                settings = {
                    redhat = { telemetry = { enabled = false } },
                    yaml = { schemaStore = { enable = true } },
                },
            })

            vim.lsp.config("roslyn_ls", {
                cmd = {
                    "roslyn-language-server",
                    "--logLevel", "Warning",
                    "--extensionLogDirectory", vim.fs.joinpath(vim.uv.os_tmpdir(), "roslyn_ls/logs"),
                    "--stdio",
                },
                -- Smaller, workstation-style .NET heap: ~560 -> ~425 MB on ResQFlow.
                cmd_env = { DOTNET_GCConserveMemory = "7", DOTNET_gcServer = "0", DOTNET_GCgen0size = "0x1000000" },
                settings = {
                    ["csharp|completion"] = {
                        dotnet_show_completion_items_from_unimported_namespaces = true,
                    },
                },
            })

            local latex = require("config.latex")
            local use_latexmk = vim.fn.executable("latexmk") == 1
            vim.lsp.config("texlab", {
                root_dir = function(buf, on_dir)
                    on_dir(latex.project_root(buf))
                end,
                before_init = function(_, config)
                    local dir = latex.build_directory(config.root_dir)
                    local build = config.settings.texlab.build
                    build.auxDirectory, build.logDirectory, build.pdfDirectory = dir, dir, dir
                    build.args = use_latexmk
                        and { "-pdf", "-interaction=nonstopmode", "-synctex=1", "-outdir=" .. dir, "%f" }
                        or { "--keep-logs", "--keep-intermediates", "--synctex", "--outdir", dir, "%f" }
                end,
                settings = {
                    texlab = {
                        build = {
                            executable = use_latexmk and "latexmk" or "tectonic",
                            onSave = false, -- VimTeX owns compilation.
                        },
                        chktex = { onOpenAndSave = false, onEdit = false },
                        diagnosticsDelay = 500,
                    },
                },
            })

            vim.lsp.enable(servers)

            -- basedpyright answers hover for Python; ruff's is redundant.
            vim.api.nvim_create_autocmd("LspAttach", {
                callback = function(e)
                    local client = vim.lsp.get_client_by_id(e.data.client_id)
                    if client and client.name == "ruff" then
                        client.server_capabilities.hoverProvider = false
                    end
                end,
            })

            -- Stop servers when none of their buffers has been on screen for
            -- 5 minutes; start them again when one of those buffers is shown.
            local idle_timer, stopped = vim.uv.new_timer(), {}
            local function stop_idle_servers()
                local visible = {}
                for _, win in ipairs(vim.api.nvim_list_wins()) do
                    visible[vim.api.nvim_win_get_buf(win)] = true
                end
                for _, client in ipairs(vim.lsp.get_clients()) do
                    local bufs = vim.tbl_keys(client.attached_buffers)
                    if not vim.iter(bufs):any(function(b) return visible[b] end) then
                        for _, b in ipairs(bufs) do
                            stopped[b] = true
                        end
                        client:stop()
                    end
                end
            end
            vim.api.nvim_create_autocmd({ "BufHidden", "LspDetach" }, {
                callback = function()
                    idle_timer:start(5 * 60 * 1000, 0, vim.schedule_wrap(stop_idle_servers))
                end,
            })
            vim.api.nvim_create_autocmd("BufWinEnter", {
                callback = function(e)
                    if stopped[e.buf] then
                        stopped[e.buf] = nil
                        vim.api.nvim_exec_autocmds("FileType", { group = "nvim.lsp.enable", buffer = e.buf })
                    end
                end,
            })

            vim.diagnostic.config({ float = { source = true, header = "", prefix = "" } })
        end,
    },
    {
        "stevearc/conform.nvim",
        event = "BufWritePre",
        cmd = "ConformInfo",
        keys = {
            { "<leader>f", function() require("conform").format({ lsp_format = "fallback" }) end, desc = "Format" },
        },
        opts = {
            formatters_by_ft = {
                lua = { "stylua" },
                python = { "ruff_organize_imports", "ruff_format" },
                go = { "goimports", "gofmt" },
                rust = { "rustfmt" },
                cs = { "csharpier" },
                c = { "clang_format" },
                cpp = { "clang_format" },
                html = { "prettier" },
                css = { "prettier" },
                json = { "prettier" },
                javascript = { "prettier" },
                typescript = { "prettier" },
                xml = { "xmlformatter" },
                sh = { "shfmt" },
                ["_"] = { "trim_whitespace" },
            },
            format_on_save = { timeout_ms = 1000, lsp_format = "never" },
        },
    },
}
