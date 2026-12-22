local document = require('iter.diff.document')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

--- A file diff stub on `side` with a header and `count` context rows.
---@param path string
---@param side IterSide
---@param count integer
---@return IterFileDiff
local function file(path, side, count)
    local rows = { { kind = 'header', text = path } }

    for i = 1, count do
        table.insert(
            rows,
            { kind = 'context', text = path .. i, old = i, new = i }
        )
    end

    return {
        path = path,
        side = side,
        code = 'M',
        raw = {},
        hunks = {},
        rows = rows,
        binary = false,
        stat = { add = 0, del = 0 },
    }
end

--- `a.txt` (2 rows after its header), `b.txt` (1) and `a.txt` staged (3).
---@return IterDocument
local function three()
    return document.build({
        { file = file('a.txt', 'unstaged', 2) },
        { file = file('b.txt', 'unstaged', 1), new_follows = true },
        { file = file('a.txt', 'staged', 3) },
    })
end

local T = new_set()

T['build()'] = new_set()

T['build()']['one file takes one line per row and no separator'] = function()
    local doc = document.build({ { file = file('a.txt', 'unstaged', 2) } })

    eq(#doc.rows, 3)
    eq(doc.rows[1].kind, 'header')
    eq(doc.sections[1].first, 1)
    eq(doc.sections[1].last, 3)
    eq(doc.sections[1].key, 'unstaged\0a.txt')
end

T['build()']['puts one blank line between files'] = function()
    local doc = three()

    eq(
        vim.tbl_map(function(row)
            return row.text
        end, doc.rows),
        {
            'a.txt',
            'a.txt1',
            'a.txt2',
            '',
            'b.txt',
            'b.txt1',
            '',
            'a.txt',
            'a.txt1',
            'a.txt2',
            'a.txt3',
        }
    )
    eq(doc.rows[4].kind, 'blank')
    eq(
        vim.tbl_map(function(section)
            return { section.first, section.last }
        end, doc.sections),
        { { 1, 3 }, { 5, 6 }, { 8, 11 } }
    )
    eq(doc.sections[2].new_follows, true)
end

T['build()']['the rows are the model rows themselves'] = function()
    local a = file('a.txt', 'unstaged', 2)
    local doc = document.build({
        { file = a },
        { file = file('b.txt', 'unstaged', 1) },
    })

    eq(rawequal(doc.rows[2], a.rows[2]), true)
    eq(rawequal(doc.sections[1].file, a), true)
end

T['build()']['no entries give an empty document'] = function()
    local doc = document.build({})

    eq(doc.sections, {})
    eq(doc.rows, {})
    eq(doc.lines, {})
end

T['at()'] = new_set()

T['at()']['maps a line to its section and model row'] = function()
    local doc = three()
    local section, row, index = document.at(doc, 9)

    eq(section and section.key, 'staged\0a.txt')
    eq(row, 2)
    eq(index, 3)

    section, row, index = document.at(doc, 5)
    eq({ section and section.file.path, row, index }, { 'b.txt', 1, 2 })
end

T['at()']['a separator belongs to the file above it, without a row'] = function()
    local section, row, index = document.at(three(), 7)

    eq(section and section.file.path, 'b.txt')
    eq(row, nil)
    eq(index, 2)
end

T['at()']['a line outside the document maps to nothing'] = function()
    eq({ document.at(three(), 12) }, {})
    eq({ document.at(three(), 0) }, {})
end

T['line_of()'] = new_set()

T['line_of()']['is the inverse of at()'] = function()
    local doc = three()

    for lnum, line in ipairs(doc.lines) do
        if line.row ~= nil then
            eq(document.line_of(doc, line.section, line.row), lnum)
        end
    end
end

T['line_of()']['a row outside its section has no line'] = function()
    local doc = three()

    eq(document.line_of(doc, 2, 3), nil)
    eq(document.line_of(doc, 2, 0), nil)
    eq(document.line_of(doc, 4, 1), nil)
end

T['find()'] = new_set()

T['find()']['tells the sides of one path apart'] = function()
    local doc = three()

    eq(document.find(doc, 'unstaged\0a.txt'), 1)
    eq(document.find(doc, 'staged\0a.txt'), 3)
    eq(
        document.find(doc, document.key({ side = 'staged', path = 'b.txt' })),
        nil
    )
end

T['sections_in()'] = new_set()

T['sections_in()']['lists the sections a line range touches'] = function()
    local doc = three()

    eq(document.sections_in(doc, 1, 11), { 1, 2, 3 })
    eq(document.sections_in(doc, 2, 3), { 1 })
    eq(document.sections_in(doc, 4, 4), { 1 })
    eq(document.sections_in(doc, 6, 8), { 2, 3 })
    eq(document.sections_in(doc, 12, 20), {})
end

--- A file diff stub with one hunk: a context line, `dels` deleted and
--- `adds` added lines, a context line.
---@param dels string[]
---@param adds string[]
---@return IterFileDiff
local function changed(dels, adds)
    local rows = {
        { kind = 'header', text = 'c.txt' },
        { kind = 'hunk', text = '@@', hunk = 1 },
        { kind = 'context', text = 'top', old = 1, new = 1, hunk = 1 },
    }

    for i, text in ipairs(dels) do
        table.insert(rows, { kind = 'del', text = text, old = i + 1, hunk = 1 })
    end

    for i, text in ipairs(adds) do
        table.insert(rows, { kind = 'add', text = text, new = i + 1, hunk = 1 })
    end

    table.insert(rows, {
        kind = 'context',
        text = 'bottom',
        old = #dels + 2,
        new = #adds + 2,
        hunk = 1,
    })

    return {
        path = 'c.txt',
        side = 'unstaged',
        code = 'M',
        raw = {},
        hunks = {},
        rows = rows,
        binary = false,
        stat = { add = #adds, del = #dels },
    }
end

--- Both sides of `doc` as `old | new` texts, `~` for a filler row.
---@param doc IterDocument
---@return string[]
local function sides(doc)
    local result = {}

    for lnum, row in ipairs(doc.rows) do
        local old = doc.old_rows[lnum]

        table.insert(
            result,
            (old.kind == 'filler' and '~' or old.text)
                .. ' | '
                .. (row.kind == 'filler' and '~' or row.text)
        )
    end

    return result
end

T['split_lines()'] = new_set()

T['split_lines()']['puts paired rows on one line, an unpaired one beside a filler'] = function()
    local diff = changed(
        { 'local a = 1', 'local b = 1' },
        { 'local a = 2', 'local b = 2', 'c = 4' }
    )

    eq(document.split_lines(diff.rows), {
        { old = 1, new = 1 },
        { old = 2, new = 2 },
        { old = 3, new = 3 },
        { old = 4, new = 6 },
        { old = 5, new = 7 },
        { new = 8 },
        { old = 9, new = 9 },
    })
end

T['split_lines()']['an add paired after unpaired adds keeps row order'] = function()
    local diff = changed({ 'local b = 2' }, { 'print("x")', 'local b = 3' })

    eq(document.split_lines(diff.rows), {
        { old = 1, new = 1 },
        { old = 2, new = 2 },
        { old = 3, new = 3 },
        { new = 5 },
        { old = 4, new = 6 },
        { old = 7, new = 7 },
    })
end

--- Image rows: the old side's label and `old` cells, then the new side's
--- label and `new` cells, either side left out at 0.
---@param old integer
---@param new integer
---@return IterDiffRow[]
local function image_rows(old, new)
    local rows = { { kind = 'header', text = 'a.png' } }

    for _, side in ipairs({ 'old', 'new' }) do
        local count = side == 'old' and old or new

        if count > 0 then
            table.insert(rows, { kind = 'image', side = side, text = side })

            for cell = 1, count do
                table.insert(
                    rows,
                    { kind = 'image', side = side, cell = cell, text = '' }
                )
            end
        end
    end

    return rows
end

T['split_lines()']['puts the old image left of the new one, row by row'] = function()
    eq(document.split_lines(image_rows(2, 3)), {
        { old = 1, new = 1 },
        { old = 2, new = 5 },
        { old = 3, new = 6 },
        { old = 4, new = 7 },
        { new = 8 },
    })
end

T['split_lines()']['an added image faces fillers'] = function()
    eq(document.split_lines(image_rows(0, 2)), {
        { old = 1, new = 1 },
        { new = 2 },
        { new = 3 },
        { new = 4 },
    })
end

T['build() split'] = new_set()

T['build() split']['aligns both sides with filler rows'] = function()
    local doc = document.build({
        { file = changed({ 'x = 1', 'y = 1', 'gone' }, { 'x = 2', 'y = 2' }) },
    }, 'split')

    eq(doc.layout, 'split')
    eq(#doc.old_rows, #doc.rows)
    eq(sides(doc), {
        'c.txt | c.txt',
        '@@ | @@',
        'top | top',
        'x = 1 | x = 2',
        'y = 1 | y = 2',
        'gone | ~',
        'bottom | bottom',
    })
end

T['build() split']['more adds than dels put fillers on the old side'] = function()
    local doc = document.build({
        { file = changed({ 'x = 1' }, { 'x = 2', 'z = 3', 'w = 4' }) },
    }, 'split')

    eq(sides(doc), {
        'c.txt | c.txt',
        '@@ | @@',
        'top | top',
        'x = 1 | x = 2',
        '~ | z = 3',
        '~ | w = 4',
        'bottom | bottom',
    })
end

T['build() split']['every model row lands on one line and maps back'] = function()
    local a = changed({ 'x = 1', 'gone' }, { 'x = 2' })
    local b = changed({}, { 'new' })
    local doc = document.build({ { file = a }, { file = b } }, 'split')

    eq(#doc.old_rows, #doc.rows)
    eq(doc.rows[7].kind, 'blank')
    eq(doc.old_rows[7].kind, 'blank')

    for index, section in ipairs(doc.sections) do
        for row, model_row in ipairs(section.file.rows) do
            local lnum = assert(document.line_of(doc, index, row))
            local side = model_row.kind == 'del' and 'old' or 'new'
            local _, at_row, at_index = document.at(doc, lnum, side)

            eq({ at_index, at_row }, { index, row })
        end
    end

    eq({ doc.sections[2].first, doc.sections[2].last }, { 8, 12 })
end

T['build() split']['at() on a filler gives the row of the other side'] = function()
    local doc = document.build({
        { file = changed({ 'x = 1', 'gone' }, { 'x = 2' }) },
    }, 'split')
    local _, old_row = document.at(doc, 5, 'old')
    local _, new_row = document.at(doc, 5, 'new')
    local _, row = document.at(doc, 4)

    eq(doc.rows[5].kind, 'filler')
    eq({ old_row, new_row, row }, { 5, 5, 6 })
end

T['build() split']['a deleted line with word emphasis faces its pair'] = function()
    local diff = changed(
        { 'print("start")', 'local b = 2', 'local c = 5' },
        { 'local b = 3', 'return b', 'local c = 6' }
    )

    require('iter.diff.words').annotate(diff.rows)

    local doc = document.build({ { file = diff } }, 'split')
    local faced = 0

    for _, line in ipairs(doc.lines) do
        local del = line.old and diff.rows[line.old]

        if del and del.kind == 'del' and del.pair ~= nil then
            eq(line.new, del.pair)
            faced = faced + 1
        end
    end

    eq(faced, 2)
end

T['rows_in()'] = new_set()

T['rows_in()']['takes the rows of each line, of one side when given'] = function()
    local doc = document.build({
        { file = changed({ 'x = 1', 'y = 1' }, { 'x = 2', 'y = 2' }) },
    }, 'split')

    -- Line 5 holds the second del and the second add: no first add.
    eq(document.rows_in(doc, 5, 5), { 5, 7 })
    eq(document.rows_in(doc, 4, 5, 'old'), { 4, 5 })
    eq(document.rows_in(doc, 4, 6, 'new'), { 6, 7, 8 })
    eq(document.rows_in(doc, 3, 3, 'old'), { 3 })
end

T['rows_in()']['takes the rows of each line in the unified layout'] = function()
    local doc = three()

    eq(document.rows_in(doc, 2, 3), { 2, 3 })
    eq(document.rows_in(doc, 3, 4), { 3 })
    eq(document.rows_in(doc, 4, 4), {})
end

--- A file diff stub from a row spec after its header: `h` a hunk row, `c`
--- context, `d` deleted and `a` added rows of the hunk above, `r` revealed
--- context, which belongs to no hunk.
---@param spec string
---@param path? string
---@return IterFileDiff
local function spec_file(spec, path)
    local rows = { { kind = 'header', text = path or 'f' } }
    local old, new, hunk = 0, 0, 0

    for char in spec:gmatch('.') do
        if char == 'h' then
            hunk = hunk + 1
            table.insert(rows, { kind = 'hunk', text = '@@', hunk = hunk })
        else
            local row = {
                kind = ({ c = 'context', r = 'context', d = 'del', a = 'add' })[char],
                text = char .. (#rows + 1),
                hunk = char ~= 'r' and hunk or nil,
            }

            if char ~= 'a' then
                old = old + 1
                row.old = old
            end

            if char ~= 'd' then
                new = new + 1
                row.new = new
            end

            table.insert(rows, row)
        end
    end

    return {
        path = path or 'f',
        side = 'unstaged',
        code = 'M',
        raw = {},
        hunks = {},
        rows = rows,
        binary = false,
        stat = { add = 0, del = 0 },
    }
end

--- An image file stub with `old` and `new` cell rows.
---@param old integer
---@param new integer
---@return IterFileDiff
local function image_file(old, new)
    local diff = spec_file('', 'a.png')

    diff.rows = image_rows(old, new)
    diff.binary = true

    return diff
end

T['split_lines() packed'] = new_set()

T['split_lines() packed']['moves each side of a hunk up, fillers at its end'] = function()
    local diff = spec_file('hcdaac')

    eq(document.split_lines(diff.rows, true), {
        { old = 1, new = 1 },
        { old = 2, new = 2 },
        { old = 3, new = 3 },
        { old = 4, new = 5 },
        { old = 7, new = 6 },
        { new = 7 },
    })
end

T['split_lines() packed']['keeps revealed context and the next hunk level'] = function()
    local diff = spec_file('hcacrrhcdc')

    eq(document.split_lines(diff.rows, true), {
        { old = 1, new = 1 },
        { old = 2, new = 2 },
        { old = 3, new = 3 },
        { old = 5, new = 4 },
        { new = 5 },
        { old = 6, new = 6 },
        { old = 7, new = 7 },
        { old = 8, new = 8 },
        { old = 9, new = 9 },
        { old = 10, new = 11 },
        { old = 11 },
    })
end

T['split_lines() packed']['an added file faces fillers as unpacked'] = function()
    local diff = spec_file('haa')

    eq(document.split_lines(diff.rows, true), document.split_lines(diff.rows))
    eq(document.split_lines(diff.rows, true)[3], { new = 3 })
end

T['split_lines() packed']['an image file pairs as unpacked'] = function()
    eq(
        document.split_lines(image_rows(2, 3), true),
        document.split_lines(image_rows(2, 3))
    )
end

T['build() packed'] = new_set()

T['build() packed']['packs the split layout only when asked'] = function()
    local entries = { { file = spec_file('hcdaac') } }
    local packed = document.build(entries, 'split', true)

    eq(packed.packed, true)
    eq(document.build(entries, 'split').packed, false)
    eq(document.build(entries, 'unified', true).packed, false)
    eq(sides(packed), {
        'f | f',
        '@@ | @@',
        'c3 | c3',
        'd4 | a5',
        'c7 | a6',
        '~ | c7',
    })
end

T['build() packed']['a collapsed file keeps its header alone'] = function()
    local doc = document.build({
        { file = spec_file('hcdaac'), collapsed = true },
        { file = spec_file('hcac', 'g') },
    }, 'split', true)

    eq(sides(doc), {
        'f | f',
        ' | ',
        'g | g',
        '@@ | @@',
        'c3 | c3',
        'c5 | a4',
        '~ | c5',
    })
end

T['line_of() per side'] = new_set()

T['line_of() per side']['finds a context row on each side of a packed hunk'] = function()
    local doc =
        document.build({ { file = spec_file('hcdaac') } }, 'split', true)

    eq(document.line_of(doc, 1, 7, 'old'), 5)
    eq(document.line_of(doc, 1, 7, 'new'), 6)
    eq(document.line_of(doc, 1, 7), 6)
    eq(document.line_of(doc, 1, 4, 'old'), 4)
    eq(document.line_of(doc, 1, 4), 4)
    eq(document.line_of(doc, 1, 6, 'new'), 5)
end

T['line_of() per side']['a row has no line on a side that lacks it'] = function()
    local packed =
        document.build({ { file = spec_file('hcdaac') } }, 'split', true)
    local split = document.build({ { file = spec_file('hcdaac') } }, 'split')
    local unified = document.build({ { file = spec_file('hcdaac') } })

    for _, doc in ipairs({ packed, split }) do
        eq(document.line_of(doc, 1, 4, 'new'), nil)
        eq(document.line_of(doc, 1, 5, 'old'), nil)
        eq(document.line_of(doc, 1, 6, 'old'), nil)
        eq(document.line_of(doc, 1, 4), document.line_of(doc, 1, 4, 'old'))
    end

    eq(document.line_of(unified, 1, 4, 'new'), 4)
    eq(document.line_of(unified, 1, 5, 'old'), 5)
end

T['line_of() per side']['is the inverse of at() on each side'] = function()
    local doc = document.build({
        { file = spec_file('hcdaachdcrr') },
        { file = spec_file('haa', 'g') },
    }, 'split', true)

    for lnum, line in ipairs(doc.lines) do
        for _, side in ipairs({ 'old', 'new' }) do
            if line[side] ~= nil then
                eq(document.line_of(doc, line.section, line[side], side), lnum)
            end
        end
    end
end

T['line_of() per side']['gives the same line on both sides unpacked'] = function()
    local doc = document.build({ { file = spec_file('hcdaac') } }, 'split')

    for _, row in ipairs({ 1, 2, 3, 7 }) do
        eq(
            document.line_of(doc, 1, row, 'old'),
            document.line_of(doc, 1, row, 'new')
        )
    end
end

T['side_at()'] = new_set()

T['side_at()']['names the side of the row at() gives'] = function()
    local entries = {
        { file = spec_file('hcdaac') },
        { file = spec_file('hcac', 'g') },
    }
    local packed = document.build(entries, 'split', true)

    eq(packed.old_rows[6].kind, 'filler')
    eq(document.side_at(packed, 6, 'old'), 'new')
    eq(select(2, document.at(packed, 6, 'old')), packed.lines[6].new)
    eq(document.side_at(packed, 6, 'new'), 'new')
    eq(document.side_at(packed, 5, 'old'), 'old')
    eq(document.side_at(packed, 4, 'new'), 'new')
    eq(document.side_at(packed, 6), nil)

    -- The blank line between the files has no row on either side.
    eq(packed.lines[7].row, nil)
    eq(document.side_at(packed, 7, 'old'), 'old')

    eq(document.side_at(document.build(entries), 4, 'old'), 'old')
end

--- The runs of changed lines, read from the rows themselves: a line with an
--- added row, or a deleted one on either side.
---@param doc IterDocument
---@return integer[][]
local function line_runs(doc)
    local runs, current = {}, nil

    for lnum, row in ipairs(doc.rows) do
        local old = doc.old_rows and doc.old_rows[lnum]

        if
            row.kind == 'add'
            or row.kind == 'del'
            or (old ~= nil and old.kind == 'del')
        then
            if current == nil then
                current = { lnum, lnum }
                table.insert(runs, current)
            end

            current[2] = lnum
        else
            current = nil
        end
    end

    return runs
end

--- Entries with every kind of row: changes in two hunks, revealed context,
--- an image, a collapsed file and an added one.
---@return IterDocEntry[]
local function mixed()
    return {
        { file = spec_file('hcdaachdcrrhcac', 'a') },
        { file = image_file(2, 3) },
        { file = spec_file('hcdc', 'b'), collapsed = true },
        { file = spec_file('haaa', 'c') },
        { file = changed({ 'x = 1', 'y = 1' }, { 'x = 2', 'z', 'y = 2' }) },
    }
end

T['changes'] = new_set()

T['changes']['span the runs of changed lines in both layouts'] = function()
    for _, layout in ipairs({ 'unified', 'split' }) do
        local doc = document.build(mixed(), layout)

        eq(
            vim.tbl_map(function(change)
                return { change.first, change.last }
            end, doc.changes),
            line_runs(doc)
        )
    end
end

T['changes']['know their section and the lines of each side'] = function()
    local doc = document.build({
        { file = spec_file('hcdaac') },
        { file = spec_file('hcdc', 'g') },
    }, 'split')

    -- The del pairs with the second add, so the first add faces a filler.
    eq(doc.changes, {
        {
            section = 1,
            nth = 1,
            first = 4,
            last = 5,
            old_first = 5,
            old_last = 5,
            new_first = 4,
            new_last = 5,
            old_origin = 3,
            new_origin = 3,
        },
        {
            section = 2,
            nth = 1,
            first = 11,
            last = 11,
            old_first = 11,
            old_last = 11,
            old_origin = 10,
            new_origin = 10,
        },
    })
end

T['changes']['take each side from its own lines in the unified layout'] = function()
    local doc = document.build({ { file = spec_file('hcdaac') } })

    eq(doc.changes, {
        {
            section = 1,
            nth = 1,
            first = 4,
            last = 6,
            old_first = 4,
            old_last = 4,
            new_first = 5,
            new_last = 6,
            old_origin = 3,
            new_origin = 3,
        },
    })
end

T['changes']['in a packed hunk, each side takes its own lines'] = function()
    local doc =
        document.build({ { file = spec_file('hcacdac') } }, 'split', true)

    eq(sides(doc), {
        'f | f',
        '@@ | @@',
        'c3 | c3',
        'c5 | a4',
        'd6 | c5',
        'c8 | a7',
        '~ | c8',
    })
    eq(doc.changes, {
        {
            section = 1,
            nth = 1,
            first = 4,
            last = 4,
            new_first = 4,
            new_last = 4,
            old_origin = 3,
            new_origin = 3,
        },
        {
            section = 1,
            nth = 2,
            first = 5,
            last = 6,
            old_first = 5,
            old_last = 5,
            new_first = 6,
            new_last = 6,
            old_origin = 4,
            new_origin = 5,
        },
    })
end

T['changes']['an added run has no old lines, context separates runs'] = function()
    local added = document.build({ { file = spec_file('hcaaac') } }, 'split')
    local two = document.build({ { file = spec_file('hcdcac') } }, 'split')

    eq(#added.changes, 1)
    eq({ added.changes[1].first, added.changes[1].last }, { 4, 6 })
    eq(added.changes[1].old_first, nil)
    eq({ added.changes[1].new_first, added.changes[1].new_last }, { 4, 6 })
    eq(#two.changes, 2)
    eq(two.changes[1].new_first, nil)
    eq(two.changes[2].old_first, nil)
end

T['changes']['a document without changes has none'] = function()
    eq(three().changes, {})
    eq(document.build({ { file = image_file(2, 3) } }, 'split').changes, {})
end

T['changes']['are counted per file, a collapsed file has none'] = function()
    for _, layout in ipairs({ 'unified', 'split' }) do
        for _, pack in ipairs({ false, true }) do
            local doc = document.build({
                { file = spec_file('hcdcachdc', 'a') },
                { file = spec_file('hcdc', 'b'), collapsed = true },
                { file = image_file(2, 3) },
                { file = spec_file('haa', 'c') },
            }, layout, pack)

            eq(
                vim.tbl_map(function(section)
                    return section.change_count
                end, doc.sections),
                { 3, 0, 0, 1 }
            )
            eq(
                vim.tbl_map(function(change)
                    return { change.section, change.nth }
                end, doc.changes),
                { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 4, 1 } }
            )
        end
    end
end

T['span()'] = new_set()

T['span()']['spans both sides, unpacked and unified'] = function()
    local doc = document.build({ { file = spec_file('hcdaac') } }, 'split')

    eq({ document.span(doc, doc.changes[1], 'old') }, { 4, 5 })
    eq({ document.span(doc, doc.changes[1], 'new') }, { 4, 5 })
    eq({ document.span(doc, doc.changes[1]) }, { 4, 5 })
end

T['span()']['packed, takes the side, its origin where it has no lines'] = function()
    local doc =
        document.build({ { file = spec_file('hcacdac') } }, 'split', true)
    local insertion, change = doc.changes[1], doc.changes[2]

    eq({ document.span(doc, insertion, 'old') }, { 3, 3 })
    eq({ document.span(doc, insertion, 'new') }, { 4, 4 })
    eq({ document.span(doc, insertion) }, { 4, 4 })
    eq({ document.span(doc, change, 'old') }, { 5, 5 })
    eq({ document.span(doc, change, 'new') }, { 6, 6 })
end

T['change_at()'] = new_set()

T['change_at()']['finds the change of a line, nil outside'] = function()
    local doc = document.build({ { file = spec_file('hcdcac') } }, 'split')

    eq(document.change_at(doc, 4), doc.changes[1])
    eq(document.change_at(doc, 6), doc.changes[2])
    eq(document.change_at(doc, 5), nil)
    eq(document.change_at(doc, 1), nil)
end

T['change_at()']['packed, finds a change on the side the line is on'] = function()
    local doc =
        document.build({ { file = spec_file('hcacdac') } }, 'split', true)

    eq(document.change_at(doc, 3, 'old'), doc.changes[1])
    eq(document.change_at(doc, 3, 'new'), nil)
    eq(document.change_at(doc, 4, 'new'), doc.changes[1])
    eq(document.change_at(doc, 4, 'old'), nil)
    eq(document.change_at(doc, 5, 'old'), doc.changes[2])
    eq(document.change_at(doc, 6, 'new'), doc.changes[2])
end

T['collapsed'] = new_set()

--- `three()` with `b.txt` collapsed, in `layout`.
---@param layout? IterDocLayout
---@return IterDocument
local function collapsed_b(layout)
    return document.build({
        { file = file('a.txt', 'unstaged', 2) },
        { file = file('b.txt', 'unstaged', 1), collapsed = true },
        { file = file('a.txt', 'staged', 3) },
    }, layout)
end

T['collapsed']['a collapsed section takes its header row alone'] = function()
    local doc = collapsed_b()

    eq(
        vim.tbl_map(function(row)
            return row.text
        end, doc.rows),
        {
            'a.txt',
            'a.txt1',
            'a.txt2',
            '',
            'b.txt',
            '',
            'a.txt',
            'a.txt1',
            'a.txt2',
            'a.txt3',
        }
    )
    eq(doc.sections[2].collapsed, true)
    eq({ doc.sections[2].first, doc.sections[2].last }, { 5, 5 })
    eq({ doc.sections[3].first, doc.sections[3].last }, { 7, 10 })
    eq(doc.sections[1].collapsed, nil)
end

T['collapsed']['at() and line_of() map the header only'] = function()
    local doc = collapsed_b()
    local section, row, index = document.at(doc, 5)

    eq({ section.key, row, index }, { 'unstaged\0b.txt', 1, 2 })
    eq(document.line_of(doc, 2, 1), 5)
    eq(document.line_of(doc, 2, 2), nil)
    eq(document.line_of(doc, 3, 2), 8)

    local _, _, sep = document.at(doc, 6)
    eq(sep, 2)
    eq(document.sections_in(doc, 5, 6), { 2 })
end

T['collapsed']['the split layout shows the header on both sides'] = function()
    local doc = collapsed_b('split')

    eq(#doc.old_rows, #doc.rows)
    eq(doc.rows[5].kind, 'header')
    eq(doc.old_rows[5].kind, 'header')
    eq(doc.lines[5], { section = 2, row = 1, old = 1, new = 1 })
    eq(document.line_of(doc, 2, 2), nil)
    eq(document.rows_in(doc, 5, 5), { 1 })
    eq(doc.sections[3].first, 7)
end

T['collapsed']['a document built from sections keeps them collapsed'] = function()
    local doc = collapsed_b()
    local split = document.build(doc.sections, 'split')
    local back = document.build(split.sections)

    eq(split.sections[2].collapsed, true)
    eq(#split.rows, 10)
    eq(back.sections[2].collapsed, true)
    eq(#back.rows, 10)
end

return T
