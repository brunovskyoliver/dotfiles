-- Native stand-ins for lualine, fidget, zen-mode, trouble, cloak and undotree.
local group = vim.api.nvim_create_augroup("OliverUI", {})
local autocmd = vim.api.nvim_create_autocmd
local map = vim.keymap.set

---------------------------------------------------------------------------
-- Statusline: the lualine layout with its gruvbox theme.
---------------------------------------------------------------------------
local c = {
    black = "#282828", white = "#ebdbb2", red = "#fb4934", green = "#b8bb26", blue = "#83a598",
    yellow = "#fe8019", gray = "#a89984", darkgray = "#3c3836", lightgray = "#504945",
    inactivegray = "#7c6f64",
}
-- mode -> { section a bg, section c bg, section c fg }
local theme = {
    normal = { c.gray, c.darkgray, c.gray },
    insert = { c.blue, c.lightgray, c.white },
    visual = { c.yellow, c.inactivegray, c.black },
    replace = { c.red, c.black, c.white },
    command = { c.green, c.inactivegray, c.black },
}
local labels = {
    n = "NORMAL", no = "O-PENDING", v = "VISUAL", V = "V-LINE", ["\22"] = "V-BLOCK", s = "SELECT",
    S = "S-LINE", ["\19"] = "S-BLOCK", i = "INSERT", R = "REPLACE", Rv = "V-REPLACE", c = "COMMAND",
    cv = "EX", r = "REPLACE", rm = "MORE", ["r?"] = "CONFIRM", ["!"] = "SHELL", t = "TERMINAL",
}
local kinds = {
    VISUAL = "visual", ["V-LINE"] = "visual", ["V-BLOCK"] = "visual", SELECT = "visual",
    ["S-LINE"] = "visual", ["S-BLOCK"] = "visual", INSERT = "insert", REPLACE = "replace",
    ["V-REPLACE"] = "replace", COMMAND = "command", EX = "command", MORE = "command", CONFIRM = "command",
}

local icon_hls = {}
local function set_statusline_hls()
    icon_hls = {}
    for kind, t in pairs(theme) do
        vim.api.nvim_set_hl(0, "StA_" .. kind, { fg = c.black, bg = t[1], bold = true })
        vim.api.nvim_set_hl(0, "StC_" .. kind, { fg = t[3], bg = t[2] })
    end
    vim.api.nvim_set_hl(0, "StB", { fg = c.white, bg = c.lightgray })
    vim.api.nvim_set_hl(0, "StInactive", { fg = c.gray, bg = c.darkgray })
    vim.api.nvim_set_hl(0, "StatusLine", { fg = c.gray, bg = c.darkgray })
    vim.api.nvim_set_hl(0, "StatusLineNC", { fg = c.gray, bg = c.darkgray })
end
set_statusline_hls()
autocmd("ColorScheme", { group = group, callback = set_statusline_hls })

-- Coloured filetype icon on the current section-c background, like lualine.
local function filetype(kind)
    local ft = vim.bo.filetype
    if ft == "" then
        return ""
    end
    local ok, devicons = pcall(require, "nvim-web-devicons")
    local icon, color = nil, nil
    if ok then
        icon, color = devicons.get_icon_color_by_filetype(ft, { default = false })
    end
    if not icon then
        return ft .. " "
    end
    local hl = "StIcon_" .. kind .. color:sub(2)
    if not icon_hls[hl] then
        vim.api.nvim_set_hl(0, hl, { fg = color, bg = theme[kind][2] })
        icon_hls[hl] = true
    end
    return ("%%#%s#%s%%#StC_%s# %s "):format(hl, icon, kind, ft)
end

local function filename(buf)
    local name = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].filetype == "oil" then
        name = vim.fn.fnamemodify(name:gsub("^oil://", ""), ":~")
    else
        name = name == "" and "[No Name]" or vim.fn.fnamemodify(name, ":t")
    end
    name = name:gsub("%%", "%%%%")
    if vim.bo[buf].modified then
        name = name .. " [+]"
    end
    if not vim.bo[buf].modifiable or vim.bo[buf].readonly then
        name = name .. " [-]"
    end
    return name
end

-- Branch from .git/HEAD on disk: no `git` process per buffer switch.
local function git_branch(buf)
    local name = vim.api.nvim_buf_get_name(buf):gsub("^oil://", "")
    local dir = name ~= "" and vim.fs.dirname(name) or vim.fn.getcwd()
    local root = vim.fs.root(dir, ".git")
    if not root then
        return nil
    end
    local git = root .. "/.git"
    if vim.fn.isdirectory(git) == 0 then -- worktree or submodule: ".git" is a file
        local f = io.open(git)
        local line = f and f:read("*l")
        if f then f:close() end
        git = line and line:match("^gitdir: (.+)$")
        if not git then
            return nil
        end
        if git:sub(1, 1) ~= "/" then
            git = root .. "/" .. git
        end
    end
    local f = io.open(git .. "/HEAD")
    if not f then
        return nil
    end
    local head = f:read("*l") or ""
    f:close()
    return head:match("^ref: refs/heads/(.+)$") or head:sub(1, 7)
end
autocmd({ "BufEnter", "FocusGained", "DirChanged" }, {
    group = group,
    callback = function(e)
        vim.b[e.buf].git_branch = git_branch(e.buf)
    end,
})
autocmd("User", {
    group = group,
    pattern = "FugitiveChanged",
    callback = function()
        vim.b.git_branch = git_branch(0)
    end,
})

-- LSP progress (was fidget). Redraws are throttled to 10 per second.
local progress, redraw_pending = {}, false
autocmd("LspProgress", {
    group = group,
    callback = function(e)
        local value = e.data.params.value
        if type(value) ~= "table" then
            return
        end
        local key = e.data.client_id .. ":" .. tostring(e.data.params.token)
        if value.kind == "end" then
            progress[key] = nil
        else
            local client = vim.lsp.get_client_by_id(e.data.client_id)
            progress[key] = ("%s: %s%s%s"):format(
                client and client.name or "lsp",
                value.title or "",
                value.message and (" " .. value.message) or "",
                value.percentage and (" " .. value.percentage .. "%") or ""
            )
        end
        if not redraw_pending then
            redraw_pending = true
            vim.defer_fn(function()
                redraw_pending = false
                vim.cmd.redrawstatus()
            end, 100)
        end
    end,
})
local function lsp_progress()
    local _, text = next(progress)
    return text and (text:gsub("%%", "%%%%") .. "  ") or ""
end

local fileformat_icons = { unix = "\u{e712}", dos = "\u{e70f}", mac = "\u{e711}" }

function _G.oliver_statusline()
    local win = vim.g.statusline_winid
    local buf = vim.api.nvim_win_get_buf(win)
    if win ~= vim.api.nvim_get_current_win() then
        return "%#StInactive# " .. filename(buf) .. "%=%3l:%-2v "
    end
    local mode = vim.api.nvim_get_mode().mode
    local label = labels[mode] or labels[mode:sub(1, 2)] or labels[mode:sub(1, 1)] or mode
    local kind = kinds[label] or "normal"
    local branch = vim.b.git_branch
    local line, last = vim.fn.line("."), vim.fn.line("$")
    local pos = line == 1 and "Top" or line == last and "Bot" or ("%2d%%%%"):format(math.floor(line / last * 100))
    local enc = vim.bo.fileencoding ~= "" and vim.bo.fileencoding or vim.o.encoding
    return table.concat({
        "%#StA_", kind, "# ", label, " ",
        branch and ("%#StB# \u{e0a0} " .. branch:gsub("%%", "%%%%") .. " ") or "",
        "%#StC_", kind, "# ", filename(buf), " %=",
        lsp_progress(), enc, " ", fileformat_icons[vim.bo.fileformat] or vim.bo.fileformat, " ", filetype(kind),
        "%#StB# ", pos, " ",
        "%#StA_", kind, "# %3l:%-2v ",
    })
end
vim.o.statusline = "%!v:lua.oliver_statusline()"
autocmd("ModeChanged", { group = group, command = "redrawstatus" })

---------------------------------------------------------------------------
-- Zen mode: current buffer in a centred float over a blank backdrop.
---------------------------------------------------------------------------
local zen = nil

local function zen_close()
    if not zen then
        return
    end
    local z = zen
    zen = nil
    pcall(vim.api.nvim_del_augroup_by_name, "OliverZen")
    vim.o.ruler, vim.o.showcmd = z.ruler, z.showcmd
    if vim.api.nvim_win_is_valid(z.win) then
        local cursor = vim.api.nvim_win_get_cursor(z.win)
        local buf = vim.api.nvim_win_get_buf(z.win)
        vim.api.nvim_win_close(z.win, true)
        if vim.api.nvim_win_is_valid(z.parent) then
            vim.api.nvim_set_current_win(z.parent)
            vim.api.nvim_win_set_buf(z.parent, buf)
            pcall(vim.api.nvim_win_set_cursor, z.parent, cursor)
        end
    end
    pcall(vim.api.nvim_win_close, z.bg, true)
end

local function zen_layout(width)
    local height = vim.o.lines - vim.o.cmdheight - (vim.o.laststatus == 3 and 1 or 0)
    width = math.min(width, vim.o.columns)
    return {
        relative = "editor", width = width, height = height, row = 0,
        col = math.floor((vim.o.columns - width) / 2 + 0.5),
    }
end

local function zen_open(width)
    local height = vim.o.lines - vim.o.cmdheight - (vim.o.laststatus == 3 and 1 or 0)
    local z = { parent = vim.api.nvim_get_current_win(), ruler = vim.o.ruler, showcmd = vim.o.showcmd }
    vim.o.ruler, vim.o.showcmd = false, false
    z.bg = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, {
        relative = "editor", width = vim.o.columns, height = height, row = 0, col = 0,
        focusable = false, style = "minimal", zindex = 30,
    })
    local layout = zen_layout(width)
    layout.zindex = 40
    z.win = vim.api.nvim_open_win(0, true, layout)
    for _, w in ipairs({ z.bg, z.win }) do
        vim.wo[w].winhighlight = "NormalFloat:Normal,EndOfBuffer:Normal"
        vim.wo[w].fillchars = "eob: ,fold: ,vert: "
    end
    vim.cmd("normal! zz")
    zen = z

    local zg = vim.api.nvim_create_augroup("OliverZen", {})
    autocmd("WinClosed", { group = zg, pattern = tostring(z.win), once = true, nested = true, callback = zen_close })
    autocmd("VimResized", {
        group = zg,
        callback = function()
            vim.api.nvim_win_set_config(z.win, zen_layout(width))
        end,
    })
    autocmd("WinEnter", {
        group = zg,
        callback = function()
            local win = vim.api.nvim_get_current_win()
            if win ~= z.win and vim.api.nvim_win_get_config(win).relative == "" then
                -- Returning from another float briefly lands in the parent first.
                vim.defer_fn(function()
                    if zen == z and vim.api.nvim_get_current_win() ~= z.win then
                        zen_close()
                    end
                end, 10)
            end
        end,
    })
end

local function zen_toggle(width, numbers)
    if zen then
        zen_close()
    else
        zen_open(width)
        vim.wo.number, vim.wo.relativenumber = numbers, numbers
        if not numbers then
            vim.wo.colorcolumn = "0"
        end
    end
    vim.wo.wrap = false
    ColorMyPencils()
end
map("n", "<leader>zz", function() zen_toggle(90, true) end)
map("n", "<leader>zZ", function() zen_toggle(80, false) end)

---------------------------------------------------------------------------
-- Lists (was trouble): quickfix and location list toggles.
---------------------------------------------------------------------------
local function list_open(loc)
    local info = loc and vim.fn.getloclist(0, { winid = 0 }) or vim.fn.getqflist({ winid = 0 })
    return info.winid ~= 0
end
local function toggle_list(loc, fill, keep_focus)
    if list_open(loc) then
        vim.cmd(loc and "lclose" or "cclose")
        return
    end
    if fill then
        fill()
    end
    local ok = pcall(vim.cmd, loc and "lopen" or "copen")
    if ok and keep_focus then
        vim.cmd.wincmd("p")
    end
end
map("n", "<leader>tt", function()
    toggle_list(true, function() vim.diagnostic.setloclist({ open = false }) end)
end, { desc = "Buffer diagnostics" })
map("n", "<leader>cs", function()
    if list_open(true) then
        return vim.cmd.lclose()
    end
    vim.lsp.buf.document_symbol({
        on_list = function(o)
            vim.fn.setloclist(0, {}, " ", o)
            vim.cmd.lopen()
            vim.cmd.wincmd("p")
        end,
    })
end, { desc = "Symbols" })
map("n", "<leader>cl", function()
    if list_open(false) then
        return vim.cmd.cclose()
    end
    vim.lsp.buf.references(nil, {
        on_list = function(o)
            vim.fn.setqflist({}, " ", o)
            vim.cmd("botright copen")
            vim.cmd.wincmd("p")
        end,
    })
end, { desc = "LSP refs" })
map("n", "<leader>tL", function() toggle_list(true) end, { desc = "Location list" })
map("n", "<leader>tQ", function() toggle_list(false) end, { desc = "Quickfix list" })

---------------------------------------------------------------------------
-- Cloak: overlay values in env-style files with "*".
---------------------------------------------------------------------------
local cloak_ns = vim.api.nvim_create_namespace("OliverCloak")
local cloak_files = { ".env*", "wrangler.toml", ".dev.vars" }
local cloak = { enabled = true, line = nil }

local function cloak_buf(buf)
    vim.api.nvim_buf_clear_namespace(buf, cloak_ns, 0, -1)
    if not cloak.enabled then
        return
    end
    local found = false
    for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        local first = line:find("=.", 1, false)
        if first and i ~= cloak.line then
            found = true
            vim.api.nvim_buf_set_extmark(buf, cloak_ns, i - 1, first, {
                virt_text = { { ("*"):rep(#line - first), "Comment" } },
                virt_text_pos = "overlay",
                hl_mode = "combine",
            })
        end
    end
    if found then
        vim.wo.wrap = false
    end
end
autocmd({ "BufEnter", "TextChanged", "TextChangedI", "TextChangedP" }, {
    group = group,
    pattern = cloak_files,
    callback = function(e) cloak_buf(e.buf) end,
})
local function cloak_set(on)
    cloak.enabled = on
    cloak_buf(0)
end
vim.api.nvim_create_user_command("CloakEnable", function() cloak_set(true) end, {})
vim.api.nvim_create_user_command("CloakDisable", function() cloak_set(false) end, {})
vim.api.nvim_create_user_command("CloakToggle", function() cloak_set(not cloak.enabled) end, {})
vim.api.nvim_create_user_command("CloakPreviewLine", function()
    local buf = vim.api.nvim_get_current_buf()
    cloak.line = vim.api.nvim_win_get_cursor(0)[1]
    cloak_buf(buf)
    autocmd({ "CursorMoved", "CursorMovedI", "BufLeave" }, {
        group = group,
        buffer = buf,
        callback = function(e)
            if e.event == "BufLeave" or vim.api.nvim_win_get_cursor(0)[1] ~= cloak.line then
                cloak.line = nil
                cloak_buf(buf)
                return true
            end
        end,
    })
end, {})

---------------------------------------------------------------------------
-- Undotree (built in since 0.12).
---------------------------------------------------------------------------
map("n", "<leader>u", function()
    vim.cmd.packadd("nvim.undotree")
    require("undotree").open({ command = "topleft 30vnew" })
end)
