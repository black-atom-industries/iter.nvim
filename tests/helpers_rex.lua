--- A stand-in Rex for tests: `install` replaces `iter.rex.cli` in a child
--- Neovim with a fake that answers from a world of canned replies, shaped
--- like real Rex 0.1 JSON, and records every call. Nothing reaches a `rex`.
---@class IterTestRexHelpers
local M = {}

M.SESSION = 'session:01a1f658-7c0a-71ad-8ff6-a1bcbc31504f'

--- The block this Neovim runs in, in the tab `api`.
M.OWN = 'block:01a1f658-7c0b-702a-a296-443d917d0001'

--- Claude in the tab `api`, in the repository, idle.
M.CLAUDE = 'block:01a1f658-997c-79c0-ae26-1bf77b9ba798'

--- Codex in the tab `api`, in another folder, working.
M.CODEX = 'block:01a1f658-99b3-7134-b64a-0b9d9d31496a'

--- Claude in the tab `web`, in the repository's `src`, at a permission prompt.
M.BLOCKED = 'block:01a1f658-99d2-7340-9e15-3a5fca63239c'

--- Pi under node in the tab `web`, in another folder, in a block labelled
--- `notes`.
M.PI = 'block:01a1f658-9a0c-787b-86a3-99ceb5eda7cc'

--- A shell in the tab `web`.
M.SHELL = 'block:01a1f658-9a2c-7d0b-a3ae-7899dc7d7f85'

--- A block of another kind in the tab `web`.
M.BROWSER = 'block:01a1f658-9a2c-7d0b-a3ae-7899dcb20000'

M.CLAUDE_PID = 94903

---@param id string
---@param label string
---@param creator? string
---@return table
local function block(id, label, creator)
    creator = creator or 'com.superlogical.terminal'

    return {
        block_id = id,
        label = label,
        creator_name = creator,
        flavor = creator .. '.shell',
        host_id = '08be673c-a3f7-4b0b-ac08-30e0fbd6ac5a',
    }
end

---@param id string
---@param label string
---@param blocks table[]
---@return table
local function window(id, label, blocks)
    return {
        window_id = id,
        label = label,
        layers = {
            {
                layer_id = id:gsub('window', 'layer'),
                kind = 'tiled',
                blocks = blocks,
            },
        },
    }
end

---@param pid integer
---@param fields table
---@return table
local function process(pid, fields)
    local fg = vim.tbl_extend('force', {
        pid = pid,
        user_id = 501,
        user = 'me',
        script = vim.NIL,
    }, fields)

    return {
        last_exit = vim.NIL,
        child = fg,
        foreground = fg,
        home = '/Users/me',
    }
end

---@param pid integer
---@param records table[]
---@return table
local function status(pid, records)
    return {
        records = vim.tbl_map(function(record)
            return vim.tbl_extend('force', {
                updated_at = '2026-11-19T19:26:04.179801-05:00',
                owner = { pid = pid, name = 'claude' },
            }, record)
        end, records),
    }
end

---@param text string
---@param pid integer
---@return table
local function title(text, pid)
    return { title = text, owner = { pid = pid, name = 'claude' } }
end

--- The world the fake answers from, for a review of `repo`: the session
--- `work` with the tabs `api` and `web`.
---@param repo string
---@return table
function M.world(repo)
    local claude = {
        name = 'claude.exe',
        path = '/Users/me/.local/share/claude/versions/2.1.330',
        invoked_path = '/Users/me/.local/bin/claude',
        argv0 = 'claude',
    }

    return {
        window_ls = {
            revision = 12,
            session_id = M.SESSION,
            label = 'work',
            active_window_id = 'window:01a1f658-7c1d-7a68-ab98-20d5c8f61312',
            windows = {
                window('window:01a1f658-7c1d-7a68-ab98-20d5c8f61312', 'api', {
                    block(M.OWN, 'shell'),
                    block(M.CLAUDE, 'shell'),
                    block(M.CODEX, 'shell'),
                }),
                window('window:01a1f658-99dd-721b-9487-4b57b2db0f40', 'web', {
                    block(M.BLOCKED, 'shell'),
                    block(M.SHELL, 'shell'),
                    block(M.PI, 'notes'),
                    block(M.BROWSER, 'page', 'com.superlogical.browser'),
                }),
            },
        },
        blocks = {
            [M.OWN] = {
                process = process(
                    90001,
                    { name = 'nvim', argv0 = 'nvim', cwd = repo }
                ),
                program_status = { records = {} },
                title = { title = 'nvim' },
            },
            [M.CLAUDE] = {
                process = process(
                    M.CLAUDE_PID,
                    vim.tbl_extend('force', claude, { cwd = repo })
                ),
                program_status = status(M.CLAUDE_PID, {
                    {
                        state = 'idle',
                        app = 'claude-code',
                        effective_app = 'claude-code',
                    },
                }),
                title = title('✳ Fix login redirect', M.CLAUDE_PID),
            },
            [M.CODEX] = {
                process = process(94920, {
                    name = 'codex',
                    argv0 = 'codex',
                    invoked_path = '/opt/homebrew/bin/codex',
                    cwd = '/Users/me/work/elsewhere',
                }),
                program_status = status(94920, {
                    { state = 'working', app = 'codex' },
                }),
                title = title('codex', 94920),
            },
            [M.BLOCKED] = {
                process = process(
                    94912,
                    vim.tbl_extend('force', claude, { cwd = repo .. '/src' })
                ),
                program_status = status(94912, {
                    { state = 'idle', app = 'claude-code' },
                    {
                        id = 'x',
                        state = 'blocked',
                        kind = 'permission',
                        app = 'claude-code',
                    },
                }),
                title = title('⠐ Migrate styles', 94912),
            },
            [M.PI] = {
                process = process(94930, {
                    name = 'node',
                    argv0 = 'node',
                    script = '/Users/me/.npm/bin/pi-cli.js',
                    cwd = '/Users/me/notes',
                }),
                program_status = status(94930, {
                    { state = 'idle', app = 'pi' },
                }),
                title = title('π - notes', 94930),
            },
            [M.SHELL] = {
                process = process(
                    94666,
                    { name = 'zsh', argv0 = '-zsh', cwd = repo }
                ),
                program_status = { records = {} },
                title = { title = 'zsh' },
            },
        },
    }
end

--- Replace `iter.rex.cli` in `child` with the fake, answering from
--- `world`, and put Neovim in the Rex pane `M.OWN`. Calls land in
--- `_G.rex_calls` as `{ args, stdin }`. `world.fail` names calls that fail:
--- `version`, `clear`, `paste`, `enter`.
---@param child table MiniTest child Neovim
---@param world table
function M.install(child, world)
    child.lua(
        [=[
        local world = ...
        vim.env.REX_BLOCK = world.own
        _G.rex_calls = {}
        _G.rex_world = world

        local function answer(args, stdin)
            table.insert(_G.rex_calls, { args = args, stdin = stdin })

            local w = _G.rex_world
            local fail = w.fail or {}
            local function reply(value)
                return { code = 0, stdout = vim.json.encode(value), stderr = '' }
            end
            local function failed(code, err)
                return { code = code, stdout = '', stderr = err or '' }
            end

            if args[1] == 'version' then
                return fail.version and failed(127) or reply({ version = '0.1.0' })
            elseif args[1] == 'window' and args[2] == 'ls' then
                return reply(w.window_ls)
            elseif args[1] == 'do' then
                local method = args[2]:match('^com%.superlogical%.terminal%.(.+)$')
                local block = w.blocks[args[4]]
                local value = block and method and block[method]

                return value and reply(value) or failed(3, 'no such block')
            elseif args[1] == 'api' then
                return fail.paste and failed(1, 'Error: paste refused') or reply({})
            elseif args[1] == 'send-key' then
                local key = args[4] == 'enter' and 'enter' or 'clear'

                return fail[key] and failed(1, 'Error: boom') or reply({})
            elseif args[1] == 'focus' then
                return reply({})
            end

            return failed(2, 'unknown command')
        end

        package.loaded['iter.rex.cli'] = {
            run = function(args, stdin)
                return answer(args, stdin)
            end,
            run_all = function(calls)
                return vim.tbl_map(function(args)
                    return answer(args)
                end, calls)
            end,
        }
    ]=],
        { vim.tbl_extend('force', { own = M.OWN }, world) }
    )
end

--- The calls the fake recorded, each as its args joined by spaces.
---@param child table MiniTest child Neovim
---@return string[]
function M.calls(child)
    return child.lua_get(
        [[vim.tbl_map(function(call) return table.concat(call.args, ' ') end, _G.rex_calls)]]
    )
end

--- The pastes the fake received, decoded.
---@param child table MiniTest child Neovim
---@return table[]
function M.pastes(child)
    return child.lua_get([[(function()
        local out = {}
        for _, call in ipairs(_G.rex_calls) do
            if call.args[1] == 'api' then
                table.insert(out, vim.json.decode(call.stdin))
            end
        end
        return out
    end)()]])
end

return M
