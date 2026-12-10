-- The agent picker `H` opens in Rex without a target, or with one whose
-- agent no longer runs in its pane, driven in a child
-- Neovim against the fake Rex of tests/helpers_rex.lua.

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
    })
    helpers.write_file(
        vim.fs.joinpath(repo, 'a.lua'),
        { 'one', 'two new', 'three' }
    )
    helpers.start_child(child, repo, { lines = 24, columns = 110 })
    helpers.hide_tree_counts(child)
    child.lua([[
        _G.echoes = {}
        local echo = vim.api.nvim_echo
        vim.api.nvim_echo = function(chunks, ...)
            table.insert(_G.echoes, chunks[1][1])
            return echo(chunks, ...)
        end
    ]])
    X.install(child, X.world(repo))
    H.open(child)
    helpers.wait_until(child, R .. [[.view:is_shown()]])
end

local function open_picker()
    child.type_keys('H')
    helpers.wait_until(child, [[vim.bo.filetype == 'iterpicker']])
end

---@return string[]
local function picker_lines()
    return vim.tbl_map(
        vim.trim,
        child.lua_get([[vim.api.nvim_buf_get_lines(0, 0, -1, false)]])
    )
end

---@return integer
local function cursor_row()
    return child.lua_get([[vim.api.nvim_win_get_cursor(0)[1] ]])
end

local T = new_set({
    hooks = {
        pre_case = start,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['lists copy first, then the agents, the first one under the cursor'] = function()
    open_picker()

    local lines = picker_lines()

    eq(lines[1], 'Copy to clipboard')
    eq(
        vim.tbl_map(function(line)
            return line:match('^(.-)%s%s')
        end, vim.list_slice(lines, 2)),
        {
            'claude · Fix login redirect',
            'codex',
            'claude · Migrate styles',
            'pi · notes',
        }
    )
    eq(lines[2]:match('%s(%S+)%s+idle%s+work › api · 9ba798$'), '.')
    eq(lines[4]:find('./src', 1, true) ~= nil, true)
    eq(cursor_row(), 2)
    helpers.expect_screenshot(child, 'rex-picker')
end

T['sends to the agent picked and names it'] = function()
    open_picker()
    child.type_keys('<CR>')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(child.lua_get('_G.echoes'), {
        'Sent the approval to claude · Fix login redirect',
    })
    eq(X.pastes(child)[1].block_id, X.CLAUDE)
    eq(child.lua_get([[require('iter').current_review]]), vim.NIL)
end

T['preselects the agent picked last'] = function()
    child.lua([[
        assert(require('iter.store').put_annotation(vim.fn.getcwd(), {
            scope = 'review',
            body = 'Overall fine',
            anchor = { side = 'new' },
        }))
    ]])
    child.lua(R .. [[:refresh_annotations()]])
    open_picker()
    child.type_keys('j')
    child.type_keys('<CR>')
    helpers.wait_until(child, [[#_G.echoes == 2]])

    eq(child.lua_get('_G.echoes'), {
        'Sent feedback to codex',
        'Clear the sent annotation? [y/N]',
    })
    -- The question follows the message without a hit-enter prompt, and the
    -- message comes back once it is answered.
    eq(child.lua_get([[vim.api.nvim_get_mode().mode]]), 'n')

    child.type_keys('n')
    helpers.wait_until(child, [[#_G.echoes == 3]])

    eq(child.lua_get('_G.echoes[3]'), 'Sent feedback to codex')
    helpers.expect_screenshot(child, 'rex-sent-feedback')
    H.focus_list(child)
    open_picker()

    eq(cursor_row(), 3)
    eq(X.pastes(child)[1].block_id, X.CODEX)
end

T['copies from the first row'] = function()
    open_picker()
    child.type_keys('k')
    child.type_keys('<CR>')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(child.lua_get('_G.echoes'), { 'Copied the approval' })
    eq(
        vim.startswith(child.fn.getreg('"'), '## iter.nvim review: approved\n'),
        true
    )
    eq(X.pastes(child), {})
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

--- Aim the open review at Claude's block with a process that no longer
--- runs there.
---@param owned? boolean
local function aim_at_gone_agent(owned)
    child.lua(
        R
            .. [[.rex_target = { block = ..., pid = 1234, owned = select(2, ...) }]],
        { X.CLAUDE, owned == true }
    )
end

T['a target whose agent is gone opens the picker'] = function()
    aim_at_gone_agent()
    open_picker()

    eq(picker_lines()[1], 'Copy to clipboard')
    eq(#picker_lines(), 5)
    eq(X.pastes(child), {})

    child.type_keys('j')
    child.type_keys('<CR>')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(child.lua_get('_G.echoes'), { 'Sent the approval to codex' })
    eq(X.pastes(child)[1].block_id, X.CODEX)
end

T['a target whose agent is gone hands its ownership to the agent picked'] = function()
    aim_at_gone_agent(true)
    open_picker()
    child.api_notify.nvim_input('<CR>')

    eq(vim.fn.jobwait({ child.job.id }, 5000)[1], 0)
end

T['a target whose agent is gone copies from the first row'] = function()
    aim_at_gone_agent()
    open_picker()
    child.type_keys('k')
    child.type_keys('<CR>')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    eq(child.lua_get('_G.echoes'), { 'Copied the approval' })
    eq(X.pastes(child), {})
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['closes without picking'] = function()
    open_picker()
    child.type_keys('q')

    eq(child.lua_get([[vim.bo.filetype]]) ~= 'iterpicker', true)
    eq(child.lua_get('_G.echoes'), {})
    eq(X.pastes(child), {})
end

return T
