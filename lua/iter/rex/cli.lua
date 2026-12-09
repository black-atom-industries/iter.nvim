--- Every outside call of iter's Rex code: the `rex` binary, `pgrep`, the
--- lookup of Neovim's sockets and `nvim --server`. Nothing else in
--- `iter.rex` starts a process or reads the file system, so tests replace
--- this module and never reach a real Rex or a real Neovim.

local M = {}

---@class IterRexResult
---@field code integer the exit code; 124 when the call timed out
---@field stdout string
---@field stderr string

-- A call that takes longer is ended, so a hung `rex` can't freeze the editor.
local TIMEOUT_MS = 5000

--- The `rex` to run: `bin` when given, else `$REX_BIN_DIR/rex`, the one Rex
--- puts in every pane, else `rex` on PATH.
---@param bin? string
---@return string
local function rex_path(bin)
    if bin ~= nil and bin ~= '' then
        return bin
    end

    local dir = vim.env.REX_BIN_DIR

    if dir ~= nil and dir ~= '' then
        return dir .. '/rex'
    end

    return 'rex'
end

---@param cmd string[]
---@param stdin? string
---@param timeout? integer milliseconds, `TIMEOUT_MS` when nil
---@return vim.SystemObj?
---@return string? error
local function start(cmd, stdin, timeout)
    local ok, obj = pcall(
        vim.system,
        cmd,
        { text = true, stdin = stdin, timeout = timeout or TIMEOUT_MS }
    )

    if not ok then
        return nil, tostring(obj)
    end

    return obj
end

---@param obj vim.SystemObj?
---@param err? string
---@return IterRexResult
local function finish(obj, err)
    if obj == nil then
        return { code = 127, stdout = '', stderr = err or '' }
    end

    local result = obj:wait()

    return {
        code = result.code,
        stdout = result.stdout or '',
        stderr = result.stderr or '',
    }
end

--- Run `rex` with `args`, writing `stdin` to it when given.
---@param args string[]
---@param stdin? string
---@param bin? string the `rex` to run, see `rex_path`
---@return IterRexResult
function M.run(args, stdin, bin)
    return finish(start(vim.list_extend({ rex_path(bin) }, args), stdin))
end

--- Run every call of `calls` at once and wait for all of them: the results
--- in the same order.
---@param calls string[][] the args of each call
---@param bin? string the `rex` to run, see `rex_path`
---@return IterRexResult[]
function M.run_all(calls, bin)
    local started = vim.tbl_map(function(args)
        return { start(vim.list_extend({ rex_path(bin) }, args)) }
    end, calls)

    return vim.tbl_map(function(pair)
        return finish(pair[1], pair[2])
    end, started)
end

--- The processes whose parent is `pid`. Rex actions run with a bare PATH,
--- so `pgrep` is named by its path.
---@param pid integer
---@return integer[]
function M.children(pid)
    local result = finish(start({ '/usr/bin/pgrep', '-P', tostring(pid) }))
    local pids = {}

    if result.code ~= 0 then
        return pids
    end

    for _, line in ipairs(vim.split(result.stdout, '\n', { trimempty = true })) do
        table.insert(pids, tonumber(vim.trim(line)))
    end

    return pids
end

--- The sockets Neovim process `pid` listens on in the folder Neovim keeps
--- them in when `$XDG_RUNTIME_DIR` is unset: `<tmpdir>/nvim.<user>/*/nvim.<pid>.0`.
---@param tmpdir string
---@param user string
---@param pid integer
---@return string[]
function M.sockets(tmpdir, user, pid)
    local pattern = vim.fs.joinpath(
        vim.fs.normalize(tmpdir),
        'nvim.' .. user,
        '*',
        'nvim.' .. pid .. '.0'
    )

    return vim.fn.glob(pattern, true, true)
end

--- Evaluate each call's `expr` in the Neovim at its `socket`, all at once,
--- with `nvim --server --remote-expr`: the results in the same order. A
--- Neovim that doesn't answer within `timeout` milliseconds, such as one
--- waiting at a prompt, ends with code 124.
---@param nvim string the `nvim` to run
---@param calls { socket: string, expr: string }[]
---@param timeout integer
---@return IterRexResult[]
function M.remote_all(nvim, calls, timeout)
    local started = vim.tbl_map(function(call)
        return {
            start({
                nvim,
                '--clean',
                '--headless',
                '--server',
                call.socket,
                '--remote-expr',
                call.expr,
            }, nil, timeout),
        }
    end, calls)

    return vim.tbl_map(function(pair)
        return finish(pair[1], pair[2])
    end, started)
end

return M
