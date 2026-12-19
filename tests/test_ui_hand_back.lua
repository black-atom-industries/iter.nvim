local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')
local X = dofile('tests/helpers_rex.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo

local R = H.R
local S = [[require('iter.ui.sidebar').of(require('iter').current_review.tab)]]

local function seed()
    child.lua([[
        local store = require('iter.store')
        local root = vim.fn.getcwd()
        assert(store.put_annotation(root, {
            scope = 'line',
            body = 'Why this?',
            anchor = {
                path = 'a.txt', side = 'new', start_line = 2, end_line = 2,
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

---@param columns integer
---@param lines? integer default 20
local function start(columns, lines)
    repo = helpers.create_repo({
        ['a.txt'] = { 'one', 'two', 'three' },
        ['b.txt'] = { 'b' },
    })
    helpers.write_file(
        vim.fs.joinpath(repo, 'a.txt'),
        { 'one', 'two new', 'three' }
    )
    helpers.start_child(child, repo, { lines = lines or 20, columns = columns })
    helpers.hide_tree_counts(child)
    child.lua([[require('iter').setup({ review = { tree_width = 26 } })]])
end

local function open_review()
    H.open(child)
    helpers.wait_until(child, R .. [[.view:is_shown()]])
end

--- The lines of `buf` drawn as bands, each as its line number, text and
--- group, and the buffer's line count.
---@param buf string expression for the buffer in the child
---@return { [1]: integer, [2]: string, [3]: string }[] bands
---@return integer count
local function bands(buf)
    local result = child.lua_get([[(function(buf)
            local ns = vim.api.nvim_get_namespaces()['iter.ui.render']
            local out = {}
            for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
                local group = mark[4].line_hl_group
                if group ~= nil then
                    local text = vim.api.nvim_buf_get_lines(buf, mark[2], mark[2] + 1, false)[1]
                    table.insert(out, { mark[2] + 1, (text:gsub('%s+$', '')), group })
                end
            end
            return { out, vim.api.nvim_buf_line_count(buf) }
        end)(]] .. buf .. ')')

    return result[1], result[2]
end

-- The logo row, as `bands` lists it.
local LOGO = { 1, ' iter.nvim', 'IterLogo' }

--- The logo row on line 1 and the button on the last three lines of a
--- buffer of `count` lines, with `label` in `group`.
---@param count integer
---@param label string
---@param group string
---@return table
local function logo_and_button(count, label, group)
    return {
        { 1, ' iter.nvim', 'IterLogo' },
        { count - 2, '', group },
        { count - 1, ' H  ' .. label, group },
        { count, '', group },
    }
end

local T = new_set({
    hooks = {
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['button'] = new_set()

T['button']['offers to copy the approval without annotations'] = function()
    start(100)
    open_review()

    local tree, count = bands(R .. '.tree.buf')

    eq(tree, logo_and_button(count, 'Copy approval', 'IterHandBackApprove'))
    helpers.expect_screenshot(child, 'hand-back-approval')
end

T['button']['offers to copy the feedback with the count of annotations'] = function()
    start(170)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    local tree = bands(R .. '.tree.buf')
    local feedback = 'Copy feedback (2)'

    -- The annotations right of the diff carry the button; the tree keeps
    -- its logo and its hints.
    eq(tree, { LOGO })

    local side, side_count = bands(S .. '.buf')

    eq(side, logo_and_button(side_count, feedback, 'IterHandBackFeedback'))
    helpers.expect_screenshot(child, 'hand-back-feedback')
end

T['button']['counts an annotation written from outside, in the tree and the annotations'] = function()
    start(170)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    -- The annotations window's own watch draws the write before the
    -- review reads it, in one go so no watch runs in between.
    child.lua([[
        assert(require('iter.store').put_annotation(vim.fn.getcwd(), {
            scope = 'review',
            body = 'From outside',
            anchor = { side = 'new' },
        }))
        ]] .. S .. [[:render()
        ]] .. R .. [[:refresh('poll')]])

    eq(
        vim.trim(
            child.lua_get(
                'vim.api.nvim_buf_get_lines(' .. S .. '.buf, 2, 3, false)[1]'
            )
        ),
        'Annotations (3)'
    )

    local feedback = 'Copy feedback (3)'
    local side, side_count = bands(S .. '.buf')

    eq(bands(R .. '.tree.buf'), { LOGO })
    eq(side, logo_and_button(side_count, feedback, 'IterHandBackFeedback'))
end

T['button']['moves to the tree when the annotations window closes, and back'] = function()
    start(170)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    eq(bands(R .. '.tree.buf'), { LOGO })

    child.lua('vim.api.nvim_win_close(' .. S .. '.win, true)')
    helpers.wait_until(child, R .. [[.annotations_closed]])

    local tree, count = bands(R .. '.tree.buf')

    eq(
        tree,
        logo_and_button(count, 'Copy feedback (2)', 'IterHandBackFeedback')
    )

    child.lua([[require('iter').annotations()]])
    helpers.wait_until(child, S .. [[ ~= nil]])

    eq(bands(R .. '.tree.buf'), { LOGO })
end

T['button']['turns to the approval once the feedback is cleared'] = function()
    start(100)
    seed()
    open_review()
    H.focus_list(child)
    child.type_keys('H')
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[vim.api.nvim_buf_get_lines(]]
            .. R
            .. [[.tree.buf, -3, -2, false)[1]:find('Copy approval', 1, true) ~= nil]]
    )

    local tree, count = bands(R .. '.tree.buf')

    eq(tree, logo_and_button(count, 'Copy approval', 'IterHandBackApprove'))
end

--- The rows of the annotations window and of the column it shares with
--- the tree.
---@return integer side
---@return integer column
local function stacked_heights()
    local heights = child.lua_get(
        '{ vim.api.nvim_win_get_height('
            .. S
            .. '.win), vim.api.nvim_win_get_height('
            .. H.LIST_WIN
            .. ') }'
    )

    return heights[1], heights[1] + heights[2]
end

T['button']['in a narrow tab the annotations grow to show the button, compact in a short editor'] = function()
    start(100, 26)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    local side, count = bands(S .. '.buf')
    local height, column = stacked_heights()
    local group = 'IterHandBackFeedback'

    -- Its 10 lines and the three-row button need 13 rows; half the column
    -- is 11, so it takes those and the button is its label's row alone.
    eq({ height, column }, { 11, 23 })
    eq(count, height)
    eq(bands(R .. '.tree.buf'), { LOGO })
    eq(side, { { count, ' H  Copy feedback (2)', group } })
    eq(
        vim.trim(
            child.lua_get(
                'vim.api.nvim_buf_get_lines(' .. S .. '.buf, -3, -2, false)[1]'
            )
        ),
        'd delete  e edit  ? help'
    )

    child.lua('vim.api.nvim_win_close(' .. S .. '.win, true)')
    helpers.wait_until(child, R .. [[.annotations_closed]])

    local tree, tree_count = bands(R .. '.tree.buf')

    eq(tree, logo_and_button(tree_count, 'Copy feedback (2)', group))
end

T['button']['in a narrow tab of a tall editor the annotations fit with a full button'] = function()
    start(100, 40)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    local side, count = bands(S .. '.buf')
    local height = stacked_heights()

    -- A third of the column (12) is too few for its 13 lines.
    eq(height, 13)
    eq(count, 13)
    eq(side, {
        { 11, '', 'IterHandBackFeedback' },
        { 12, ' H  Copy feedback (2)', 'IterHandBackFeedback' },
        { 13, '', 'IterHandBackFeedback' },
    })
end

T['button']['a short editor fits the annotations window without errors'] = function()
    for _, lines in ipairs({ 6, 7, 8, 9 }) do
        start(100, lines)
        seed()
        open_review()
        helpers.wait_until(child, S .. [[ ~= nil]])
        -- Let the resize events of the fit run.
        child.lua('vim.wait(50)')

        local height, column = stacked_heights()

        eq(
            child.lua_get([[vim.fn.execute('messages'):find('Error') ~= nil]]),
            false
        )
        eq(child.v.errmsg, '')
        eq({ lines, height <= math.floor(column / 2) }, { lines, true })
        eq({ lines, height >= 1 }, { lines, true })
        child.stop()
        helpers.cleanup(repo)
    end
end

T['button']['a height the user sets stays until the annotations change'] = function()
    start(100, 40)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    eq(stacked_heights(), 13)

    for _, rows in ipairs({ 18, 6 }) do
        child.lua(
            'vim.api.nvim_win_set_height(' .. S .. '.win, ' .. rows .. ')'
        )
        child.lua('vim.wait(50)')
        child.lua(S .. ':render()')

        eq(stacked_heights(), rows)
    end

    child.lua([[
        assert(require('iter.store').put_annotation(vim.fn.getcwd(), {
            scope = 'line',
            body = 'One more',
            anchor = {
                path = 'a.txt', side = 'new', start_line = 1, end_line = 1,
                lines = { 'one' },
            },
        }))
        ]] .. S .. [[:render()
    ]])

    -- One more row of lines than the 13 it fitted first.
    eq(stacked_heights(), 14)
end

T['button']['the annotations window refits when the editor changes height'] = function()
    start(100, 40)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    eq(stacked_heights(), 13)

    -- Its 13 rows within a third and a half of the column.
    for _, lines in ipairs({ 20, 50 }) do
        child.o.lines = lines
        child.lua('vim.wait(50)')

        local height, column = stacked_heights()
        local most = math.floor(column / 2)
        local least = math.min(most, math.max(5, math.floor(column / 3)))

        eq({ lines, height }, { lines, math.min(most, math.max(least, 13)) })
    end
end

T['button']['the annotations window refits when annotations go'] = function()
    start(100, 26)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    eq(stacked_heights(), 11)

    child.lua([[
        local store = require('iter.store')
        local root = vim.fn.getcwd()
        local ids = {}
        for _, a in ipairs(store.load(root).annotations) do
            if a.scope == 'line' then
                table.insert(ids, a.id)
            end
        end
        assert(store.remove_annotations(root, ids))
        ]] .. S .. [[:render()
        ]] .. R .. [[:refresh('poll')
    ]])

    -- 7 lines and the button fit in 10 rows, under half the column.
    local side, count = bands(S .. '.buf')

    eq(stacked_heights(), 10)
    eq(side, {
        { count - 2, '', 'IterHandBackFeedback' },
        { count - 1, ' H  Copy feedback (1)', 'IterHandBackFeedback' },
        { count, '', 'IterHandBackFeedback' },
    })
end

T['button']['the tree shows its button as one row when its rows fill it'] = function()
    local files = {}

    for i = 1, 12 do
        files[string.format('f%02d.txt', i)] = { 'old' }
    end

    repo = helpers.create_repo(files)

    for path in pairs(files) do
        helpers.write_file(vim.fs.joinpath(repo, path), { 'new' })
    end

    -- 19 lines and 2 hint rows in a tree of 23 rows leave 2 for the button.
    helpers.start_child(child, repo, { lines = 25, columns = 100 })
    helpers.hide_tree_counts(child)
    child.lua([[require('iter').setup({ review = { tree_width = 26 } })]])
    open_review()

    local tree, count = bands(R .. '.tree.buf')

    eq(tree, { LOGO, { count, ' H  Copy approval', 'IterHandBackApprove' } })
    eq(
        count,
        child.lua_get('vim.api.nvim_win_get_height(' .. H.LIST_WIN .. ')')
    )
end

T['button with nothing to approve'] = new_set()

--- A review of a clean tree, H's notices caught in `_G.notes`.
local function open_clean()
    repo = helpers.create_repo({ ['a.txt'] = { 'one' } })
    helpers.start_child(child, repo, { lines = 20, columns = 100 })
    helpers.hide_tree_counts(child)
    child.lua([[
        require('iter').setup({ review = { tree_width = 26 } })
        _G.notes = {}
        vim.notify = function(msg) table.insert(_G.notes, msg) end
    ]])
end

--- Open the review of the clean tree, which shows no diff.
local function open_clean_review()
    H.open(child)
    helpers.wait_until(
        child,
        [[vim.api.nvim_buf_get_lines(]]
            .. R
            .. [[.tree.buf, -3, -2, false)[1]:find('Nothing', 1, true) ~= nil]]
    )
end

T['button with nothing to approve']['is dimmed and H hands back nothing'] = function()
    open_clean()
    open_clean_review()

    local tree, count = bands(R .. '.tree.buf')

    eq(tree, logo_and_button(count, 'Nothing to approve', 'IterHandBackNone'))
    helpers.expect_screenshot(child, 'hand-back-none')

    child.type_keys('H')

    eq(child.lua_get('_G.notes'), {
        '[iter] Nothing to hand back: no changes and no annotations',
    })
    eq(child.fn.getreg('"'), '')
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['button with nothing to approve']['in Rex H sends nothing'] = function()
    open_clean()
    X.install(child, X.world(repo))
    child.lua([[require('iter.rex').target({ block = ..., pid = 94903 })]], {
        X.CLAUDE,
    })
    open_clean_review()

    local tree, count = bands(R .. '.tree.buf')

    eq(tree, logo_and_button(count, 'Nothing to approve', 'IterHandBackNone'))

    child.type_keys('H')

    eq(child.lua_get('_G.notes'), {
        '[iter] Nothing to hand back: no changes and no annotations',
    })
    eq(X.pastes(child), {})
    eq(X.calls(child), { 'version' })
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['button in Rex'] = new_set()

T['button in Rex']['offers to send the feedback'] = function()
    start(170)
    X.install(child, X.world(repo))
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    local side, side_count = bands(S .. '.buf')

    eq(bands(R .. '.tree.buf'), { LOGO })
    eq(
        side,
        logo_and_button(side_count, 'Feedback (2)', 'IterHandBackFeedback')
    )
    helpers.expect_screenshot(child, 'hand-back-rex-feedback')
end

T['button in Rex']['offers to approve, counting the files left'] = function()
    start(100)
    X.install(child, X.world(repo))
    open_review()

    local tree, count = bands(R .. '.tree.buf')

    eq(
        tree,
        logo_and_button(count, 'Approve (1 unreviewed)', 'IterHandBackApprove')
    )

    child.lua(R .. [[:mark_reviewed({ 'a.txt' })]])
    tree, count = bands(R .. '.tree.buf')

    eq(tree, logo_and_button(count, 'Approve', 'IterHandBackApprove'))
end

T['button in Rex']['counts the files left as left where unreviewed does not fit'] = function()
    local files = {}

    for i = 1, 12 do
        files[string.format('f%02d.txt', i)] = { 'old' }
    end

    repo = helpers.create_repo(files)

    for path in pairs(files) do
        helpers.write_file(vim.fs.joinpath(repo, path), { 'new' })
    end

    -- Tall enough for the three-row button under the 12 files.
    helpers.start_child(child, repo, { lines = 27, columns = 100 })
    helpers.hide_tree_counts(child)
    child.lua([[require('iter').setup({ review = { tree_width = 26 } })]])
    X.install(child, X.world(repo))
    open_review()

    local tree, count = bands(R .. '.tree.buf')

    eq(tree, logo_and_button(count, 'Approve (12 left)', 'IterHandBackApprove'))
    helpers.expect_screenshot(child, 'hand-back-rex-approve')
end

T['button in Rex']['follows reviewed marks in the annotations window'] = function()
    start(170)
    helpers.write_file(vim.fs.joinpath(repo, 'b.txt'), { 'b new' })
    X.install(child, X.world(repo))
    open_review()
    child.lua([[require('iter').annotations()]])
    helpers.wait_until(child, S .. [[ ~= nil]])

    local side, count = bands(S .. '.buf')

    eq(
        side,
        logo_and_button(count, 'Approve (2 unreviewed)', 'IterHandBackApprove')
    )

    child.lua(R .. [[:mark_reviewed({ 'a.txt' })]])
    side, count = bands(S .. '.buf')

    eq(
        side,
        logo_and_button(count, 'Approve (1 unreviewed)', 'IterHandBackApprove')
    )
end

T['approval in Rex'] = new_set()

T['approval in Rex']['closes the review when a window closes another one meanwhile'] = function()
    start(100)
    X.install(child, X.world(repo))
    child.lua(
        [[
        local block, pid = ...
        require('iter.rex').target({ block = block, pid = pid })
    ]],
        { X.CLAUDE, X.CLAUDE_PID }
    )
    open_review()
    -- Three more windows in the review's tab: the closing of the first
    -- closes the second, and `:tabclose` of the current tab ends early on
    -- it, with the third left.
    child.lua([[
        local review = ]] .. R .. [[

        for _ = 1, 3 do
            vim.api.nvim_open_win(
                vim.api.nvim_create_buf(false, true),
                false,
                { split = 'below', win = review.diff_win }
            )
        end

        local wins = vim.api.nvim_tabpage_list_wins(review.tab)

        vim.api.nvim_create_autocmd('WinClosed', {
            pattern = tostring(wins[#wins - 2]),
            once = true,
            callback = function()
                pcall(vim.api.nvim_win_close, wins[#wins - 1], true)
            end,
        })
        vim.v.errmsg = ''
    ]])

    child.type_keys('H')
    helpers.wait_until(child, R .. [[ == nil]])

    eq(child.lua_get('vim.v.errmsg'), '')
    eq(#child.lua_get('vim.api.nvim_list_tabpages()'), 1)
    eq(X.pastes(child)[1].block_id, X.CLAUDE)
end

return T
