local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo

local R = H.R
local S = [[require('iter.ui.sidebar').of(require('iter').current_review.tab)]]

---@param prefix string
---@param from integer
---@param to integer
---@return string[]
local function numbered(prefix, from, to)
    local lines = {}

    for i = from, to do
        table.insert(lines, prefix .. i)
    end

    return lines
end

--- `a.txt` has line 3 changed in the worktree. `b.txt` has line 2 changed
--- and staged, then line 15 changed in the worktree: partly staged. `c.txt`
--- has line 4 changed and staged, `d/x.txt` is added and staged, `e.txt` is
--- untracked.
---@return string
local function create_staged_repo()
    local path = helpers.create_repo({
        ['a.txt'] = numbered('a', 1, 12),
        ['b.txt'] = numbered('b', 1, 20),
        ['c.txt'] = numbered('c', 1, 12),
    })

    local function edit(file, lines, stage)
        helpers.write_file(vim.fs.joinpath(path, file), lines)

        if stage then
            helpers.git(path, { 'add', file })
        end
    end

    local a = numbered('a', 1, 12)
    a[3] = 'a3 changed'
    edit('a.txt', a)

    local b = numbered('b', 1, 20)
    b[2] = 'b2 staged'
    edit('b.txt', b, true)
    b[15] = 'b15 unstaged'
    edit('b.txt', b)

    local c = numbered('c', 1, 12)
    c[4] = 'c4 changed'
    edit('c.txt', c, true)

    edit('d/x.txt', { 'x1' }, true)
    edit('e.txt', { 'e' })

    return path
end

local function stub_ui()
    child.lua([[
        _G.notes = {}
        _G.confirms = {}
        vim.notify = function(msg, level)
            table.insert(_G.notes, { msg, level })
        end
        vim.fn.confirm = function(msg)
            table.insert(_G.confirms, msg)
            return 1
        end
    ]])
end

--- The tree's rows as the buffer shows them, without trailing blanks.
---@return string[]
local function tree_rows()
    return child.lua_get([[(function()
        local r = require('iter').current_review
        local lines = {}
        for lnum, _ in pairs(r.tree.items) do
            table.insert(lines, lnum)
        end
        table.sort(lines)
        return vim.tbl_map(function(lnum)
            local text = vim.api.nvim_buf_get_lines(r.tree.buf, lnum - 1, lnum, false)[1]
            return (text:gsub('%s+$', ''))
        end, lines)
    end)()]])
end

--- The row of the tree that ends in `name`.
---@param name string
---@return string?
local function row_of(name)
    for _, row in ipairs(tree_rows()) do
        if row:find(' ' .. name, 1, true) ~= nil then
            return row
        end
    end
end

--- The tree's summary line and the progress line under it, trimmed.
---@return string[]
local function header()
    return vim.tbl_map(
        vim.trim,
        child.lua_get(
            'vim.api.nvim_buf_get_lines(' .. R .. '.tree.buf, 5, 7, false)'
        )
    )
end

--- The side and path of every section the diff shows.
---@return string[]
local function sections()
    return child.lua_get([[vim.tbl_map(function(section)
        return section.file.side .. ' ' .. section.file.path
    end, require('iter').current_review.view.document.sections)]])
end

--- The text of every row of the diff pane.
---@return string
local function diff_text()
    return child.lua_get([[table.concat(vim.tbl_map(function(row)
        return row.text or ''
    end, require('iter').current_review.view.rows), '\n')]])
end

---@return string[]
local function git_staged()
    return vim.split(
        vim.trim(helpers.git(repo, { 'diff', '--cached', '--name-only' })),
        '\n',
        { trimempty = true }
    )
end

---@return string[]
local function git_unstaged()
    return vim.split(
        vim.trim(helpers.git(repo, { 'diff', '--name-only' })),
        '\n',
        { trimempty = true }
    )
end

---@return table
local function records()
    return child.lua_get(
        [[require('iter.store').load(vim.fn.getcwd()).reviewed]]
    )
end

---@return table[]
local function notes()
    return child.lua_get('_G.notes')
end

---@param on boolean
local function wait_filtered(on)
    helpers.wait_until(
        child,
        string.format('(%s.only == "staged") == %s', R, tostring(on))
    )
end

--- Open the review of the staged repository on the tree's first file.
local function open_review()
    H.open(child)
    helpers.wait_until(child, R .. '.view:is_shown()')
end

--- Press `gs` in the tree and wait for the listing to settle.
---@param on boolean whether the filter is on afterwards
local function toggle(on)
    child.type_keys('gs')
    wait_filtered(on)
end

--- Put the tree's cursor on the file `name` and show its diff.
---@param name string
local function select(name)
    H.select(child, '', name)
end

local T = new_set({
    hooks = {
        pre_case = function()
            repo = create_staged_repo()
            helpers.start_child(child, repo)
            helpers.hide_tree_counts(child)
            stub_ui()
        end,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['list'] = new_set()

T['list']['gs lists only the staged files, gs again lists all of them'] = function()
    open_review()

    eq(tree_rows(), {
        '   ▾ A d/',
        '       ● A x.txt',
        '   ○ M a.txt',
        '   ◐ M b.txt',
        '   ● M c.txt',
        '   ○ ? e.txt',
    })

    toggle(true)

    eq(tree_rows(), {
        '   ▾ A d/',
        '       ● A x.txt',
        '   ◐ M b.txt',
        '   ● M c.txt',
    })

    toggle(false)

    eq(#tree_rows(), 6)
    eq(child.lua_get(R .. '.only'), vim.NIL)
end

T['list']['gs shows a staged folder deletion despite an untracked file'] = function()
    helpers.git(repo, { 'commit', '--quiet', '-m', 'add d', '--', 'd' })
    helpers.git(repo, { 'rm', '--quiet', 'd/x.txt' })
    helpers.write_file(vim.fs.joinpath(repo, 'd', 'other'), { 'new' })
    open_review()
    eq(row_of('d/'), '   ▾ d/')

    toggle(true)
    eq(row_of('d/'), '   ▾ D d/')
    toggle(false)
    eq(row_of('d/'), '   ▾ d/')
end

T['list']['a partly staged file keeps its icon and shows only its staged section'] = function()
    open_review()
    toggle(true)
    select('b.txt')
    H.wait_diff(child, 'staged b.txt')

    eq(row_of('b.txt'), '   ◐ M b.txt')
    eq(sections(), { 'staged b.txt' })
    eq(diff_text():find('b2 staged', 1, true) ~= nil, true)
    eq(diff_text():find('b15 unstaged', 1, true), nil)

    toggle(false)
    select('b.txt')
    H.wait_diff(child, 'unstaged b.txt')

    eq(sections(), { 'unstaged b.txt', 'staged b.txt' })
end

T['list']['all-files mode shows only the staged sections'] = function()
    open_review()
    toggle(true)
    child.type_keys('=')
    helpers.wait_until(child, R .. '.preview.all_shown')

    eq(sections(), { 'staged d/x.txt', 'staged b.txt', 'staged c.txt' })
    eq(row_of('b.txt'), '   ◐ M b.txt')
end

T['list']['in a narrow tree the header keeps the filter name and drops the numbers'] = function()
    open_review()
    child.type_keys('gc')
    toggle(true)

    eq(header()[1], 'Staged changes · 3 files')

    toggle(false)

    eq(header()[1], '5 files · +6 −4')
end

T['list']['the header names the staged changes and counts only what is staged'] = function()
    child.lua([[require('iter').setup({ review = { tree_width = 44 } })]])
    open_review()
    child.type_keys('gc')
    toggle(true)

    eq(header(), {
        'Staged changes · 3 files · +3 −2',
        'reviewed ▱▱▱▱▱▱▱▱▱▱▱▱▱▱▱▱▱▱▱▱▱ 0 of 3',
    })
    eq(row_of('b.txt'):match('^   ◐ M b%.txt%s+%+1 −1$') ~= nil, true)

    toggle(false)

    eq(vim.endswith(header()[1], '5 files · +6 −4'), true)
    eq(header()[1]:find('Staged', 1, true), nil)
end

T['list']['the cursor stays on the current file while it is listed'] = function()
    open_review()
    select('b.txt')
    toggle(true)

    eq(H.selected(child), 'b.txt')

    toggle(false)
    select('a.txt')
    toggle(true)

    eq(H.selected(child), 'd/x.txt')
end

T['list']['a screenshot of the staged tree'] = function()
    open_review()
    toggle(true)
    select('b.txt')
    H.wait_diff(child, 'staged b.txt')
    helpers.expect_screenshot(child, 'staged-tree')
end

T['base'] = new_set()

--- The base stored for the branch.
---@return table
local function stored_base()
    return child.lua_get(
        [[require('iter.store').load(vim.fn.getcwd()).base or vim.NIL]]
    )
end

T['base']['gs against a base lists the staged files, gs again brings the base back'] = function()
    H.open(child, 'Iter review HEAD')
    helpers.wait_until(child, R .. '.changes.since ~= nil')

    local rows, stored = tree_rows(), stored_base()

    toggle(true)

    eq(child.lua_get(R .. '.changes.since'), vim.NIL)
    eq(vim.startswith(header()[1], 'Staged changes · 3 files'), true)
    eq(#tree_rows(), 4)
    eq(stored_base(), stored)

    toggle(false)

    eq(child.lua_get(R .. '.changes.since ~= nil'), true)
    eq(tree_rows(), rows)
    eq(stored_base(), stored)
    eq(notes(), {})
end

T['base']['picking working changes in the staged view drops the base set aside'] = function()
    H.open(child, 'Iter review HEAD')
    helpers.wait_until(child, R .. '.changes.since ~= nil')
    toggle(true)

    child.lua(R .. ':set_base(nil)')
    toggle(false)

    eq(child.lua_get(R .. '.changes.since'), vim.NIL)
    eq(stored_base(), vim.NIL)
    eq(#tree_rows(), 6)
end

T['base']['a checkout drops the base the staged view set aside'] = function()
    helpers.git(repo, { 'branch', 'other' })
    child.lua([[require('iter').setup({ refresh = { poll_ms = 100 } })]])
    H.open(child, 'Iter review HEAD')
    helpers.wait_until(child, R .. '.changes.since ~= nil')
    toggle(true)

    helpers.git(repo, { 'switch', '--quiet', 'other' })
    helpers.wait_until(child, R .. '.changes.branch == "other"')
    toggle(false)

    eq(child.lua_get(R .. '.changes.since'), vim.NIL)
end

T['launch'] = new_set()

T['launch']['review({ staged = true }) opens staged and keeps the stored base'] = function()
    child.lua(
        [[require('iter.store').set_base(vim.fn.getcwd(), ...)]],
        { { kind = 'branch', ref = 'main' } }
    )
    child.lua([[require('iter').review({ staged = true })]])
    wait_filtered(true)

    eq(child.lua_get(R .. '.changes.since'), vim.NIL)
    eq(#tree_rows(), 4)
    eq(stored_base(), { kind = 'branch', ref = 'main' })

    toggle(false)

    eq(child.lua_get(R .. '.changes.since ~= nil'), true)
end

T['launch']['review({ staged = true }) filters an open review, and keeps it filtered'] = function()
    H.open(child, 'Iter review HEAD')
    helpers.wait_until(child, R .. '.changes.since ~= nil')

    for _ = 1, 2 do
        child.lua([[require('iter').review({ staged = true })]])

        eq(child.lua_get(R .. '.only'), 'staged')
        eq(#tree_rows(), 4)
    end

    toggle(false)

    eq(child.lua_get(R .. '.changes.since ~= nil'), true)
end

T['launch']['iter://review#staged opens the staged view'] = function()
    child.lua([[require('iter').open_uri('iter://review#staged')]])
    wait_filtered(true)

    eq(#tree_rows(), 4)
    eq(notes(), {})
end

T['base']['picking a base turns the filter off'] = function()
    open_review()
    toggle(true)

    local head = vim.trim(helpers.git(repo, { 'rev-parse', 'HEAD' }))

    child.lua(
        R .. [[:set_base({ kind = 'rev', ref = 'HEAD', sha = ... })]],
        { head }
    )
    helpers.wait_until(child, R .. '.changes.since ~= nil')

    eq(child.lua_get(R .. '.only'), vim.NIL)
    eq(header()[1]:find('Since HEAD', 1, true) ~= nil, true)

    child.lua(R .. ':set_base(nil)')
    helpers.wait_until(child, R .. '.changes.since == nil')

    eq(#tree_rows(), 6)
end

T['base']['a checkout that loads a stored base turns the filter off'] = function()
    local main = vim.trim(helpers.git(repo, { 'rev-parse', 'main' }))

    helpers.git(repo, { 'branch', 'other' })
    helpers.git(repo, { 'switch', '--quiet', 'other' })
    child.lua(
        [[require('iter.store').set_base(vim.fn.getcwd(), ...)]],
        { { kind = 'commit', sha = main } }
    )
    helpers.git(repo, { 'switch', '--quiet', 'main' })
    child.lua([[require('iter').setup({ refresh = { poll_ms = 100 } })]])
    open_review()
    toggle(true)

    helpers.git(repo, { 'switch', '--quiet', 'other' })
    helpers.wait_until(child, R .. '.changes.since ~= nil')

    eq(child.lua_get(R .. '.only'), vim.NIL)
end

T['reviewed'] = new_set()

T['reviewed']['r in the staged view marks the staged version'] = function()
    open_review()
    toggle(true)
    select('b.txt')
    child.type_keys('r')

    helpers.wait_until(child, R .. [[.reviewed['b.txt'] == 'reviewed']])
    eq(row_of('b.txt'), ' ✓ ◐ M b.txt')

    toggle(false)

    eq(row_of('b.txt'), ' ↻ ◐ M b.txt')
end

T['reviewed']['r on a directory in the staged view marks the staged versions'] = function()
    helpers.write_file(vim.fs.joinpath(repo, 'd/x.txt'), { 'x1', 'x2' })
    open_review()
    toggle(true)
    child.lua(R .. [[:select_path('d/')]])
    child.type_keys('r')

    helpers.wait_until(child, R .. [[.reviewed['d/x.txt'] == 'reviewed']])

    toggle(false)

    eq(child.lua_get(R .. [[.reviewed['d/x.txt'] ]]), 'changed')
end

T['reviewed']['a file marked in the full view reads reviewed in the staged view, and r on a selection keeps the record'] = function()
    open_review()
    select('b.txt')
    child.type_keys('r')
    helpers.wait_until(child, R .. [[.reviewed['b.txt'] == 'reviewed']])

    local record = records()['b.txt']

    toggle(true)

    eq(row_of('b.txt'), ' ✓ ◐ M b.txt')

    select('b.txt')
    child.type_keys('V', 'r')
    helpers.wait_until(child, R .. [[.reviewed['b.txt'] == 'reviewed']])

    eq(records()['b.txt'], record)

    toggle(false)

    eq(row_of('b.txt'), ' ✓ ◐ M b.txt')
end

T['reviewed']['a fully staged file reads reviewed in both views'] = function()
    open_review()
    toggle(true)
    select('c.txt')
    child.type_keys('r')
    helpers.wait_until(child, R .. [[.reviewed['c.txt'] == 'reviewed']])

    eq(row_of('c.txt'), ' ✓ ● M c.txt')

    toggle(false)

    eq(row_of('c.txt'), ' ✓ ● M c.txt')
end

T['reviewed']['the progress counts the staged files only'] = function()
    open_review()
    select('a.txt')
    child.type_keys('r')
    helpers.wait_until(child, R .. [[.reviewed['a.txt'] == 'reviewed']])

    eq(
        header()[2],
        'reviewed ▰▰▰▱▱▱▱▱▱▱▱▱▱▱▱ 1 of 5'
    )

    toggle(true)

    eq(
        header()[2],
        'reviewed ▱▱▱▱▱▱▱▱▱▱▱▱▱▱▱ 0 of 3'
    )
end

T['actions'] = new_set()

T['actions']['<Space> on a partly staged row stages the rest of the file'] = function()
    open_review()
    toggle(true)
    select('b.txt')
    child.type_keys('<Space>')

    helpers.wait_until(child, [[(function()
        local file = ]] .. R .. [[.tree:file()
        return file ~= nil and file.stage == 'staged'
    end)()]])

    eq(row_of('b.txt'), '   ● M b.txt')
    eq(git_unstaged(), { 'a.txt' })
    eq(
        helpers.git(repo, { 'show', ':b.txt' }):find('b15 unstaged', 1, true)
            ~= nil,
        true
    )
end

T['actions']['s on a partly staged row stages the rest of the file too'] = function()
    open_review()
    toggle(true)
    select('b.txt')
    child.type_keys('s')

    helpers.wait_until(child, [[(function()
        local file = ]] .. R .. [[.tree:file()
        return file ~= nil and file.stage == 'staged'
    end)()]])

    eq(git_unstaged(), { 'a.txt' })
end

T['actions']['<Space> on a fully staged row unstages it and the row goes'] = function()
    open_review()
    toggle(true)
    select('c.txt')
    child.type_keys('<Space>')

    helpers.wait_until(child, [[#]] .. R .. [[:paths() == 2]])

    eq(row_of('c.txt'), nil)
    eq(git_staged(), { 'b.txt', 'd/x.txt' })
    eq(child.lua_get(R .. '.only'), 'staged')
end

T['actions']['u on a partly staged row unstages the staged part and the row goes'] = function()
    open_review()
    toggle(true)
    select('b.txt')
    child.type_keys('u')

    helpers.wait_until(child, [[#]] .. R .. [[:paths() == 2]])

    eq(row_of('b.txt'), nil)
    eq(git_staged(), { 'c.txt', 'd/x.txt' })
    eq(vim.fn.readfile(vim.fs.joinpath(repo, 'b.txt'))[2], 'b2 staged')
end

T['actions']['<Space> on a directory unstages the staged files below it'] = function()
    open_review()
    toggle(true)
    child.lua(R .. [[:select_path('d/')]])
    child.type_keys('<Space>')

    helpers.wait_until(child, [[#]] .. R .. [[:paths() == 2]])

    eq(git_staged(), { 'b.txt', 'c.txt' })
end

T['actions']['<Space> on a directory with a partly staged file stages the rest'] = function()
    helpers.write_file(
        vim.fs.joinpath(repo, 'd', 'x.txt'),
        { 'x1', 'x2 unstaged' }
    )
    open_review()
    toggle(true)

    eq(row_of('x.txt'), '       ◐ A x.txt')

    child.lua(R .. [[:select_path('d/')]])
    child.type_keys('<Space>')

    helpers.wait_until(child, [[(function()
        local file = ]] .. R .. [[:file_at('d/x.txt')
        return file ~= nil and file.stage == 'staged'
    end)()]])

    eq(git_unstaged(), { 'a.txt', 'b.txt' })
end

T['actions']['d and I on a partly staged row touch nothing the view hides'] = function()
    open_review()
    toggle(true)
    select('b.txt')

    local before = vim.fn.readfile(vim.fs.joinpath(repo, 'b.txt'))

    child.type_keys('d')
    child.type_keys('I')

    eq(notes(), {
        { '[iter] Unstage first', vim.log.levels.WARN },
        { '[iter] Only untracked files can be ignored', vim.log.levels.WARN },
    })
    eq(child.lua_get('_G.confirms'), {})
    eq(vim.fn.readfile(vim.fs.joinpath(repo, 'b.txt')), before)
    eq(git_unstaged(), { 'a.txt', 'b.txt' })
    eq(vim.uv.fs_stat(vim.fs.joinpath(repo, '.gitignore')), nil)
end

T['actions']['d on a directory row warns and discards nothing'] = function()
    open_review()
    toggle(true)
    child.lua(R .. [[:select_path('d/')]])
    child.type_keys('d')

    eq(notes(), {
        { '[iter] Works on a file, not a directory', vim.log.levels.WARN },
    })
    eq(git_unstaged(), { 'a.txt', 'b.txt' })
end

T['actions']['u in the diff of a partly staged file unstages the hunk'] = function()
    open_review()
    toggle(true)
    select('b.txt')
    H.wait_diff(child, 'staged b.txt')
    child.lua([[
        local r = require('iter').current_review
        vim.api.nvim_set_current_win(r.diff_win)
        for lnum, row in ipairs(r.view.rows) do
            if row.text == 'b2 staged' then
                vim.api.nvim_win_set_cursor(r.diff_win, { lnum, 0 })
                return
            end
        end
        error('no row')
    ]])
    child.type_keys('s')

    eq(notes(), {
        { '[iter] The hunk is staged already', vim.log.levels.WARN },
    })

    child.type_keys('u')
    helpers.wait_until(child, [[#]] .. R .. [[:paths() == 2]])

    eq(git_staged(), { 'c.txt', 'd/x.txt' })
    eq(git_unstaged(), { 'a.txt', 'b.txt' })
end

T['empty'] = new_set()

T['empty']['unstaging the last staged file leaves an empty tree that gs restores'] = function()
    helpers.git(repo, { 'reset', '--quiet', 'c.txt', 'd/x.txt' })
    open_review()
    toggle(true)

    eq(tree_rows(), { '   ◐ M b.txt' })

    select('b.txt')
    child.type_keys('u')
    helpers.wait_until(child, [[#]] .. R .. [[:paths() == 0]])

    eq(tree_rows(), {})
    eq(header()[1], 'Staged changes · 0 files')
    eq(child.lua_get(R .. '.only'), 'staged')

    toggle(false)

    eq(#tree_rows(), 6)
    eq(child.lua_get(R .. '.view:is_shown()'), true)
end

T['empty']['gs with nothing staged shows an empty tree and gs brings the files back'] = function()
    helpers.git(repo, { 'reset', '--quiet' })
    open_review()
    toggle(true)

    eq(tree_rows(), {})
    eq(header()[1], 'Staged changes · 0 files')
    eq(child.lua_get(R .. '.view:is_shown()'), false)

    toggle(false)

    eq(#tree_rows(), 6)
    eq(child.lua_get(R .. '.view:is_shown()'), true)
end

T['hand back'] = new_set()

T['hand back']['the approval names the staged changes'] = function()
    open_review()
    toggle(true)
    child.type_keys('H')

    eq(
        child.fn.getreg('"'):find(
            'reviewed the staged changes in iter.nvim and approved them',
            1,
            true
        ) ~= nil,
        true
    )
end

T['hand back']['the feedback names the staged changes'] = function()
    child.lua([[
        assert(require('iter.store').put_annotation(vim.fn.getcwd(), {
            scope = 'line',
            body = 'Why?',
            anchor = {
                path = 'c.txt',
                side = 'new',
                start_line = 4,
                end_line = 4,
                lines = { 'c4 changed' },
            },
        }))
    ]])
    open_review()
    toggle(true)
    child.type_keys('H')
    helpers.wait_until(child, [[vim.fn.getreg('"') ~= '']])

    eq(
        child.fn.getreg('"'):find(
            'reviewed the staged changes in iter.nvim and left 1 annotation',
            1,
            true
        ) ~= nil,
        true
    )
end

T['hand back']['the working changes are named again with the filter off'] = function()
    open_review()
    toggle(true)
    toggle(false)
    child.type_keys('H')

    eq(
        child.fn
            .getreg('"')
            :find('reviewed the working changes in iter.nvim', 1, true)
            ~= nil,
        true
    )
end

T['annotations'] = new_set({
    hooks = {
        pre_case = function()
            child.lua([[
                local store = require('iter.store')
                local function anchor(path, line, text)
                    return {
                        path = path,
                        side = 'new',
                        start_line = line,
                        end_line = line,
                        lines = { text },
                    }
                end
                for _, annotation in ipairs({
                    {
                        scope = 'line',
                        body = 'On the unstaged file',
                        anchor = anchor('a.txt', 3, 'a3 changed'),
                    },
                    {
                        scope = 'line',
                        body = 'On the staged file',
                        anchor = anchor('c.txt', 4, 'c4 changed'),
                    },
                }) do
                    assert(store.put_annotation(vim.fn.getcwd(), annotation))
                end
            ]])
            child.o.lines = 30
            child.o.columns = 200
        end,
    },
})

--- Enter the sidebar and move its cursor to the note with `body`.
---@param body string
local function goto_note(body)
    child.lua([[
        local body = ...
        local sidebar = ]] .. S .. [[
        vim.api.nvim_set_current_win(sidebar.win)
        for lnum, row in pairs(sidebar.rows) do
            if row.item ~= nil and row.item.annotation.body == body then
                vim.api.nvim_win_set_cursor(sidebar.win, { lnum, 0 })
                return
            end
        end
        error('no note ' .. body)
    ]], { body })
end

T['annotations']['the sidebar lists the listed files first, in tree order'] = function()
    open_review()

    local function order()
        return child.lua_get([[(function()
            local rows = {}
            for lnum, row in pairs(]] .. S .. [[.rows) do
                if row.item ~= nil then
                    table.insert(rows, { lnum, row.item.annotation.body })
                end
            end
            table.sort(rows, function(a, b)
                return a[1] < b[1]
            end)
            return vim.tbl_map(function(row)
                return row[2]
            end, rows)
        end)()]])
    end

    eq(order(), { 'On the unstaged file', 'On the staged file' })

    toggle(true)

    eq(order(), { 'On the staged file', 'On the unstaged file' })
end

T['annotations']['a note on a file the filter leaves out shows the file at HEAD'] = function()
    open_review()
    toggle(true)
    goto_note('On the unstaged file')

    helpers.wait_until(child, [[]] .. R .. [[.view.files[1].side == 'commit']])
    eq(child.lua_get(R .. '.view.files[1].path'), 'a.txt')

    goto_note('On the staged file')
    helpers.wait_until(child, [[]] .. R .. [[.view.files[1].side == 'staged']])
    eq(child.lua_get(R .. '.view.files[1].path'), 'c.txt')
end

T['annotations']['<CR> on a note of a file the filter leaves out opens the file'] = function()
    open_review()
    toggle(true)
    goto_note('On the unstaged file')
    child.type_keys('<CR>')

    eq(vim.endswith(child.api.nvim_buf_get_name(0), 'a.txt'), true)
end

return T
