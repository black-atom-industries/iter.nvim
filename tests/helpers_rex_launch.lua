--- A stand-in for everything outside Neovim the launcher of iter's Rex
--- module reaches: `install` replaces `iter.rex.cli` in a child Neovim with a
--- fake that answers `rex`, `pgrep`, the socket lookup and `nvim --server`
--- from a world of canned replies, and records every call. Nothing reaches a
--- real Rex or a real Neovim, unless `world.real_remote` lets
--- `nvim --server` through to a test's own child Neovim.
---@class IterTestRexLaunchHelpers
local M = {}

M.SESSION = 'session:01a1f658-7c0a-71ad-8ff6-a1bcbc31504f'

M.TAB_API = 'window:01a1f658-7c1d-7a68-ab98-20d5c8f61312'
M.TAB_WEB = 'window:01a1f658-99dd-721b-9487-4b57b2db0f40'

--- The agent the review is for, in the tab `api`.
M.AGENT = 'block:01a1f658-997c-79c0-ae26-1bf77b9ba798'
M.AGENT_PID = 94903

--- A Neovim in the tab `web`, first in Rex's order.
M.NVIM_WEB = 'block:01a1f658-99d2-7340-9e15-3a5fca63239c'

--- A Neovim in the agent's tab `api`, after the agent.
M.NVIM_API = 'block:01a1f658-99b3-7134-b64a-0b9d9d31496a'

--- A shell in the tab `web`.
M.SHELL = 'block:01a1f658-9a2c-7d0b-a3ae-7899dc7d7f85'

M.TMPDIR = '/private/var/folders/xy/T/'
M.USER = 'me'
-- The version of the module iter writes, which the launcher expects.
M.MODULE = tostring(require('iter.rex.install').version())

---@param id string
---@return table
local function block(id)
    return {
        block_id = id,
        label = 'shell',
        creator_name = 'com.superlogical.terminal',
        flavor = 'com.superlogical.terminal.shell',
    }
end

---@param pid integer
---@param name string
---@param cwd string
---@return table
local function process(pid, name, cwd)
    local fg = { pid = pid, name = name, argv0 = name, cwd = cwd }

    return { last_exit = vim.NIL, child = fg, foreground = fg }
end

--- The world for an agent working in `repo`: the agent and a Neovim in the
--- tab `api`, a Neovim and a shell in the tab `web`. Both Neovims sit in
--- `elsewhere` until a case moves them, and both take a review.
---@param repo string
---@param elsewhere string
---@return table
function M.world(repo, elsewhere)
    return {
        window_ls = {
            revision = 3,
            session_id = M.SESSION,
            label = 'work',
            active_window_id = M.TAB_API,
            windows = {
                {
                    window_id = M.TAB_WEB,
                    label = 'web',
                    layers = {
                        {
                            layer_id = 'layer:web',
                            kind = 'tiled',
                            blocks = { block(M.NVIM_WEB), block(M.SHELL) },
                        },
                    },
                },
                {
                    window_id = M.TAB_API,
                    label = 'api',
                    layers = {
                        {
                            layer_id = 'layer:api',
                            kind = 'tiled',
                            blocks = { block(M.AGENT), block(M.NVIM_API) },
                        },
                    },
                },
            },
        },
        process = {
            [M.AGENT] = process(M.AGENT_PID, 'claude', repo),
            [M.NVIM_WEB] = process(81000, 'nvim', elsewhere),
            [M.NVIM_API] = process(82000, 'nvim', elsewhere),
            [M.SHELL] = process(83000, '-zsh', repo),
        },
        -- The Neovim in the foreground starts its server, `nvim --embed`.
        -- Keyed by pids as strings, which survive the trip to the child.
        children = { ['81000'] = { 81001 }, ['82000'] = { 82001 } },
        sockets = {
            ['81001'] = M.TMPDIR .. 'nvim.me/a1/nvim.81001.0',
            ['82001'] = M.TMPDIR .. 'nvim.me/b2/nvim.82001.0',
        },
        -- Per socket: the folder `getcwd()` answers and what `open` answers:
        -- `ok`, `busy`, `error` or `timeout`.
        remote = {
            [M.TMPDIR .. 'nvim.me/a1/nvim.81001.0'] = {
                cwd = elsewhere,
                open = 'ok',
            },
            [M.TMPDIR .. 'nvim.me/b2/nvim.82001.0'] = {
                cwd = elsewhere,
                open = 'ok',
            },
        },
        api = {
            ['session.describe_block'] = {
                block = { block_id = M.AGENT, window_id = M.TAB_API },
            },
            ['session.new_layer'] = {
                layer_id = 'layer:01a1f658-aaaa-7000-8000-000000000001',
                block_ids = { 'block:new' },
                revision = 4,
            },
            ['session.new_window'] = {
                window_id = 'window:new',
                block_ids = { 'block:new' },
                revision = 4,
            },
            ['session.new_split'] = {
                block_ids = { 'block:new' },
                revision = 4,
            },
            ['session.focus_block'] = { revision = 5 },
        },
        -- API methods that fail, with Rex's message.
        fail = {},
    }
end

--- Replace `iter.rex.cli` in `child` with the fake, answering from `world`.
--- Calls land in `_G.rex_calls` as `{ kind, args, stdin }`, with kind
--- `rex`, `children`, `sockets` or `remote`; the fields `open` was asked
--- with land in `_G.rex_opens`.
---@param child table MiniTest child Neovim
---@param world table
function M.install(child, world)
    child.lua(
        [=[
        local world = ...
        _G.rex_calls = {}
        _G.rex_opens = {}
        _G.rex_world = world

        local real = dofile(vim.api.nvim_get_runtime_file('lua/iter/rex/cli.lua', false)[1])

        local function record(kind, args, stdin)
            table.insert(_G.rex_calls, { kind = kind, args = args, stdin = stdin })
        end

        local function reply(value)
            return { code = 0, stdout = vim.json.encode(value), stderr = '' }
        end

        local function failed(code, err)
            return { code = code, stdout = '', stderr = err or '' }
        end

        local function rex(args, stdin)
            record('rex', args, stdin)

            local w = _G.rex_world

            if args[1] == 'window' and args[2] == 'ls' then
                return reply(w.window_ls)
            elseif args[1] == 'do' and args[2]:match('%.program_status$') then
                return reply((w.status or {})[args[4]] or { records = {} })
            elseif args[1] == 'do' then
                local value = w.process[args[4]]

                return value and reply(value) or failed(3, 'Error: no such block')
            elseif args[1] == 'api' then
                local method = args[3]

                if w.fail[method] then
                    return failed(1, 'Error: ' .. w.fail[method])
                end

                return reply(w.api[method] or {})
            elseif args[1] == 'focus' then
                return reply({})
            elseif args[1] == '--autostart=false' then
                return w.check or reply({})
            end

            return failed(2, 'unknown command')
        end

        local function remote(call)
            local entry = _G.rex_world.remote[call.socket]

            if entry == nil then
                return failed(1, 'no Neovim at ' .. call.socket)
            end

            if call.expr == 'getcwd()' then
                return { code = 0, stdout = entry.cwd, stderr = '' }
            end

            local json = call.expr:match("json_decode%('(.*)'%)%)$")

            table.insert(_G.rex_opens, {
                socket = call.socket,
                fields = vim.json.decode((json:gsub("''", "'"))),
            })

            if entry.open == 'timeout' then
                return failed(124)
            elseif entry.open == 'error' then
                return failed(2, "Lua: module 'iter.rex' not found")
            end

            return { code = 0, stdout = entry.open, stderr = '' }
        end

        package.loaded['iter.rex.cli'] = {
            run = function(args, stdin)
                return rex(args, stdin)
            end,
            run_all = function(calls)
                return vim.tbl_map(function(args)
                    return rex(args)
                end, calls)
            end,
            children = function(pid)
                record('children', { pid })
                return _G.rex_world.children[tostring(pid)] or {}
            end,
            sockets = function(tmpdir, user, pid)
                record('sockets', { tmpdir, user, pid })
                local socket = _G.rex_world.sockets[tostring(pid)]
                return socket and { socket } or {}
            end,
            remote_all = function(nvim, calls, timeout)
                for _, call in ipairs(calls) do
                    record('remote', { call.socket, call.expr, timeout })
                end

                if _G.rex_world.real_remote then
                    return real.remote_all(nvim, calls, timeout)
                end

                return vim.tbl_map(remote, calls)
            end,
        }
    ]=],
        { world }
    )
end

--- The launcher's arguments for the agent, with `extra` after them.
---@param extra? string[]
---@return string[]
function M.argv(extra)
    return vim.list_extend({
        '--block',
        M.AGENT,
        '--session',
        M.SESSION,
        '--module-version',
        M.MODULE,
        '--tmpdir',
        M.TMPDIR,
        '--user',
        M.USER,
    }, extra or {})
end

--- Run the launcher in `child` with `argv`.
---@param child table MiniTest child Neovim
---@param argv string[]
---@return IterRexLaunchResult
function M.launch(child, argv)
    return child.lua_get([[require('iter.rex.launch').run(...)]], { argv })
end

--- The recorded calls of `kind`, each as its args joined by spaces.
---@param child table MiniTest child Neovim
---@param kind string
---@return string[]
function M.calls(child, kind)
    return child.lua(
        [[local kind = ...
        return vim.iter(_G.rex_calls):filter(function(call) return call.kind == kind end):map(function(call)
            return table.concat(vim.tbl_map(tostring, call.args), ' ')
        end):totable()]],
        { kind }
    )
end

--- The API calls the fake received: the method and the decoded arguments.
---@param child table MiniTest child Neovim
---@return { method: string, args: table }[]
function M.api_calls(child)
    return child.lua_get([[(function()
        local out = {}
        for _, call in ipairs(_G.rex_calls) do
            if call.kind == 'rex' and call.args[1] == 'api' then
                table.insert(out, { method = call.args[3], args = vim.json.decode(call.stdin) })
            end
        end
        return out
    end)()]])
end

return M
