local render = require('iter.ui.render')
local review_tree = require('iter.ui.review_tree')
local tree = require('iter.ui.tree')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

---@type IterReviewTree?
local page
---@type integer?
local origin

---@param path string
---@param side? IterSide
---@return IterChange
local function change(path, side)
    return { path = path, side = side or 'unstaged', code = 'M' }
end

--- A tree page of `items` with a one-line header and one hint line; each
--- selected node lands in `selected`, each selected footer item in
--- `extras`.
---@param items IterChange[]
---@param selected? (IterTreeDir|IterTreeFile)[]
---@param footer? fun(width: integer): IterRenderLine[], table<integer, any>
---@param extras? any[]
---@return IterReviewTree
local function new_page(items, selected, footer, extras)
    page = review_tree.new({
        footer = footer,
        view = 'tree',
        padding = { left = 1, right = 2 },
        keys = { help = { '?' } },
        handlers = { help = function() end },
        header = function()
            return { render.line(' Title') }
        end,
        decorate = function()
            return {}
        end,
        hints = function()
            return { { { 'help', 'help' } } }
        end,
        on_select = function(node, extra)
            if node ~= nil then
                table.insert(selected or {}, node)
            else
                table.insert(extras or {}, extra)
            end
        end,
    })
    page.root = tree.build(items)

    return page
end

---@return string[]
local function lines()
    return vim.tbl_map(function(line)
        return (line:gsub('%s+$', ''))
    end, vim.api.nvim_buf_get_lines(assert(page).buf, 0, -1, false))
end

local T = new_set({
    hooks = {
        pre_case = function()
            origin = vim.api.nvim_get_current_buf()
        end,
        post_case = function()
            if origin ~= nil and vim.api.nvim_buf_is_valid(origin) then
                vim.api.nvim_win_set_buf(0, origin)
            end

            if page ~= nil then
                page:close()
                page = nil
            end
        end,
    },
})

T['render'] = new_set()

T['render']['the header, a blank line, the rows, then the hints on the last lines'] = function()
    local p = new_page({ change('a.txt'), change('lua/x.lua') })

    p:render(30, 9)

    eq(lines(), {
        ' Title',
        '',
        ' ▾ lua/',
        '   M x.lua',
        ' M a.txt',
        '',
        '',
        '',
        ' ? help',
    })
    eq(vim.tbl_count(p.items), 3)
    eq(p.items[3].node.path, 'lua/')
    eq(p.items[5].node.path, 'a.txt')
end

T['render']['hints follow the rows when the page fits exactly'] = function()
    local p = new_page({ change('a.txt') })

    p:render(30, 4)

    eq(lines(), { ' Title', '', ' M a.txt', ' ? help' })
end

T['render']['a blank line keeps the hints apart when the rows overflow'] = function()
    local p = new_page({ change('a.txt'), change('b.txt'), change('c.txt') })

    p:render(30, 4)

    eq(lines(), {
        ' Title',
        '',
        ' M a.txt',
        ' M b.txt',
        ' M c.txt',
        '',
        ' ? help',
    })
end

T['render']['an empty tree reads Working tree clean'] = function()
    local p = new_page({})

    p:render(30, 5)

    eq(lines()[3], ' Working tree clean')
    eq(vim.tbl_count(p.items), 0)
end

T['rows'] = new_set()

T['rows']['line_of and nearest find rows'] = function()
    local p = new_page({ change('a.txt'), change('lua/x.lua') })

    p:render(30, 9)

    eq(p:line_of('lua/x.lua'), 4)
    eq(p:line_of('missing'), nil)
    eq(p:nearest(1, 1), 3)
    eq(p:nearest(9, -1), 5)
    eq(p:nearest(9, 1), 5)
end

T['rows']['on_cursor snaps to a row and tells which node it is on'] = function()
    local selected = {}
    local p = new_page({ change('a.txt'), change('lua/x.lua') }, selected)

    p:render(30, 9)
    vim.api.nvim_win_set_buf(0, p.buf)
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    p:on_cursor(1, 1)

    eq(vim.api.nvim_win_get_cursor(0)[1], 3)
    eq(p.lnum, 3)
    eq(selected[1].path, 'lua/')
    eq(p:node().kind, 'dir')
    eq(p:file(), nil)

    vim.api.nvim_win_set_cursor(0, { 8, 0 })
    p:on_cursor(8, 3)

    eq(p.lnum, 5)
    eq(p:file().path, 'a.txt')
end

T['rows']['toggle closes a compacted directory, open_to opens it'] = function()
    local p = new_page({ change('lua/iter/x.lua'), change('b.txt') })

    p:render(30, 9)

    local dir = p.items[3].node --[[@as IterTreeDir]]

    eq(dir.name, 'lua/iter/')
    p:toggle(dir)
    p:render(30, 9)
    eq(lines()[3], ' ▸ lua/iter/')
    eq(p:line_of('lua/iter/x.lua'), nil)

    p:open_to('lua/iter/x.lua')
    p:render(30, 9)
    eq(p:line_of('lua/iter/x.lua'), 4)

    p:toggle(dir)
    p:toggle(dir)
    p:render(30, 9)
    eq(lines()[3], ' ▾ lua/iter/')
end

T['rows']['parent is the directory above, nil at the top'] = function()
    local p = new_page({ change('lua/x.lua'), change('b.txt') })

    p:render(30, 9)

    local file = p.items[4].node

    eq(p:parent(file).path, 'lua/')
    eq(p:parent(p.items[5].node), nil)
    eq(p:parent(p.items[3].node), nil)
end

T['rows']['fold toggles, collapses and expands directories'] = function()
    local p = new_page({ change('lua/x.lua'), change('b.txt') })

    p:render(30, 9)

    -- Lines: 3 `lua/`, 4 `x.lua`, 5 `b.txt`.
    p.lnum = 4

    local dir = p:fold('collapse')

    eq(dir and dir.path, 'lua/')
    eq(p.collapsed['lua/'], true)

    p:render(30, 9)
    p.lnum = 3

    eq(p:fold('collapse').path, 'lua/')
    eq(p.collapsed['lua/'], true)
    eq(p:fold('expand').path, 'lua/')
    eq(p.collapsed['lua/'], nil)
    eq(p:fold('toggle').path, 'lua/')
    eq(p.collapsed['lua/'], true)

    p:render(30, 9)
    p.lnum = 4

    eq(p:node().path, 'b.txt')
    eq(p:fold('collapse'), nil)
    eq(p:fold('expand'), nil)

    p.lnum = 1

    eq(p:fold('toggle'), nil)
end

T['rows']['fold toggle on a file closes its directory'] = function()
    local p = new_page({ change('lua/x.lua'), change('b.txt') })

    p:render(30, 9)
    p.lnum = 4

    eq(p:fold('toggle').path, 'lua/')
    eq(p.collapsed['lua/'], true)

    p:render(30, 9)
    p.lnum = 4

    eq(p:node().path, 'b.txt')
    eq(p:fold('toggle'), nil)
end

T['rows']['fold collapse_all and expand_all fold every directory'] = function()
    local p = new_page({
        change('docs/a.md'),
        change('lua/iter/ui/x.lua'),
        change('lua/iter/y.lua'),
        change('b.txt'),
    })

    p:render(30, 12)
    p.lnum = p:line_of('lua/iter/ui/x.lua') --[[@as integer]]

    eq(p:fold('collapse_all').path, 'lua/iter/')

    p:render(30, 12)
    eq(
        vim.list_slice(lines(), 3, 5),
        { ' ▸ docs/', ' ▸ lua/iter/', ' M b.txt' }
    )

    -- The directories inside are closed too.
    p.lnum = 4
    p:fold('expand')
    p:render(30, 12)
    eq(vim.list_slice(lines(), 3, 7), {
        ' ▸ docs/',
        ' ▾ lua/iter/',
        '   ▸ ui/',
        '   M y.lua',
        ' M b.txt',
    })

    p.lnum = 7
    eq(p:fold('expand_all').path, 'b.txt')
    p:render(30, 12)
    eq(p.collapsed, {})
    eq(#p.rows, 7)

    p.lnum = p:line_of('b.txt') --[[@as integer]]
    eq(p:fold('collapse_all').path, 'b.txt')

    -- Off the rows, the directories fold all the same.
    p.lnum = 1
    eq(p:fold('expand_all'), nil)
    eq(p.collapsed, {})
end

T['rows']['a partly staged path is one row'] = function()
    local p = new_page({ change('a.txt'), change('a.txt', 'staged') })

    p:render(30, 6)

    eq(vim.tbl_count(p.items), 1)
    eq(#p.items[3].node.items, 2)
    eq(p.items[3].node.stage, 'partly')
end

T['footer'] = new_set()

--- A footer of a title and two items, `c1` and `c2`.
---@return IterRenderLine[], table<integer, any>
local function footer()
    return {
        render.line(' Recent'),
        render.line(' c1'),
        render.line(' c2'),
    }, { [2] = 'c1', [3] = 'c2' }
end

T['footer']['sits above the hints at the bottom while the rows fit'] = function()
    local p = new_page({ change('a.txt') }, nil, footer)

    p:render(30, 9)

    eq(lines(), {
        ' Title',
        '',
        ' M a.txt',
        '',
        '',
        ' Recent',
        ' c1',
        ' c2',
        ' ? help',
    })
    eq(p.extras, { [7] = 'c1', [8] = 'c2' })
    eq(vim.tbl_count(p.items), 1)
end

T['footer']['a blank line keeps it apart when the rows overflow'] = function()
    local p = new_page({ change('a.txt'), change('b.txt') }, nil, footer)

    p:render(30, 6)

    eq(lines(), {
        ' Title',
        '',
        ' M a.txt',
        ' M b.txt',
        '',
        ' Recent',
        ' c1',
        ' c2',
        ' ? help',
    })
    eq(p.extras, { [7] = 'c1', [8] = 'c2' })
end

T['footer']['shows below a clean tree'] = function()
    local p = new_page({}, nil, footer)

    p:render(30, 8)

    eq(lines(), {
        ' Title',
        '',
        ' Working tree clean',
        '',
        ' Recent',
        ' c1',
        ' c2',
        ' ? help',
    })
    eq(p:nearest(1, 1), 6)
end

T['footer']['the cursor snaps onto its items and on_select gets them'] = function()
    local selected, extras = {}, {}
    local p = new_page({ change('a.txt') }, selected, footer, extras)

    p:render(30, 9)
    vim.api.nvim_win_set_buf(0, p.buf)

    eq(p:nearest(4, 1), 7)
    eq(p:nearest(9, -1), 8)

    vim.api.nvim_win_set_cursor(0, { 6, 0 })
    p:on_cursor(6, 3)

    eq(vim.api.nvim_win_get_cursor(0)[1], 7)
    eq(extras, { 'c1' })
    eq(p:extra(), 'c1')
    eq(p:node(), nil)
    eq(p:file(), nil)
    eq(p:line_of('a.txt'), 3)

    vim.api.nvim_win_set_cursor(0, { 5, 0 })
    p:on_cursor(5, 7)

    eq(p.lnum, 3)
    eq(p:extra(), nil)
    eq(p:file().path, 'a.txt')
    eq(#selected, 1)
end

T['columns'] = new_set()

local LONG = 'a_rather_long_file_name_for_the_tree.lua'
-- Gutter, letter and space, the name, the right padding.
local LONG_COLUMNS = 1 + 2 + #LONG + 2

--- A page listing one file, on an editor of `columns`.
---@param columns integer
---@return IterReviewTree
local function long_page(columns)
    vim.o.columns = columns

    local fitted = review_tree.new({
        view = 'tree',
        padding = { left = 1, right = 2 },
        keys = {},
        handlers = {},
        header = function()
            return {}
        end,
        decorate = function()
            return {}
        end,
        hints = function()
            return {}
        end,
        on_select = function() end,
    })

    fitted.root = tree.build({
        { path = LONG, side = 'unstaged', code = 'M' },
    })

    return fitted
end

---@param review table
---@param diff? table
---@return table
local function options(review, diff)
    return {
        review = vim.tbl_extend(
            'force',
            { tree_width = 'auto', tree_min_width = 34, tree_max_width = 60 },
            review
        ),
        diff = vim.tbl_extend(
            'force',
            { layout = 'unified', split_breakpoint = 120 },
            diff or {}
        ),
    }
end

T['columns']['auto fits the longest name'] = function()
    local columns = vim.o.columns
    local fitted = long_page(200)

    eq(fitted:columns(options({}), 200), LONG_COLUMNS)
    fitted:close()
    vim.o.columns = columns
end

T['columns']['auto stays at the minimum with short names'] = function()
    local columns = vim.o.columns
    local fitted = long_page(200)

    eq(fitted:columns(options({ tree_min_width = 60 }), 200), 60)
    fitted:close()
    vim.o.columns = columns
end

T['columns']['auto stops at half the editor'] = function()
    local columns = vim.o.columns
    local fitted = long_page(80)

    eq(fitted:columns(options({}), 80), 40)
    fitted:close()
    vim.o.columns = columns
end

T['columns']['auto stops at tree_max_width on a wide editor'] = function()
    local columns = vim.o.columns
    local fitted = long_page(300)

    fitted.root = tree.build({
        { path = string.rep('a', 80) .. '.lua', side = 'unstaged', code = 'M' },
    })

    eq(fitted:columns(options({}), 300), 60)
    eq(fitted:columns(options({ tree_max_width = 50 }), 300), 50)

    vim.o.columns = columns
end

T['columns']['tree_min_width beats tree_max_width'] = function()
    local columns = vim.o.columns
    local fitted = long_page(300)

    eq(
        fitted:columns(
            options({ tree_min_width = 70, tree_max_width = 50 }),
            300
        ),
        70
    )

    vim.o.columns = columns
end

T['columns']['half the editor beats the minimum'] = function()
    local columns = vim.o.columns
    local fitted = long_page(50)

    eq(fitted:columns(options({}), 50), 25)
    fitted:close()
    vim.o.columns = columns
end

T['columns']['a number is fixed'] = function()
    local columns = vim.o.columns
    local fitted = long_page(200)

    eq(fitted:columns(options({ tree_width = 20 }), 200), 20)
    fitted:close()
    vim.o.columns = columns
end

T['columns']["under diff 'auto' leaves the diff the split layout"] = function()
    local columns = vim.o.columns
    local fitted = long_page(200)

    -- 160 shared, less the separator and the breakpoint.
    eq(fitted:columns(options({}, { layout = 'auto' }), 160), 39)
    fitted:close()
    vim.o.columns = columns
end

T['columns']["under diff 'auto' a diff unified at the least doesn't limit it"] = function()
    local columns = vim.o.columns
    local fitted = long_page(200)

    eq(fitted:columns(options({}, { layout = 'auto' }), 140), LONG_COLUMNS)
    fitted:close()
    vim.o.columns = columns
end

T['counts_shown'] = new_set()

T['counts_shown']['follows the option until toggled, then holds the choice'] = function()
    package.loaded['iter.ui.review_tree'] = nil

    local fresh = require('iter.ui.review_tree')
    local shown = { review = { tree_counts = true } }
    local hidden = { review = { tree_counts = false } }

    eq(fresh.counts_shown(shown), true)
    eq(fresh.counts_shown(hidden), false)

    fresh.toggle_counts(shown)
    eq(fresh.counts_shown(shown), false)
    eq(fresh.counts_shown(hidden), false)

    fresh.toggle_counts(shown)
    eq(fresh.counts_shown(hidden), true)

    package.loaded['iter.ui.review_tree'] = review_tree
end

T['least_columns'] = new_set()

T['least_columns']['is the minimum under auto and the number otherwise'] = function()
    local columns = vim.o.columns

    vim.o.columns = 200
    eq(review_tree.least_columns(options({})), 34)
    eq(review_tree.least_columns(options({ tree_width = 50 })), 50)
    vim.o.columns = columns
end

T['collapse_done'] = new_set()

T['collapse_done']['closes a touched directory once all its files pass and returns it for a cursor inside'] = function()
    local p = new_page({
        change('a/one.txt'),
        change('a/two.txt'),
        change('b/keep.txt'),
    })
    local done = { ['a/one.txt'] = true }

    p:render(30, 10)
    p.lnum = assert(p:line_of('a/one.txt'))

    -- Still one undone file in a/.
    eq(
        p:collapse_done({ 'a/one.txt' }, function(file)
            return done[file.path] == true
        end),
        nil
    )
    eq(p.collapsed, {})

    -- Marking the last file closes a/ and returns it as cursor fallback.
    done['a/two.txt'] = true
    p.lnum = assert(p:line_of('a/two.txt'))

    local fallback = p:collapse_done({ 'a/two.txt' }, function(file)
        return done[file.path] == true
    end)

    eq(fallback and fallback.path, 'a/')
    eq(p.collapsed, { ['a/'] = true })
end

T['collapse_done']['closes nested directories bottom up and returns the outermost closed over the cursor'] = function()
    local p = new_page({
        change('bkt/rules/a.md'),
        change('bkt/rules/b.md'),
        change('bkt/SKILL.md'),
    })
    local done = { ['bkt/rules/a.md'] = true, ['bkt/rules/b.md'] = true }

    p:render(30, 10)
    p.lnum = assert(p:line_of('bkt/rules/b.md'))

    local inner = p:collapse_done({ 'bkt/rules/b.md' }, function(file)
        return done[file.path] == true
    end)

    eq(inner and inner.path, 'bkt/rules/')
    eq(p.collapsed, { ['bkt/rules/'] = true })

    p:render(30, 10)
    done['bkt/SKILL.md'] = true
    p.lnum = assert(p:line_of('bkt/SKILL.md'))

    local outer = p:collapse_done({ 'bkt/SKILL.md' }, function(file)
        return done[file.path] == true
    end)

    eq(outer and outer.path, 'bkt/')
    eq(p.collapsed, { ['bkt/rules/'] = true, ['bkt/'] = true })
end

T['collapse_done']['closes both nested and outer when marking the outer directory, and leaves cursor on outer'] = function()
    local p = new_page({
        change('bkt/rules/a.md'),
        change('bkt/SKILL.md'),
    })
    local paths = { 'bkt/rules/a.md', 'bkt/SKILL.md' }

    p:render(30, 10)
    p.lnum = assert(p:line_of('bkt/'))

    eq(
        p:collapse_done(paths, function()
            return true
        end),
        nil
    )
    eq(p.collapsed, { ['bkt/rules/'] = true, ['bkt/'] = true })

    -- With the cursor on the inner directory, fallback walks up to bkt/.
    p.collapsed = {}
    p:render(30, 10)
    p.lnum = assert(p:line_of('bkt/rules/'))

    local fallback = p:collapse_done(paths, function()
        return true
    end)

    eq(fallback and fallback.path, 'bkt/')
end

T['collapse_done']['handles compacted directory chains'] = function()
    local p = new_page({ change('a/b/x.txt') })

    p:render(30, 10)
    p.lnum = assert(p:line_of('a/b/x.txt'))

    local fallback = p:collapse_done({ 'a/b/x.txt' }, function()
        return true
    end)

    eq(fallback and fallback.path, 'a/b/')
    eq(p.collapsed, { ['a/b/'] = true })
end

T['collapse_done']['skips files where done returns nil and keeps directories with none open'] = function()
    local p = new_page({
        { path = 'only/sub/', side = 'unstaged', code = '?', dir = true },
        { path = 'mixed/sub/', side = 'unstaged', code = '?', dir = true },
        change('mixed/x.txt'),
    })

    p:render(30, 10)
    p.lnum = assert(p:line_of('mixed/x.txt'))

    local fallback = p:collapse_done(
        { 'only/sub/', 'mixed/x.txt' },
        function(file)
            if file.items[1].dir then
                return nil
            end

            return true
        end
    )

    eq(fallback and fallback.path, 'mixed/')
    eq(p.collapsed, { ['mixed/'] = true })
end

T['collapse_done']['leaves unrelated already-done directories open'] = function()
    local p = new_page({
        change('already/a.txt'),
        change('other/b.txt'),
    })

    p:render(30, 10)
    p.lnum = assert(p:line_of('other/b.txt'))

    p:collapse_done({ 'other/b.txt' }, function()
        return true
    end)

    eq(p.collapsed, { ['other/'] = true })
end

return T
