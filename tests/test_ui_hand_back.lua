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
local function start(columns)
    repo = helpers.create_repo({
        ['a.txt'] = { 'one', 'two', 'three' },
        ['b.txt'] = { 'b' },
    })
    helpers.write_file(
        vim.fs.joinpath(repo, 'a.txt'),
        { 'one', 'two new', 'three' }
    )
    helpers.start_child(child, repo, { lines = 20, columns = columns })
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

T['button']['in a narrow tab the logo and the button show once, on the tree'] = function()
    start(100)
    seed()
    open_review()
    helpers.wait_until(child, S .. [[ ~= nil]])

    local tree, count = bands(R .. '.tree.buf')
    local side = bands(S .. '.buf')

    eq(
        tree,
        logo_and_button(count, 'Copy feedback (2)', 'IterHandBackFeedback')
    )
    eq(side, {})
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

    child.lua(R .. [[:mark_reviewed('a.txt')]])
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

    helpers.start_child(child, repo, { lines = 26, columns = 100 })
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

    child.lua(R .. [[:mark_reviewed('a.txt')]])
    side, count = bands(S .. '.buf')

    eq(
        side,
        logo_and_button(count, 'Approve (1 unreviewed)', 'IterHandBackApprove')
    )
end

return T
