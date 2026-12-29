local netcoredbg = vim.fn.stdpath("data") .. "/mason/packages/netcoredbg/libexec/netcoredbg-arm64/netcoredbg"
local pane_layout = {
    repl = 2,
    console = 2,
    stacks = 1,
    scopes = 1,
    watches = 1,
    breakpoints = 1,
}

local function toggle_ui(name)
    return function()
        local dapui = require("dapui")
        dapui.close()
        dapui.toggle(pane_layout[name])
    end
end

return {
    {
        "mfussenegger/nvim-dap",
        dependencies = {
            "rcarriga/nvim-dap-ui",
            "nvim-neotest/nvim-nio",
            "jay-babu/mason-nvim-dap.nvim",
            "mason-org/mason.nvim",
        },
        keys = {
            { "<F8>", function() require("dap").continue() end, desc = "Debug: Continue" },
            { "<F10>", function() require("dap").step_over() end, desc = "Debug: Step Over" },
            { "<F11>", function() require("dap").step_into() end, desc = "Debug: Step Into" },
            { "<F12>", function() require("dap").step_out() end, desc = "Debug: Step Out" },
            { "<leader>b", function() require("dap").toggle_breakpoint() end, desc = "Debug: Toggle Breakpoint" },
            { "<leader>B", function()
                require("dap").set_breakpoint(vim.fn.input("Breakpoint condition: "))
            end, desc = "Debug: Conditional Breakpoint" },
            { "<leader>dr", toggle_ui("repl"), desc = "Debug: repl" },
            { "<leader>ds", toggle_ui("stacks"), desc = "Debug: stacks" },
            { "<leader>dw", toggle_ui("watches"), desc = "Debug: watches" },
            { "<leader>db", toggle_ui("breakpoints"), desc = "Debug: breakpoints" },
            { "<leader>dS", toggle_ui("scopes"), desc = "Debug: scopes" },
            { "<leader>dc", toggle_ui("console"), desc = "Debug: console" },
        },
        config = function()
            local dap, dapui = require("dap"), require("dapui")
            require("mason").setup()

            dapui.setup({
                layouts = {
                    {
                        elements = {
                            { id = "scopes", size = 0.52 },
                            { id = "stacks", size = 0.24 },
                            { id = "watches", size = 0.14 },
                            { id = "breakpoints", size = 0.10 },
                        },
                        size = 30,
                        position = "right",
                    },
                    {
                        elements = {
                            { id = "repl", size = 0.7 },
                            { id = "console", size = 0.3 },
                        },
                        size = 8,
                        position = "bottom",
                    },
                },
            })

            dap.listeners.after.event_initialized.dapui = dapui.open
            dap.listeners.before.event_terminated.dapui = dapui.close
            dap.listeners.before.event_exited.dapui = dapui.close

            -- Without codelldb, use gdb's built-in DAP server for C, C++ and Rust.
            local codelldb = vim.fn.stdpath("data") .. "/mason/packages/codelldb"
            if not vim.uv.fs_stat(codelldb) and vim.fn.executable("gdb") == 1 then
                dap.adapters.gdb = { type = "executable", command = "gdb", args = { "--interpreter=dap" } }
                local launch = {
                    type = "gdb", name = "GDB: Launch", request = "launch", cwd = "${workspaceFolder}",
                    program = function()
                        return vim.fn.input("Path to executable: ", vim.fn.getcwd() .. "/", "file")
                    end,
                }
                local launch_args = vim.tbl_extend("force", launch, {
                    name = "GDB: Launch (args)",
                    args = function()
                        return vim.split(vim.fn.input("Args: "), " +", { trimempty = true })
                    end,
                })
                for _, ft in ipairs({ "c", "cpp", "rust" }) do
                    dap.configurations[ft] = { launch, launch_args }
                end
            end

            local function file_args(name)
                return {
                    type = "delve", name = name, request = "launch", program = "${file}",
                    outputMode = "remote",
                    args = function() return vim.split(vim.fn.input("args> "), " ") end,
                }
            end
            require("mason-nvim-dap").setup({
                handlers = {
                    function(config)
                        require("mason-nvim-dap").default_setup(config)
                    end,
                    python = function(config)
                        config.configurations = config.configurations or {}
                        table.insert(config.configurations, {
                            type = "python", request = "launch", name = "Python: current file",
                            program = "${file}", console = "internalConsole",
                        })
                        require("mason-nvim-dap").default_setup(config)
                    end,
                    delve = function(config)
                        table.insert(config.configurations, 1, file_args("file"))
                        table.insert(config.configurations, 1, file_args("file args"))
                        require("mason-nvim-dap").default_setup(config)
                    end,
                    coreclr = function(config)
                        if vim.fn.executable(netcoredbg) == 1 then
                            config.adapters = {
                                type = "executable",
                                command = netcoredbg,
                                args = { "--interpreter=vscode" },
                            }
                        end
                        require("mason-nvim-dap").default_setup(config)
                    end,
                },
            })
        end,
    },
}
