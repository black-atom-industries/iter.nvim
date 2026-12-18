local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')
local export = require('iter.export')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo

local R = H.R
local INTRO = 'Check each one against the code before you act on it. Fix the ones that hold, '
    .. 'and answer questions or notes you disagree with before changing code for them.'
local APPROVAL = 'No changes requested. The approval covers the whole change.'

--- The lines that open the export of `n` annotations of `what`.
---@param n integer
---@param what? string
---@return string[]
local function opening(n, what)
    return {
        '## iter.nvim review: changes requested',
        '',
        string.format(
            'The user reviewed %s in iter.nvim and left %d annotation%s. %s',
            what or 'the working changes',
            n,
            n == 1 and '' or 's',
            INTRO
        ),
        '',
    }
end

--- The approval of `what`, with the note on the reviewed `marks` when given.
---@param what string
---@param marks? string
---@return string
local function approval_text(what, marks)
    local text = '## iter.nvim review: approved\n\nThe user reviewed '
        .. what
        .. ' in iter.nvim and approved them. '
        .. APPROVAL

    if marks ~= nil then
        text = text
            .. '\n\nReviewed marks: '
            .. marks
            .. '. The user sets these marks to track their own progress, so an '
            .. 'unmarked file needs no action.'
    end

    return text
end

---@param lines string[]
---@return string
local function joined(lines)
    return table.concat(lines, '\n')
end

---@param path string
---@param start integer
---@param stop integer
---@param lines string[]
---@param side? 'old'|'new'
---@return table
local function anchor(path, start, stop, lines, side)
    return {
        path = path,
        side = side or 'new',
        base = side == 'old' and 'HEAD' or nil,
        start_line = start,
        end_line = stop,
        lines = lines,
    }
end

local A_LUA = { '-- head', 'local x = 1', '', 'return x' }
local FILES = {
    ['a.lua'] = A_LUA,
    ['doc.md'] = { '```lua', 'x', '```' },
}

-- Stored in this order; the export sorts them.
local FIXTURE = {
    {
        id = '1',
        scope = 'review',
        body = 'Overall fine\r\nbut tidy up\n\n',
        anchor = { side = 'new' },
        outdated = false,
    },
    {
        id = '2',
        scope = 'range',
        body = 'Rename it',
        anchor = anchor('a.lua', 1, 3, { 'local x = 1', '', 'return x' }),
        outdated = false,
    },
    {
        id = '3',
        scope = 'line',
        body = 'Why removed?',
        anchor = anchor('a.lua', 9, 9, { 'old line' }, 'old'),
        outdated = false,
    },
    {
        id = '4',
        scope = 'line',
        body = 'Stale',
        anchor = anchor('a.lua', 5, 5, { 'gone' }),
        outdated = false,
    },
    {
        id = '5',
        scope = 'file',
        body = 'Needs tests',
        anchor = { path = 'a.lua', side = 'new' },
        outdated = false,
    },
    {
        id = '6',
        scope = 'range',
        body = 'Fix\r\nthis',
        anchor = anchor('doc.md', 1, 3, { '```lua\r', 'x', '```' }),
        outdated = false,
    },
    {
        id = '7',
        scope = 'line',
        body = 'Both',
        anchor = anchor('b.lua', 3, 3, { 'was' }, 'old'),
        outdated = true,
    },
}

---@param annotations table[]
---@param order? string[]
---@param versions? table<string, table<string, string[]>> lines by version, then path; `FILES` as the worktree by default
---@param since? IterChangesBase
---@return string
local function text(annotations, order, versions, since)
    versions = versions or { worktree = FILES }

    return export.text(annotations, {
        intro = INTRO,
        order = order,
        lines_of = function(path, version)
            return (versions[version] or {})[path]
        end,
        since = since,
    })
end

local T = new_set()

T['text'] = new_set()

T['text']['lists a fixture store in exact text'] = function()
    eq(
        text(FIXTURE, { 'doc.md', 'a.lua' }),
        joined(vim.list_extend(opening(7), {
            '1. `doc.md:1-3`',
            '   ````markdown',
            '   ```lua',
            '   x',
            '   ```',
            '   ````',
            '   Fix',
            '   this',
            '2. `a.lua` (file)',
            '   Needs tests',
            '3. `a.lua:2-4`',
            '   ```lua',
            '   local x = 1',
            '',
            '   return x',
            '   ```',
            '   Rename it',
            '4. `a.lua:5` (outdated)',
            '   ```lua',
            '   gone',
            '   ```',
            '   Stale',
            '5. `a.lua:9` (old side)',
            '   ```lua',
            '   old line',
            '   ```',
            '   Why removed?',
            '6. `b.lua:3` (old side, outdated)',
            '   ```lua',
            '   was',
            '   ```',
            '   Both',
            '7. Review',
            '   Overall fine',
            '   but tidy up',
        }))
    )
end

T['text']['quotes only the words of a passage and names line and column'] = function()
    local passage = anchor('a.lua', 2, 2, { 'local x = 1' })
    passage.start_col = 6
    passage.end_col = 7
    passage.quote = 'x'

    local multi = anchor('a.lua', 2, 4, { 'local x = 1', '', 'return x' })
    multi.start_col = 6
    multi.end_col = 6
    multi.quote = 'x = 1\n\nreturn'

    eq(
        text({
            { id = 'p', scope = 'line', body = 'Name it', anchor = passage },
            { id = 'q', scope = 'range', body = 'Merge', anchor = multi },
        }),
        joined(vim.list_extend(opening(2), {
            '1. `a.lua:2:7`',
            '   ```lua',
            '   x',
            '   ```',
            '   Name it',
            '2. `a.lua:2:7`',
            '   ```lua',
            '   x = 1',
            '',
            '   return',
            '   ```',
            '   Merge',
        }))
    )
end

T['text']['counts the column in characters'] = function()
    local passage = anchor('a.lua', 1, 1, { 'äöü xyz' })
    passage.start_col = 7
    passage.end_col = 10
    passage.quote = 'xyz'

    local out = text(
        { { id = 'p', scope = 'line', body = 'Hm', anchor = passage } },
        nil,
        { worktree = { ['a.lua'] = { 'äöü xyz' } } }
    )

    eq(out:find('\n1. `a.lua:1:5`\n', 1, true) ~= nil, true)
end

T['text']['moves a passage with its words'] = function()
    local passage = anchor('a.lua', 1, 1, { 'x' })
    passage.start_col = 0
    passage.end_col = 1
    passage.quote = 'x'

    local out = text(
        { { id = 'p', scope = 'line', body = 'Hm', anchor = passage } },
        nil,
        { worktree = { ['a.lua'] = { 'first', 'a x b' } } }
    )

    eq(out:find('\n1. `a.lua:2:3`\n', 1, true) ~= nil, true)
end

T['text']['resolves an old-side annotation against its base'] = function()
    local annotations = {
        {
            id = 'moved',
            scope = 'line',
            body = 'Moved',
            anchor = anchor('a.lua', 9, 9, { 'old line' }, 'old'),
            outdated = true,
        },
        {
            id = 'gone',
            scope = 'line',
            body = 'Gone',
            anchor = anchor('b.lua', 3, 3, { 'was' }, 'old'),
            outdated = false,
        },
    }
    local out = text(annotations, nil, {
        worktree = FILES,
        HEAD = {
            ['a.lua'] = { 'one', 'old line' },
            ['b.lua'] = { 'one', 'two', 'three' },
        },
    })

    eq(out:find('\n1. `a.lua:2` (old side)\n', 1, true) ~= nil, true)
    eq(out:find('\n2. `b.lua:3` (old side, outdated)\n', 1, true) ~= nil, true)
end

T['text']['names the commit an old-side annotation against a base follows'] = function()
    local sha = string.rep('e5', 20)
    local a = anchor('a.lua', 2, 2, { 'old line' }, 'old')

    a.base = sha

    local out = text(
        { { id = 'x', scope = 'line', body = 'Why?', anchor = a } },
        nil,
        { worktree = FILES, [sha] = { ['a.lua'] = { 'one', 'old line' } } }
    )

    eq(out:find('\n1. `a.lua:2` (old side, e5e5e5e)\n', 1, true) ~= nil, true)
end

T['text']['has no carriage returns'] = function()
    eq(text(FIXTURE):find('\r', 1, true), nil)
end

T['text']['follows name order without a given order'] = function()
    local out = text(FIXTURE)

    eq(out:find('\n1. `a.lua` (file)\n', 1, true) ~= nil, true)
    eq(out:find('\n6. `doc.md:1-3`\n', 1, true) ~= nil, true)
end

T['text']['uses a fence longer than any backtick run in the code'] = function()
    local out = text({
        {
            id = 'x',
            scope = 'line',
            body = 'c',
            anchor = anchor('a.lua', 1, 1, { 'x = [=[ `````` ]=]' }),
            outdated = false,
        },
    })

    eq(
        out,
        joined(vim.list_extend(opening(1), {
            '1. `a.lua:1` (outdated)',
            '   ```````lua',
            '   x = [=[ `````` ]=]',
            '   ```````',
            '   c',
        }))
    )
end

T['text']['omits the language of an unknown filetype'] = function()
    local out = text({
        {
            id = 'x',
            scope = 'line',
            body = 'c',
            anchor = anchor('notes.zzzunknown', 1, 1, { 'a' }),
            outdated = false,
        },
    })

    eq(out:find('\n   ```\n   a\n   ```\n', 1, true) ~= nil, true)
end

T['text']['indents to the width of the item number'] = function()
    local annotations = {}

    for i = 1, 10 do
        table.insert(annotations, {
            id = tostring(i),
            scope = 'review',
            body = 'r' .. i .. '\nsecond',
            anchor = { side = 'new' },
            outdated = false,
        })
    end

    local lines = vim.split(text(annotations), '\n')

    eq(lines[#lines - 2], '10. Review')
    eq(lines[#lines - 1], '    r10')
    eq(lines[#lines], '    second')
end

T['text']['an empty store is only the opening'] = function()
    eq(text({}), joined(opening(0)))
end

T['text']['names a branch base by its merge-base'] = function()
    local since =
        { kind = 'branch', sha = string.rep('a1', 20), label = 'main' }
    local working = joined(opening(7))

    eq(
        text(FIXTURE, nil, nil, since),
        joined(opening(7, 'the changes since main (a1a1a1a)'))
            .. text(FIXTURE):sub(#working + 1)
    )
end

T['text']['names a picked commit base by the commit, which it includes'] = function()
    local since =
        { kind = 'commit', sha = string.rep('b2', 20), label = 'c3c3c3c' }

    eq(
        text({}, nil, nil, since),
        joined(opening(0, 'the changes from c3c3c3c'))
    )
end

T['text']['names a typed ref base as typed, with its commit'] = function()
    local since = { kind = 'rev', sha = string.rep('d4', 20), label = 'v1.0' }

    eq(
        text({}, nil, nil, since),
        joined(opening(0, 'the changes since v1.0 (d4d4d4d)'))
    )
end

T['text']['without a base names the working changes'] = function()
    eq(text(FIXTURE):find('since', 1, true), nil)
    eq(text({}, nil, nil, nil), joined(opening(0)))
end

T['text']['names the staged changes when the review listed only those'] = function()
    eq(
        export.text({}, {
            intro = INTRO,
            lines_of = function() end,
            only = 'staged',
        }),
        joined(opening(0, 'the staged changes'))
    )
end

T['text']['counts one annotation in the singular'] = function()
    local out = text({ FIXTURE[1] })

    eq(out:find('left 1 annotation. ', 1, true) ~= nil, true)
end

local MAIN = { kind = 'branch', sha = string.rep('a1', 20), label = 'main' }

T['approval'] = new_set()

T['approval']['names the base and notes the reviewed marks'] = function()
    eq(
        export.approval({
            approval = APPROVAL,
            since = MAIN,
            reviewed = { reviewed = 5, changed = 1, total = 7 },
        }),
        approval_text('the changes since main (a1a1a1a)', '5 of 7 files')
    )
end

T['approval']['names the working changes without a base'] = function()
    eq(
        export.approval({ approval = APPROVAL }),
        approval_text('the working changes')
    )
end

T['approval']['names the staged changes when the review listed only those'] = function()
    eq(
        export.approval({ approval = APPROVAL, only = 'staged' }),
        approval_text('the staged changes')
    )
end

T['approval']['leaves the note out when every file is reviewed'] = function()
    eq(
        export.approval({
            approval = APPROVAL,
            reviewed = { reviewed = 3, changed = 0, total = 3 },
        }),
        approval_text('the working changes')
    )
end

T['approval']['counts one file in the singular'] = function()
    eq(
        export.approval({
            approval = APPROVAL,
            reviewed = { reviewed = 0, changed = 0, total = 1 },
        }),
        approval_text('the working changes', '0 of 1 file')
    )
end

---@param annotations table[]
---@param reviewed? IterReviewedSummary
---@return IterHandBack
local function hand_back(annotations, reviewed)
    return export.hand_back({
        annotations = annotations,
        intro = INTRO,
        approval = APPROVAL,
        lines_of = function(path, version)
            return version == 'worktree' and FILES[path] or nil
        end,
        since = MAIN,
        reviewed = reviewed,
    })
end

T['hand_back'] = new_set()

T['hand_back']['with annotations is the feedback with their count'] = function()
    eq(hand_back(FIXTURE, { reviewed = 1, changed = 0, total = 4 }), {
        kind = 'feedback',
        text = text(FIXTURE, nil, nil, MAIN),
        count = #FIXTURE,
        annotations = FIXTURE,
    })
end

T['hand_back']['without annotations is the approval with the files left'] = function()
    eq(hand_back({}, { reviewed = 1, changed = 1, total = 4 }), {
        kind = 'approval',
        text = approval_text(
            'the changes since main (a1a1a1a)',
            '1 of 4 files'
        ),
        count = 3,
        annotations = {},
    })
end

T['hand_back']['names the staged changes in the feedback and the approval'] = function()
    local function staged(annotations)
        return export.hand_back({
            annotations = annotations,
            intro = INTRO,
            approval = APPROVAL,
            lines_of = function() end,
            only = 'staged',
        })
    end

    eq(
        staged(FIXTURE).text:find('reviewed the staged changes in', 1, true)
            ~= nil,
        true
    )
    eq(staged({}).text, approval_text('the staged changes'))
end

T['hand_back']['without annotations or reviewed marks counts nothing left'] = function()
    eq(hand_back({}), {
        kind = 'approval',
        text = approval_text('the changes since main (a1a1a1a)'),
        count = 0,
        annotations = {},
    })
end

T['hand_back']['without files or annotations is nothing'] = function()
    eq(hand_back({}, { reviewed = 0, changed = 0, total = 0 }), {
        kind = 'none',
        text = '',
        count = 0,
        annotations = {},
    })
end

T['hand_back']['without files is still feedback with annotations'] = function()
    eq(
        hand_back(FIXTURE, { reviewed = 0, changed = 0, total = 0 }).kind,
        'feedback'
    )
end

T['hand_back_kind()'] = function()
    local none = { reviewed = 0, changed = 0, total = 0 }
    local some = { reviewed = 0, changed = 0, total = 2 }

    eq(export.hand_back_kind(2, none), 'feedback')
    eq(export.hand_back_kind(0, some), 'approval')
    eq(export.hand_back_kind(0, none), 'none')
    eq(export.hand_back_kind(0, nil), 'approval')
end

-- A child Neovim in a temporary repository, its clipboard, notices and echoes
-- caught.
local child_hooks = {
    hooks = {
        pre_case = function()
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
                _G.clip = {}
                vim.g.clipboard = {
                    name = 'test',
                    copy = {
                        ['+'] = function(lines) _G.clip = lines end,
                        ['*'] = function(lines) _G.clip = lines end,
                    },
                    paste = {
                        ['+'] = function() return { _G.clip, 'l' } end,
                        ['*'] = function() return { _G.clip, 'l' } end,
                    },
                }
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
        end,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
}

T['yank'] = new_set(child_hooks)

local function seed()
    child.lua([[
        local store = require('iter.store')
        local root = vim.fn.getcwd()
        assert(store.put_annotation(root, {
            scope = 'review',
            body = 'Overall fine',
            anchor = { side = 'new' },
        }))
        assert(store.put_annotation(root, {
            scope = 'line',
            body = 'Why this?',
            anchor = {
                path = 'a.lua', side = 'new', start_line = 2, end_line = 2,
                lines = { 'two new' },
            },
        }))
    ]])
end

local EXPECTED = joined(vim.list_extend(opening(2), {
    '1. `a.lua:2`',
    '   ```lua',
    '   two new',
    '   ```',
    '   Why this?',
    '2. Review',
    '   Overall fine',
    '',
}))

---@return integer
local function stored_count()
    return child.lua_get(
        [[#require('iter.store').load(vim.fn.getcwd()).annotations]]
    )
end

---@return string[]
local function notes()
    return vim.tbl_map(function(note)
        return note[1]
    end, child.lua_get('_G.notes'))
end

local function open_review()
    H.open(child)
    helpers.wait_until(child, R .. [[.view:is_shown()]])
end

local function expect_copied()
    eq(child.fn.getreg('+'), EXPECTED)
    eq(child.fn.getreg('"'), EXPECTED)
    eq(
        child.lua_get('_G.echoes'),
        { 'Copied 2 annotations. Clear them? [y/N]' }
    )
end

T['yank']['Y in the drawer copies all and clears on y'] = function()
    seed()
    open_review()
    child.type_keys('Y')
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[#require('iter.store').load(vim.fn.getcwd()).annotations == 0]]
    )
    expect_copied()
    eq(child.lua_get(R .. [[:is_open()]]), true)
end

T['yank']['n keeps the annotations'] = function()
    seed()
    open_review()
    child.type_keys('Y')
    child.type_keys('n')
    helpers.wait_until(child, [[#_G.echoes == 1 and vim.fn.mode() == 'n']])
    expect_copied()
    eq(stored_count(), 2)
end

T['yank']['Enter keeps the annotations'] = function()
    seed()
    open_review()
    child.type_keys('Y')
    child.type_keys('<CR>')
    helpers.wait_until(child, [[#_G.echoes == 1 and vim.fn.mode() == 'n']])
    eq(stored_count(), 2)
end

T['yank']['Esc keeps the annotations'] = function()
    seed()
    open_review()
    child.type_keys('Y')
    child.type_keys('<Esc>')
    helpers.wait_until(child, [[#_G.echoes == 1 and vim.fn.mode() == 'n']])
    expect_copied()
    eq(stored_count(), 2)
end

T['yank']['Y in the diff pane works'] = function()
    seed()
    open_review()
    child.type_keys('<CR>')
    helpers.wait_until(
        child,
        [[vim.api.nvim_get_current_win() == ]] .. R .. [[.diff_win]]
    )
    child.type_keys('Y')
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[#require('iter.store').load(vim.fn.getcwd()).annotations == 0]]
    )
    expect_copied()
end

T['yank']['clearing refreshes the review'] = function()
    seed()
    open_review()
    child.type_keys('Y')
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[not table.concat(vim.api.nvim_buf_get_lines(]]
            .. R
            .. [[.tree.buf, 0, -1, false), '\n'):find('✎', 1, true)]]
    )
end

T['yank']['clears only the annotations that were copied'] = function()
    seed()
    child.lua_notify([[require('iter').yank()]])
    helpers.wait_until(child, [[#_G.echoes == 1]])
    assert(require('iter.store').put_annotation(repo, {
        scope = 'review',
        body = 'Late',
        anchor = { side = 'new' },
    }))
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[#require('iter.store').load(vim.fn.getcwd()).annotations == 1]]
    )
    eq(
        child.lua_get(
            [[require('iter.store').load(vim.fn.getcwd()).annotations[1].body]]
        ),
        'Late'
    )
end

T['yank']['copies and clears annotations queued under a held lock'] = function()
    seed()
    child.lua([[
        local store = require('iter.store')
        local root = vim.fn.getcwd()
        local lock = assert(store.path(root)) .. '.lock'
        vim.fn.writefile({ 'another instance' }, lock)
        assert(store.put_annotation(root, {
            scope = 'line',
            body = 'Queued',
            anchor = {
                path = 'a.lua', side = 'new', start_line = 1, end_line = 1,
                lines = { 'one' },
            },
        }))
    ]])
    eq(stored_count(), 2)
    child.lua_notify([[require('iter').yank()]])
    helpers.wait_until(child, [[#_G.echoes == 1]])
    eq(child.fn.getreg('+'):find('Queued', 1, true) ~= nil, true)
    eq(
        child.lua_get('_G.echoes'),
        { 'Copied 3 annotations. Clear them? [y/N]' }
    )
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[#require('iter.store').cached(vim.fn.getcwd(), true).annotations == 0]]
    )
    child.lua([[
        vim.uv.fs_unlink(require('iter.store').path(vim.fn.getcwd()) .. '.lock')
    ]])
end

--- The id of the stored annotation with `body`.
---@param body string
---@return string
local function id_of(body)
    return child.lua_get(
        [[(function(body)
            for _, a in ipairs(require('iter.store').load(vim.fn.getcwd()).annotations) do
                if a.body == body then
                    return a.id
                end
            end
        end)(...)]],
        { body }
    )
end

T['yank']['ids copies only those annotations and asks about one'] = function()
    seed()
    child.lua_notify(
        [[require('iter').yank({ ids = { ... } })]],
        { id_of('Why this?') }
    )
    helpers.wait_until(child, [[#_G.echoes == 1]])
    eq(child.lua_get('_G.echoes'), { 'Copied 1 annotation. Clear it? [y/N]' })
    eq(child.fn.getreg('+'):find('Why this?', 1, true) ~= nil, true)
    eq(child.fn.getreg('+'):find('Overall fine', 1, true), nil)
    child.type_keys('n')
    helpers.wait_until(child, [[vim.fn.mode() == 'n']])
    eq(stored_count(), 2)
end

T['yank']['ids removes only those annotations on y'] = function()
    seed()
    child.lua_notify(
        [[require('iter').yank({ ids = { ... } })]],
        { id_of('Why this?') }
    )
    helpers.wait_until(child, [[#_G.echoes == 1]])
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[#require('iter.store').load(vim.fn.getcwd()).annotations == 1]]
    )
    eq(
        child.lua_get(
            [[require('iter.store').load(vim.fn.getcwd()).annotations[1].body]]
        ),
        'Overall fine'
    )
end

T['yank']['ids that match nothing warn'] = function()
    seed()
    child.lua([[require('iter').yank({ ids = {} })]])
    eq(notes(), { '[iter] No annotations to copy' })
    eq(child.lua_get('_G.echoes'), {})
    eq(child.fn.getreg('"'), '')
    eq(stored_count(), 2)
end

T['yank']['the API works without a review'] = function()
    seed()
    child.lua_notify([[require('iter').yank()]])
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[#require('iter.store').load(vim.fn.getcwd()).annotations == 0]]
    )
    expect_copied()
end

T['yank']['warns when there is nothing to copy'] = function()
    open_review()
    child.type_keys('y')
    helpers.wait_until(child, [[#_G.notes == 1]])
    eq(notes(), { '[iter] No annotations to copy' })
    eq(child.lua_get('_G.echoes'), {})
    eq(child.fn.getreg('"'), '')
    eq(child.fn.getreg('+'), '')
    eq(child.fn.mode(), 'n')
end

T['yank']['the API warns outside a repository'] = function()
    local dir = vim.fn.resolve(vim.fn.tempname())
    vim.fn.mkdir(dir, 'p')
    child.cmd('cd ' .. vim.fn.fnameescape(dir))
    child.lua([[require('iter').yank()]])
    eq(notes(), { '[iter] Not inside a git repository' })
end

T['yank']['uses the configured intro'] = function()
    child.lua(
        [[require('iter').setup({ export = { intro = 'Check these.' } })]]
    )
    seed()
    child.lua_notify([[require('iter').yank()]])
    child.type_keys('n')
    helpers.wait_until(child, [[#_G.echoes == 1 and vim.fn.mode() == 'n']])
    eq(
        child.fn
            .getreg('"')
            :find('left 2 annotations. Check these.\n\n1. `a.lua:2`', 1, true)
            ~= nil,
        true
    )
end

T['yank']['always clears without asking'] = function()
    child.lua([[require('iter').setup({ export = { clear = 'always' } })]])
    seed()
    child.lua([[require('iter').yank()]])
    eq(child.fn.getreg('"'), EXPECTED)
    eq(child.lua_get('_G.echoes'), { 'Copied and cleared 2 annotations' })
    eq(stored_count(), 0)
end

T['yank']['never keeps them without asking'] = function()
    child.lua([[require('iter').setup({ export = { clear = 'never' } })]])
    seed()
    child.lua([[require('iter').yank()]])
    eq(child.fn.getreg('"'), EXPECTED)
    eq(child.lua_get('_G.echoes'), { 'Copied 2 annotations' })
    eq(stored_count(), 2)
end

T['hand back'] = new_set(child_hooks)

T['hand back']['H in the tree copies the feedback and clears on y'] = function()
    seed()
    open_review()
    child.type_keys('H')
    child.type_keys('y')
    helpers.wait_until(
        child,
        [[#require('iter.store').load(vim.fn.getcwd()).annotations == 0]]
    )
    expect_copied()
end

T['hand back']['H without annotations copies the approval'] = function()
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])

    local approval = approval_text('the working changes', '0 of 1 file') .. '\n'

    eq(child.fn.getreg('+'), approval)
    eq(child.fn.getreg('"'), approval)
    eq(child.lua_get('_G.echoes'), { 'Copied the approval' })
end

T['hand back']['copies nothing without files or annotations'] = function()
    local kind = child.lua_get([[require('iter.export').copy_hand_back({
            root = vim.fn.getcwd(),
            config = require('iter').config,
            reviewed = { reviewed = 0, changed = 0, total = 0 },
        }).kind]])

    eq(kind, 'none')
    eq(child.fn.getreg('"'), '')
    eq(
        notes(),
        { '[iter] Nothing to hand back: no changes and no annotations' }
    )
    eq(child.lua_get('_G.echoes'), {})
end

T['hand back']['H uses the configured approval'] = function()
    child.lua(
        [[require('iter').setup({ export = { approval = 'Looks good.' } })]]
    )
    open_review()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])
    eq(
        child.fn.getreg('"'):find('approved them. Looks good.\n', 1, true)
            ~= nil,
        true
    )
end

local function enter_diff()
    child.type_keys('<CR>')
    helpers.wait_until(
        child,
        [[vim.api.nvim_get_current_win() == ]] .. R .. [[.diff_win]]
    )
end

T['hand back']["H in the diff pane is Vim's own"] = function()
    open_review()
    enter_diff()
    child.type_keys('H')

    eq(child.fn.maparg('H', 'n'), '')
    eq(child.lua_get('_G.echoes'), {})
    eq(child.fn.getreg('"'), '')
end

T['hand back']['a key set for the diff pane leaves the count out once reviewed'] = function()
    child.lua(
        [[require('iter').setup({ keys = { diff = { hand_back = 'H' } } })]]
    )
    open_review()
    child.type_keys('r')
    helpers.wait_until(child, R .. [[.reviewed['a.lua'] == 'reviewed']])
    enter_diff()
    child.type_keys('H')
    helpers.wait_until(child, [[#_G.echoes == 1]])
    eq(child.fn.getreg('"'), approval_text('the working changes') .. '\n')
end

T['hand back']['H in the annotations window copies the feedback'] = function()
    seed()
    open_review()
    child.lua([[require('iter').annotations()]])
    helpers.wait_until(
        child,
        [[vim.bo.filetype == 'iter' and vim.api.nvim_buf_get_name(0):find('annotate', 1, true) ~= nil]]
    )
    child.type_keys('H')
    child.type_keys('n')
    helpers.wait_until(child, [[#_G.echoes == 1 and vim.fn.mode() == 'n']])
    expect_copied()
    eq(stored_count(), 2)
end

return T
