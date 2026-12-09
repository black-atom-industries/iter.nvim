--- Every outside call of iter's Rex code: the `rex` binary, run through
--- `vim.system`. Nothing else in `iter.rex` starts a process, so tests
--- replace this module and never reach a real Rex.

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
---@return vim.SystemObj?
---@return string? error
local function start(cmd, stdin)
    local ok, obj = pcall(
        vim.system,
        cmd,
        { text = true, stdin = stdin, timeout = TIMEOUT_MS }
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

return M
