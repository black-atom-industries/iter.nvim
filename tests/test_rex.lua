-- iter.rex and iter.rex.hand_back against the fake Rex of
-- tests/helpers_rex.lua, in a child Neovim per case.

local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')
local X = dofile('tests/helpers_rex.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo

local R = H.R

local function start()
    repo = helpers.create_repo({
        ['a.lua'] = { 'one', 'two', 'three' },
        ['b.txt'] = { 'b' },
    })
    helpers.write_file(
        vim.fs.joinpath(repo, 'a.lua'),
        { 'one', 'two new', 'three' }
    )
    helpers.start_child(child, repo)
    child.lua([[
        _G.notes = {}
        vim.notify = function(msg, level)
            table.insert(_G.notes, { msg, level })
        end
        _G.echoes = {}
        local echo = vim.api.nvim_echo
        vim.api.nvim_echo = function(chunks, ...)
            table.insert(_G.echoes, chunks[1][1])
            return echo(chunks, ...)
        end
    ]])
end

---@param world? table
local function start_in_rex(world)
    start()
    X.install(child, world or X.world(repo))
end

local function seed()
    child.lua([[
        local store = require('iter.store')
        local root = vim.fn.getcwd()
        assert(store.put_annotation(root, {
            scope = 'line',
            body = 'Why this?',
            anchor = {
                path = 'a.lua', side = 'new', start_line = 2, end_line = 2,
                lines = { 'two new' },
            },
        }))
        assert(store.put_annotation(root, {
            scope = 'review',
            body = 'Overall fine',
            anchor = { side = 'new' },
        }))
    ]])
end

---@return string[]
local function notes()
    return vim.tbl_map(function(note)
        return note[1]
    end, child.lua_get('_G.notes'))
end

---@return integer
local function stored_count()
    return child.lua_get(
        [[#require('iter.store').load(vim.fn.getcwd()).annotations]]
    )
end

local function open_review()
    H.open(child)
    helpers.wait_until(child, R .. [[.view:is_shown()]])
end

--- Aim the next review at `block` with `pid`.
---@param block string
---@param pid? integer
---@param owned? boolean
local function aim(block, pid, owned)
    child.lua(
        [[require('iter.rex').target({ block = ..., pid = select(2, ...), owned = select(3, ...) })]],
        { block, pid, owned == true }
    )
end

--- What `hand_back` gives now for the open review.
---@return string
local function hand_back_text()
    return child.lua_get([[require('iter.export').stored_hand_back({
            root = vim.fn.getcwd(),
            config = require('iter').config,
            order = { 'a.lua', 'b.txt' },
            reviewed = require('iter.reviewed').summary(]] .. R .. [[.reviewed),
        }).text]])
end

local T = new_set({
    hooks = {
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['inside()'] = new_set()

T['inside()']['is false without the pane variables, and asks no rex'] = function()
    start()
    X.install(child, X.world(repo))
    child.lua([[vim.env.REX_BLOCK = nil]])

    eq(child.lua_get([[require('iter.rex').inside()]]), false)
    eq(X.calls(child), {})
end

T['inside()']['is true when rex runs, asked once'] = function()
    start_in_rex()

    eq(child.lua_get([[require('iter.rex').inside()]]), true)
    eq(child.lua_get([[require('iter.rex').inside()]]), true)
    eq(X.calls(child), { 'version' })
end

T['inside()']['is false when rex does not run'] = function()
    local world = X.world('/nowhere')

    world.fail = { version = true }
    start_in_rex(world)

    eq(child.lua_get([[require('iter.rex').inside()]]), false)
end

T['target'] = new_set()

T['target']['is read from the environment once'] = function()
    start()
    child.lua([[
        vim.env.ITER_REX_TARGET = 'block:abc'
        vim.env.ITER_REX_PID = '42'
        vim.env.ITER_REX_OWNED = '1'
        vim.env.ITER_REX_MODULE = '3'
    ]])

    eq(child.lua_get([[require('iter.rex').take()]]), {
        block = 'block:abc',
        pid = 42,
        owned = true,
        module = '3',
    })
    eq(child.lua_get([[require('iter.rex').take()]]), vim.NIL)
    eq(child.lua_get([[vim.env.ITER_REX_TARGET]]), vim.NIL)
    eq(child.lua_get([[vim.env.ITER_REX_OWNED]]), vim.NIL)
end

T['target']['set by target() waits for the next review'] = function()
    start()
    child.lua([[require('iter.rex').target({ block = 'block:abc', pid = 7 })]])

    eq(child.lua_get([[require('iter.rex').take()]]), {
        block = 'block:abc',
        pid = 7,
        owned = false,
    })
end

T['target']['belongs to the review and clears when it closes'] = function()
    start()
    aim(X.CLAUDE, X.CLAUDE_PID)
    open_review()

    eq(child.lua_get(R .. [[.rex_target.block]]), X.CLAUDE)

    child.lua(R .. [[:close()]])
    open_review()

    eq(child.lua_get(R .. [[.rex_target]]), vim.NIL)
end

T['agents()'] = new_set()

T['agents()']['lists the agents of the session in the picker order'] = function()
    start_in_rex()

    local agents = child.lua_get([[vim.tbl_map(function(a)
            return { a.label, a.state, a.place, a.here, a.pid }
        end, require('iter.rex').agents(vim.fn.getcwd()))]])

    eq(agents, {
        {
            'claude · Fix login redirect',
            'idle',
            'work › api · 9ba798',
            true,
            X.CLAUDE_PID,
        },
        { 'codex', 'working', 'work › api · 31496a', true, 94920 },
        {
            'claude · Migrate styles',
            'blocked',
            'work › web · 63239c',
            false,
            94912,
        },
        { 'pi · notes', 'idle', 'work › web · eda7cc', false, 94930 },
    })
end

T['agents()']['only reads, scoped to the session, and never its own block'] = function()
    start_in_rex()
    child.lua([[require('iter.rex').agents(vim.fn.getcwd())]])

    local calls = X.calls(child)
    local verbs = {}

    for _, call in ipairs(calls) do
        local verb = call:match('^(%S+ %S+)')

        verbs[verb] = true
        eq(call:find(' %-s ' .. vim.pesc(X.OWN), 1) ~= nil, true)
        eq(call:find('-b ' .. X.OWN, 1, true), nil)
    end

    eq(verbs, {
        ['window ls'] = true,
        ['do com.superlogical.terminal.process'] = true,
        ['do com.superlogical.terminal.program_status'] = true,
        ['do com.superlogical.terminal.title'] = true,
    })
    eq(#vim.tbl_filter(function(call)
        return call:find('.title', 1, true) ~= nil
    end, calls), 4)
end

T['agents()']['is empty when Rex cannot be read'] = function()
    start_in_rex({ window_ls = vim.NIL, blocks = {} })

    eq(child.lua_get([[require('iter.rex').agents(vim.fn.getcwd())]]), {})
end

T['send()'] = new_set()

T['send()']['pastes the text, then presses Enter'] = function()
    start_in_rex()

    eq(
        child.lua_get(
            [[require('iter.rex').send(...)]],
            { X.CLAUDE, X.CLAUDE_PID, 'Looks good' }
        ),
        { sent = true, label = 'claude · Fix login redirect' }
    )
    eq(X.pastes(child), {
        {
            block_id = X.CLAUDE,
            event = { type = 'paste', payload = { text = 'Looks good' } },
        },
    })

    local calls = X.calls(child)

    eq(calls[#calls - 1], 'api call block.event - -s ' .. X.OWN)
    eq(calls[#calls], 'send-key -b ' .. X.CLAUDE .. ' enter -s ' .. X.OWN)
end

T['send()']['empties the input before the paste'] = function()
    start_in_rex()
    child.lua(
        [[require('iter.rex').send(...)]],
        { X.CLAUDE, X.CLAUDE_PID, 'Looks good' }
    )

    local calls = X.calls(child)
    local clear = calls[#calls - 2]
    local keys = clear:match(
        '^send%-key %-b '
            .. vim.pesc(X.CLAUDE)
            .. ' (.+) %-s '
            .. vim.pesc(X.OWN)
            .. '$'
    )
    local order = {}

    for key in keys:gmatch('%S+') do
        if order[#order] ~= key then
            table.insert(order, key)
        end
    end

    eq(order, { 'down', 'end', 'ctrl+u', 'delete' })
end

T['send()']['pastes nothing when the input could not be emptied'] = function()
    local world = X.world('/nowhere')

    world.fail = { clear = true }
    start_in_rex(world)

    eq(
        child.lua_get(
            [[require('iter.rex').send(...)]],
            { X.CLAUDE, X.CLAUDE_PID, 'text' }
        ),
        {
            sent = false,
            label = 'claude · Fix login redirect',
            reason = 'Rex did not take the keys that empty the input: Error: boom',
        }
    )
    eq(X.pastes(child), {})
end

---@param block string
---@param pid? integer
---@return table
local function refused(block, pid)
    local result = child.lua_get(
        [[require('iter.rex').send(..., select(2, ...) or nil, 'text')]],
        { block, pid or false }
    )

    eq(X.pastes(child), {})
    eq(
        vim.iter(X.calls(child)):any(function(call)
            return vim.startswith(call, 'send-key')
        end),
        false
    )
    eq(result.sent, false)

    return result.reason
end

T['send()']['refuses an agent at a permission prompt'] = function()
    start_in_rex()

    eq(
        refused(X.BLOCKED, 94912),
        'claude · Migrate styles in 63239c is waiting for a permission answer'
    )
end

T['send()']['refuses when another program runs in the block now'] = function()
    start_in_rex()

    eq(refused(X.CLAUDE, 1234), 'the agent no longer runs in 9ba798')
    eq(refused(X.SHELL, 94666), 'the agent no longer runs in 7d7f85')
end

T['send()']['marks a refusal gone when the agent is no longer there'] = function()
    start_in_rex()

    ---@param block string
    ---@param pid? integer
    ---@return table
    local function send(block, pid)
        return child.lua_get(
            [[require('iter.rex').send(..., select(2, ...) or nil, 'text')]],
            { block, pid or false }
        )
    end

    eq(send(X.CLAUDE, 1234).gone, true)
    eq(send(X.SHELL, 94666).gone, true)
    eq(send(X.CLAUDE).gone, true)
    eq(send(X.BLOCKED, 94912).gone, nil)
    eq(send(X.CLAUDE, X.CLAUDE_PID).gone, nil)

    child.lua([[vim.env.REX_BLOCK = nil; vim.env.REX_SESSION = nil]])
    eq(send(X.CLAUDE, X.CLAUDE_PID).gone, nil)
end

T['send()']['sends to an agent that reported no state'] = function()
    local world = X.world('/nowhere')

    world.blocks[X.CLAUDE].program_status = { records = {} }
    start_in_rex(world)

    eq(
        child.lua_get(
            [[require('iter.rex').send(...)]],
            { X.CLAUDE, X.CLAUDE_PID, 'Looks good' }
        ),
        { sent = true, label = 'claude · Fix login redirect' }
    )
end

T['send()']['refuses without a recorded process'] = function()
    start_in_rex()

    eq(refused(X.CLAUDE), 'no agent process was recorded for 9ba798')
end

T['send()']['counts a failed Enter as sent and shows the agent'] = function()
    local world = X.world('/nowhere')

    world.fail = { enter = true }
    start_in_rex(world)

    eq(
        child.lua_get(
            [[require('iter.rex').send(...)]],
            { X.CLAUDE, X.CLAUDE_PID, 'text' }
        ),
        {
            sent = true,
            label = 'claude · Fix login redirect',
            notice = 'Enter did not reach it; press Enter in its pane',
        }
    )

    local calls = X.calls(child)

    eq(calls[#calls], 'focus ' .. X.CLAUDE .. ' -s ' .. X.OWN)
end

T['hand back'] = new_set()

T['hand back']['sends the feedback to the target and asks to clear'] = function()
    start_in_rex()
    seed()
    aim(X.CLAUDE, X.CLAUDE_PID)
    open_review()

    local text = hand_back_text()

    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 2]])

    eq(child.lua_get('_G.echoes'), {
        'Sent feedback to claude · Fix login redirect',
        'Clear the 2 sent annotations? [y/N]',
    })
    eq(X.pastes(child)[1].event.payload.text, text)
    eq(X.pastes(child)[1].block_id, X.CLAUDE)

    child.type_keys('y')
    helpers.wait_until(child, [[vim.fn.mode() == 'n']])

    eq(stored_count(), 0)
    eq(child.lua_get(R .. [[:is_open()]]), true)
    eq(child.fn.getreg('"'), '')
end

T['hand back']['sends the feedback and clears it with clear always'] = function()
    start_in_rex()
    child.lua([[require('iter').setup({ export = { clear = 'always' } })]])
    seed()
    aim(X.CLAUDE, X.CLAUDE_PID)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(child.lua_get('_G.echoes'), {
        'Sent feedback to claude · Fix login redirect and cleared the 2 annotations',
    })
    eq(stored_count(), 0)
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['hand back']['sends the feedback and keeps it with clear never'] = function()
    start_in_rex()
    child.lua([[require('iter').setup({ export = { clear = 'never' } })]])
    seed()
    aim(X.CLAUDE, X.CLAUDE_PID)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(child.lua_get('_G.echoes'), {
        'Sent feedback to claude · Fix login redirect',
    })
    eq(stored_count(), 2)
end

--- Start in Rex with this Neovim in a popup over the tab `api`.
local function start_in_popup()
    local world = X.world(repo)
    local api_tab = world.window_ls.windows[1]

    api_tab.layers[1].blocks = vim.tbl_filter(function(b)
        return b.block_id ~= X.OWN
    end, api_tab.layers[1].blocks)
    table.insert(api_tab.layers, {
        layer_id = 'layer:own-popup',
        kind = 'floating',
        blocks = {
            { block_id = X.OWN, creator_name = 'com.superlogical.terminal' },
        },
    })
    start_in_rex(world)
end

---@return table[] the layer states this Neovim asked Rex for
local function layer_states()
    return child.lua_get([[vim.iter(_G.rex_calls)
        :filter(function(call) return call.args[3] == 'session.set_layer_state' end)
        :map(function(call) return vim.json.decode(call.stdin) end)
        :totable()]])
end

T['hand back']['hides its popup after the feedback'] = function()
    start_in_popup()
    child.lua([[require('iter').setup({ export = { clear = 'never' } })]])
    seed()
    aim(X.CLAUDE, X.CLAUDE_PID)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(
        layer_states(),
        { { layer_id = 'layer:own-popup', state = 'minimized' } }
    )
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['hand back']['hides nothing outside a popup'] = function()
    start_in_rex()
    child.lua([[require('iter').setup({ export = { clear = 'never' } })]])
    seed()
    aim(X.CLAUDE, X.CLAUDE_PID)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(layer_states(), {})
end

T['hand back']['keeps its popup when the hand back was copied instead'] = function()
    start_in_popup()
    aim(X.BLOCKED, 94912)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.notes == 1]])

    eq(layer_states(), {})
end

T['hand back']['sends the approval, shows the agent and closes the review'] = function()
    start_in_rex()
    aim(X.CLAUDE, X.CLAUDE_PID)
    open_review()

    local text = hand_back_text()

    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(child.lua_get('_G.echoes'), {
        'Sent the approval to claude · Fix login redirect',
    })
    eq(X.pastes(child)[1].event.payload.text, text)
    eq(vim.startswith(text, '## iter.nvim review: approved\n'), true)

    local calls = X.calls(child)

    eq(calls[#calls], 'focus ' .. X.CLAUDE .. ' -s ' .. X.OWN)
    eq(child.lua_get([[require('iter').current_review]]), vim.NIL)
    eq(child.lua_get([[#vim.api.nvim_list_tabpages()]]), 1)
    eq(child.is_running(), true)
end

T['hand back']['quits a Neovim opened for the review after the approval'] = function()
    start_in_rex()
    aim(X.CLAUDE, X.CLAUDE_PID, true)
    open_review()
    -- Without waiting for an answer: the child quits.
    child.lua_notify(R .. [[:hand_back()]])

    -- The exit code, or -1 while the child still runs.
    eq(vim.fn.jobwait({ child.job.id }, 5000)[1], 0)
end

T['hand back']['quits a Neovim opened for a review without a target after the approval'] = function()
    start_in_rex()
    child.lua([[vim.env.ITER_REX_OWNED = '1']])
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[vim.bo.filetype == 'iterpicker']])
    child.api_notify.nvim_input('<CR>')

    eq(vim.fn.jobwait({ child.job.id }, 5000)[1], 0)
end

T['hand back']['keeps an owned Neovim with unsaved changes open'] = function()
    start_in_rex()
    child.cmd('enew')
    child.api.nvim_buf_set_lines(0, 0, -1, false, { 'draft' })
    aim(X.CLAUDE, X.CLAUDE_PID, true)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 2]])

    local echoes = child.lua_get('_G.echoes')

    eq(echoes[1], 'Sent the approval to claude · Fix login redirect')
    eq(echoes[2], 'E37: No write since last change')
    eq(vim.fn.jobwait({ child.job.id }, 0)[1], -1)
    eq(child.lua_get([[require('iter').current_review]]), vim.NIL)
end

T['hand back']['copies instead when the agent waits, and says why'] = function()
    start_in_rex()
    seed()
    aim(X.BLOCKED, 94912)
    open_review()

    local text = hand_back_text()

    child.type_keys('H')
    helpers.wait_until(child, [[#_G.notes == 1]])

    eq(notes(), {
        '[iter] Copied the feedback instead: claude · Migrate styles in 63239c is waiting for a permission answer',
    })
    eq(child.fn.getreg('"'), text .. '\n')
    eq(X.pastes(child), {})
    eq(stored_count(), 2)
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['hand back']['never sends a targeted review elsewhere without asking'] = function()
    start_in_rex()
    aim(X.CLAUDE, 1234)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[vim.bo.filetype == 'iterpicker']])

    eq(notes(), {})
    eq(X.pastes(child), {})
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['hand back']['copies when the target is gone and the session holds no other agent'] = function()
    local world = X.world('/nowhere')

    world.blocks[X.CLAUDE].process = world.blocks[X.SHELL].process
    world.blocks[X.CLAUDE].program_status = { records = {} }
    world.window_ls.windows = { world.window_ls.windows[1] }
    world.window_ls.windows[1].layers[1].blocks = {
        world.window_ls.windows[1].layers[1].blocks[1],
        world.window_ls.windows[1].layers[1].blocks[2],
    }
    start_in_rex(world)
    aim(X.CLAUDE, X.CLAUDE_PID)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.notes == 1]])

    eq(notes(), {
        '[iter] Copied the approval instead: the agent no longer runs in 9ba798',
    })
    eq(X.pastes(child), {})
    eq(child.lua_get([[vim.bo.filetype]]) ~= 'iterpicker', true)
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['hand back']['copies when the session holds no agent'] = function()
    local world = X.world('/nowhere')

    world.window_ls.windows = { world.window_ls.windows[1] }
    world.window_ls.windows[1].layers[1].blocks = {
        world.window_ls.windows[1].layers[1].blocks[1],
    }
    start_in_rex(world)
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(child.lua_get('_G.echoes'), { 'Copied the approval' })
    eq(X.pastes(child), {})
end

return T
