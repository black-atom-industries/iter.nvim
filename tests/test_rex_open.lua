-- A review opened for an agent from outside: `iter.rex.open`, which the
-- launcher of iter's Rex module calls in a Neovim it reuses, and the
-- warning about an outdated module.

local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')
local L = dofile('tests/helpers_rex_launch.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
local host = MiniTest.new_child_neovim()
---@type string
local repo

local R = H.R

local OTHER = 'block:01a1f658-9a0c-787b-86a3-99ceb5eda7cc'

---@param target table
---@return string
local function open(target)
    return child.lua_get([[require('iter.rex').open(...)]], { target })
end

local function wait_review()
    helpers.wait_until(
        child,
        R
            .. [[ ~= nil and ]]
            .. R
            .. [[.panel ~= nil and ]]
            .. R
            .. [[.view:is_shown()]]
    )
end

---@return string[]
local function notes()
    return child.lua_get(
        [[vim.tbl_map(function(note) return note[1] end, _G.notes)]]
    )
end

local T = new_set({
    hooks = {
        pre_case = function()
            repo = helpers.create_repo({ ['a.lua'] = { 'one', 'two' } })
            helpers.write_file(
                vim.fs.joinpath(repo, 'a.lua'),
                { 'one', 'two new' }
            )
            helpers.start_child(child, repo)
            child.lua([[
                _G.notes = {}
                vim.notify = function(msg, level)
                    table.insert(_G.notes, { msg, level })
                end
            ]])
        end,
        post_case = function()
            child.stop()
            host.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['open()'] = new_set()

T['open()']['answers ok at once and opens a review aimed at the agent'] = function()
    eq(
        child.lua(
            [[
        local answer = require('iter.rex').open({ block = ..., pid = 42, module = '1' })
        return { answer, require('iter').current_review == nil }
    ]],
            { L.AGENT }
        ),
        { 'ok', true }
    )

    wait_review()

    eq(child.lua_get(R .. [[.rex_target]]), {
        block = L.AGENT,
        pid = 42,
        owned = false,
        module = '1',
    })
    eq(child.lua_get([[#vim.api.nvim_list_tabpages()]]), 2)
end

T['open()']['opens the staged changes'] = function()
    helpers.git(repo, { 'add', 'a.lua' })

    eq(open({ block = L.AGENT, pid = 42, staged = true }), 'ok')
    wait_review()

    eq(child.lua_get(R .. '.only'), 'staged')
end

T['open()']['is busy while the open review is aimed at another agent'] = function()
    child.lua(
        [[require('iter.rex').target({ block = ..., pid = 7 })]],
        { OTHER }
    )
    H.open(child)

    eq(open({ block = L.AGENT, pid = 42 }), 'busy')

    child.lua([[vim.wait(50)]])

    eq(child.lua_get(R .. [[.rex_target.block]]), OTHER)
    eq(child.lua_get(R .. [[.rex_target.pid]]), 7)
end

T['open()']['aims an open review without a target at the agent'] = function()
    H.open(child)

    eq(open({ block = L.AGENT, pid = 42 }), 'ok')

    helpers.wait_until(child, R .. [[.rex_target ~= nil]])

    eq(child.lua_get(R .. [[.rex_target]]), {
        block = L.AGENT,
        pid = 42,
        owned = false,
    })
    eq(child.lua_get([[#vim.api.nvim_list_tabpages()]]), 2)
end

T['open()']['takes the same agent again with its new process'] = function()
    child.lua(
        [[require('iter.rex').target({ block = ..., pid = 7 })]],
        { L.AGENT }
    )
    H.open(child)

    eq(open({ block = L.AGENT, pid = 42 }), 'ok')

    helpers.wait_until(child, R .. [[.rex_target.pid == 42]])

    eq(child.lua_get(R .. [[.rex_target.block]]), L.AGENT)
end

T['open()']['leaves no target behind when no review opens'] = function()
    eq(open({ block = L.AGENT, pid = 42, base = 'no-such-ref' }), 'ok')

    helpers.wait_until(child, [[#_G.notes > 0]])

    eq(child.lua_get([[require('iter').current_review]]), vim.NIL)
    eq(child.lua_get([[require('iter.rex').take()]]), vim.NIL)

    H.open(child)

    eq(child.lua_get(R .. [[.rex_target]]), vim.NIL)
end

T['open()']['keeps a Neovim started for a review owned'] = function()
    child.lua(
        [[
        vim.env.ITER_REX_TARGET = ...
        vim.env.ITER_REX_PID = '42'
        vim.env.ITER_REX_OWNED = '1'
    ]],
        { L.AGENT }
    )
    H.open(child)

    eq(child.lua_get(R .. [[.rex_target.owned]]), true)

    -- `q` closes the review; the Neovim stays, and the next call reopens it.
    child.lua(R .. [[:close()]])

    eq(open({ block = L.AGENT, pid = 43 }), 'ok')
    wait_review()

    eq(child.lua_get(R .. [[.rex_target]]), {
        block = L.AGENT,
        pid = 43,
        owned = true,
    })

    -- An open review without a target takes it owned too.
    child.lua(R .. [[:close()]])
    H.open(child)

    eq(child.lua_get(R .. [[.rex_target]]), vim.NIL)
    eq(open({ block = L.AGENT, pid = 44 }), 'ok')
    helpers.wait_until(child, R .. [[.rex_target ~= nil]])

    eq(child.lua_get(R .. [[.rex_target.owned]]), true)
end

T['open()']['a Neovim the user started stays unowned'] = function()
    eq(open({ block = L.AGENT, pid = 42 }), 'ok')
    wait_review()

    eq(child.lua_get(R .. [[.rex_target.owned]]), false)
end

T['open()']['without a block opens a review without a target'] = function()
    eq(open({}), 'ok')
    wait_review()

    eq(child.lua_get(R .. [[.rex_target]]), vim.NIL)
end

T['open()']['without a block is busy while a review is aimed at an agent'] = function()
    child.lua(
        [[require('iter.rex').target({ block = ..., pid = 7 })]],
        { OTHER }
    )
    H.open(child)

    eq(open({}), 'busy')
end

T['open()']['rejects a block that is no string'] = function()
    eq(
        child.lua_get([[pcall(require('iter.rex').open, { block = 42 })]]),
        false
    )
end

T['the launcher'] = new_set()

T['the launcher']['reaches a Neovim through nvim --server, and the review opens there'] = function()
    helpers.start_child(host, repo, { lines = 24, columns = 100 })

    local socket = host.lua_get('vim.v.servername')
    local world = L.world(repo, repo)

    world.real_remote = true
    world.sockets['81001'] = socket
    world.sockets['82001'] = nil
    L.install(child, world)

    eq(L.launch(child, L.argv({ '--base', 'main' })), {
        code = 0,
        stdout = '',
        stderr = '',
    })

    helpers.wait_until(
        host,
        R
            .. [[ ~= nil and ]]
            .. R
            .. [[.panel ~= nil and ]]
            .. R
            .. [[.view:is_shown()]]
    )

    eq(host.lua_get(R .. [[.rex_target]]), {
        block = L.AGENT,
        pid = L.AGENT_PID,
        owned = false,
        module = L.MODULE,
    })
    eq(host.lua_get([[#vim.api.nvim_list_tabpages()]]), 2)
    eq(
        host.lua_get(
            [[vim.bo[vim.api.nvim_win_get_buf(]]
                .. H.LIST_WIN
                .. [[)].filetype]]
        ) ~= '',
        true
    )
    eq(
        L.calls(child, 'rex')[#L.calls(child, 'rex')],
        'focus ' .. L.NVIM_WEB .. ' -s ' .. L.SESSION
    )
end

T['outdated module'] = new_set()

T['outdated module']['warns once, when a review opens for it'] = function()
    local version = require('iter.rex.install').version()

    child.lua(
        [[
        vim.env.ITER_REX_TARGET = ...
        vim.env.ITER_REX_PID = '42'
        vim.env.ITER_REX_MODULE = '0'
    ]],
        { L.AGENT }
    )

    eq(notes(), {})

    H.open(child)

    eq(notes(), {
        string.format(
            '[iter] The Rex module is outdated (version 0, iter writes %d): run :Iter rex install, then rex config reload',
            version
        ),
    })

    child.lua(R .. [[:close()]])
    eq(open({ block = L.AGENT, pid = 42, module = '0' }), 'ok')
    wait_review()

    eq(#notes(), 1)
end

T['outdated module']['warns once too when an open review takes the agent'] = function()
    H.open(child)

    eq(open({ block = L.AGENT, pid = 42, module = '0' }), 'ok')
    helpers.wait_until(child, R .. [[.rex_target ~= nil]])

    eq(#notes(), 1)
    eq(vim.startswith(notes()[1], '[iter] The Rex module is outdated'), true)

    eq(open({ block = L.AGENT, pid = 43, module = '0' }), 'ok')
    helpers.wait_until(child, R .. [[.rex_target.pid == 43]])

    eq(#notes(), 1)
end

T['outdated module']['a current module opens without a warning'] = function()
    local version = require('iter.rex.install').version()

    eq(open({ block = L.AGENT, pid = 42, module = tostring(version) }), 'ok')
    wait_review()

    eq(notes(), {})
end

return T
