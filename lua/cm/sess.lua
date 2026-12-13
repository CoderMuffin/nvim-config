vim.opt.sessionoptions = "buffers,curdir,tabpages,winsize,terminal"

local session_dir = vim.fn.stdpath("data") .. "/sessions/"
if not vim.fn.isdirectory(session_dir) then
    vim.fn.mkdir(session_dir, "p")
end

local function session_name(dir)
    if dir == "" or dir == nil then
        dir = vim.fn.getcwd()
    end

    return session_dir .. dir:gsub("_", "_1"):gsub("[:\\/]", "_2")
end

local function save_session(dir)
    local session = session_name(dir)
    local session_data = {
        winsize = vim.fn.winrestcmd(),
        terminals = {}
    }

    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "terminal" then
            local content = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
            table.insert(session_data.terminals, {
                buf = buf,
                content = content
            })
        end
    end

    vim.cmd { cmd = "mksession", args = { session }, bang = true }
    local encoded = vim.json.encode(session_data)
    local f = io.open(session, "ab")
    if f then
        f:write(string.format("\nlua require('cm.sess').load_session_data(%q)\n", encoded))
        f:write("\nlua require('nvim-tree.api').tree.find_file { focus = false, open = true }\n")
        f:close()
    end
end

local function load_session(dir)
    local session = session_name(dir)

    if vim.fn.filereadable(session) == 1 then
        vim.cmd { cmd = "source", args = { session } }
        return true
    else
        return false
    end
end

local function load_session_data(data)
    vim.cmd("tabfirst")

    if data.winsize then
        vim.cmd(data.winsize)
    end

    if data and data.terminals then
        for term_data in data.terminals do
            vim.api.nvim_set_current_buf(term_data.buf)
            --vim.cmd("terminal")
            if vim.api.nvim_buf_is_valid(term_data.buf) then
                vim.api.nvim_buf_set_lines(term_data.buf, 0, -1, false, term_data.content)
            end
        end
    end

    vim.cmd("tabfirst")
end

vim.api.nvim_create_user_command("SaveSession", function(args) save_session(args.args) end, { nargs = "?" })
vim.api.nvim_create_user_command("LoadSession", function(args) load_session(args.args) end, { nargs = "?" })

vim.api.nvim_create_autocmd({ "VimLeavePre", "FocusLost", "VimSuspend" }, {
    callback = function()
        save_session()
    end,
    group = vim.api.nvim_create_augroup("SessionPersist", { clear = true })
})

return {
    load_session = load_session,
    load_session_data = load_session_data,
    save_session = save_session
}
