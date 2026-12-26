-- The commit message above the diff of a review of the staged changes.

local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo

local R = H.R
local M = R .. '.message'

local MESSAGE = 'fix: say it better\n\n- One change.\n- Another change.'

local AGENT = 'block:agent'

---@param text string
local function send(text)
    child.lua(
        [[assert(require('iter.store').set_message(vim.fn.getcwd(), ...))]],
        { text, AGENT }
    )
end

---@param reason? string
local function refresh(reason)
    child.lua(R .. ':refresh(...)', { reason or 'focus' })
end

---@param block? string|false the agent the review is for, false for none
local function open_staged(block)
    if block ~= false then
        child.lua(
            [[require('iter.rex').target({ block = ..., pid = 42 })]],
            { block or AGENT }
        )
    end

    child.lua([[require('iter').review({ staged = true })]])
    helpers.wait_until(
        child,
        R
            .. ' ~= nil and '
            .. R
            .. '.panel ~= nil and '
            .. R
            .. '.view:is_shown()'
    )
end

---@return boolean
local function shown()
    return child.lua_get(M .. ' ~= nil and ' .. M .. ':is_open()')
end

---@return string
local function text()
    return child.lua_get(
        [[table.concat(vim.api.nvim_buf_get_lines(]]
            .. M
            .. [[.buf, 0, -1, false), '\n')]]
    )
end

--- Change the first line of the message as a user does, then focus the tree.
---@param subject string
local function type_subject(subject)
    child.lua([[vim.api.nvim_set_current_win(]] .. M .. [[.win)]])
    child.type_keys('gg', 'cc', subject, '<Esc>')
    H.focus_list(child)
end

---@return string
local function winbar()
    return child.lua_get(
        [[vim.api.nvim_eval_statusline(vim.wo[]]
            .. M
            .. [[.win].winbar, { winid = ]]
            .. M
            .. [[.win, use_winbar = true }).str]]
    )
end

---@return string
local function handed_back()
    child.fn.setreg('"', '')
    child.type_keys('H')
    helpers.wait_until(child, [[vim.fn.getreg('"') ~= '']])
    return child.fn.getreg('"')
end

local T = new_set({
    hooks = {
        pre_case = function()
            repo = helpers.create_repo({
                ['a.txt'] = { 'one', 'two', 'three' },
                ['b.txt'] = { 'b' },
            })
            helpers.write_file(
                vim.fs.joinpath(repo, 'a.txt'),
                { 'one', 'two new', 'three' }
            )
            helpers.git(repo, { 'add', 'a.txt' })
            helpers.start_child(child, repo, { lines = 24, columns = 120 })
            helpers.hide_tree_counts(child)
        end,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['window'] = new_set()

T['window']['shows the message above the diff, the focus in the tree'] = function()
    -- Neovim's own colours for a commit message differ between versions.
    child.cmd('syntax off')
    send(MESSAGE .. '\n')
    open_staged()

    eq(shown(), true)
    eq(text(), MESSAGE)
    eq(child.api.nvim_get_current_win(), child.lua_get(H.LIST_WIN))
    -- Its four lines and the winbar.
    eq(child.lua_get('vim.api.nvim_win_get_height(' .. M .. '.win)'), 5)
    helpers.expect_screenshot(child, 'commit-message')
end

T['window']['spans both sides of the split layout, also when it comes later'] = function()
    child.lua([[require('iter').setup({ diff = { layout = 'split' } })]])
    open_staged()
    send(MESSAGE)
    refresh()

    eq(shown(), true)
    eq(
        child.lua_get([[vim.api.nvim_win_get_width(]] .. M .. [[.win)]]),
        child.lua_get(
            [[vim.api.nvim_win_get_width(]]
                .. R
                .. [[.view.win) + vim.api.nvim_win_get_width(]]
                .. R
                .. [[.view.old.win) + 1]]
        )
    )
end

T['window']['a long message takes a third of the height'] = function()
    send('fix: long\n\n' .. string.rep('- line\n', 30))
    open_staged()

    eq(child.lua_get('vim.api.nvim_win_get_height(' .. M .. '.win)'), 8)
end

T['window']['stays away without a message, and in a review of all changes'] = function()
    open_staged()
    eq(child.lua_get(M), vim.NIL)

    child.lua(R .. ':close()')
    send(MESSAGE)
    H.open(child)
    eq(child.lua_get(M), vim.NIL)
end

T['window']["stays away in the user's own staged review and in another agent's"] = function()
    send(MESSAGE)
    H.open(child)
    child.type_keys('gs')
    eq(child.lua_get(R .. '.only'), 'staged')
    eq(child.lua_get(M), vim.NIL)

    child.lua(R .. ':close()')
    open_staged('block:other')
    eq(child.lua_get(M), vim.NIL)
end

T['window']['a taller editor gives a long message more rows'] = function()
    send('fix: long\n\n' .. string.rep('- line\n', 30))
    open_staged()
    child.o.lines = 48
    helpers.wait_until(
        child,
        'vim.api.nvim_win_get_height(' .. M .. '.win) == 16'
    )
end

T['window']['gs hides it and brings it back with the edit'] = function()
    send(MESSAGE)
    open_staged()
    type_subject('fix: mine')

    child.type_keys('gs')
    eq(shown(), false)
    eq(handed_back():find('commit message', 1, true), nil)

    child.type_keys('gs')
    eq(shown(), true)
    eq(vim.startswith(text(), 'fix: mine\n'), true)
end

T['window']['closed by the user it stays closed until another message comes'] = function()
    send(MESSAGE)
    open_staged()
    child.lua([[vim.api.nvim_win_close(]] .. M .. [[.win, false)]])
    refresh()
    eq(shown(), false)

    send('fix: another')
    refresh('poll')
    eq(shown(), true)
    eq(text(), 'fix: another')
end

T['window']['goes once the commit is made'] = function()
    send(MESSAGE)
    open_staged()
    helpers.git(repo, { 'commit', '--quiet', '-m', 'done' })
    helpers.wait_until(child, M .. ' == nil')

    eq(
        child.lua_get(
            '#vim.tbl_filter(function(buf) return vim.bo[buf].filetype == "gitcommit" end, vim.api.nvim_list_bufs())'
        ),
        0
    )
end

T['window']['closes with the review'] = function()
    send(MESSAGE)
    open_staged()
    type_subject('fix: mine')
    child.type_keys('q')

    eq(child.lua_get([[require('iter').current_review == nil]]), true)
    eq(child.lua_get([[#vim.api.nvim_list_tabpages()]]), 1)
    eq(child.lua_get([[#vim.api.nvim_list_wins()]]), 1)
end

T['edit'] = new_set()

T['edit']['is marked, and undoing it takes the mark away'] = function()
    send(MESSAGE)
    open_staged()
    eq(winbar():find('edited', 1, true), nil)

    type_subject('fix: mine')
    eq(winbar():find('edited', 1, true) ~= nil, true)

    child.lua([[vim.api.nvim_set_current_win(]] .. M .. [[.win)]])
    child.type_keys('u')
    eq(text(), MESSAGE)
    eq(winbar():find('edited', 1, true), nil)

    -- The message itself is no edit to undo.
    child.type_keys('u')
    eq(text(), MESSAGE)
end

T['edit']['survives a refresh, and another message replaces it'] = function()
    send(MESSAGE)
    open_staged()
    type_subject('fix: mine')
    refresh()
    eq(vim.startswith(text(), 'fix: mine\n'), true)

    send('fix: from the agent')
    refresh()
    eq(text(), 'fix: from the agent')
    eq(winbar():find('edited', 1, true), nil)
end

T['edit']['the title comes back when a config clears the winbar'] = function()
    send(MESSAGE)
    open_staged()
    type_subject('fix: mine')
    child.lua([[vim.wo[]] .. M .. [[.win].winbar = '']])

    helpers.wait_until(child, [[vim.wo[]] .. M .. [[.win].winbar ~= '']])
    eq(winbar():find('Commit message', 1, true) ~= nil, true)
    eq(winbar():find('edited', 1, true) ~= nil, true)
end

T['hand back'] = new_set()

T['hand back']['the approval holds the edited message'] = function()
    send(MESSAGE)
    open_staged()
    type_subject('fix: mine')

    local back = handed_back()

    eq(vim.startswith(back, '## iter.nvim review: approved\n'), true)
    eq(
        back:find(
            'The user edited the commit message. Commit with exactly this one:\n\n'
                .. '```gitcommit\nfix: mine\n\n- One change.\n- Another change.\n```\n',
            1,
            true
        ) ~= nil,
        true
    )
end

T['hand back']['the feedback holds the edited message too'] = function()
    send(MESSAGE)
    child.lua([[
        assert(require('iter.store').put_annotation(vim.fn.getcwd(), {
            scope = 'review', body = 'Why?', anchor = { side = 'new' },
        }))
    ]])
    open_staged()
    type_subject('fix: mine')

    local back = handed_back()

    eq(vim.startswith(back, '## iter.nvim review: changes requested\n'), true)
    eq(back:find('```gitcommit\nfix: mine\n', 1, true) ~= nil, true)
end

T['hand back']['a message left alone, or emptied, is not in it'] = function()
    send(MESSAGE)
    open_staged()
    eq(handed_back():find('gitcommit', 1, true), nil)

    child.lua([[vim.api.nvim_set_current_win(]] .. M .. [[.win)]])
    child.type_keys('ggdG')
    H.focus_list(child)
    eq(handed_back():find('gitcommit', 1, true), nil)
end

T['hand back']['the button in Rex says that the message is edited'] = function()
    local function label(width)
        return child.lua_get(
            [[(require('iter.ui.layout').hand_back_label({ kind = 'approval', count = 0, unreviewed = 2, edited = true, rex = true }, ...))]],
            { width }
        )
    end

    eq(label(40), 'Approve (message edited)')
    eq(label(26), 'Approve (edited)')
end

return T
