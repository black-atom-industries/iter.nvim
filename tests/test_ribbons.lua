local Surface = require('iter.graphics.surface')
local document = require('iter.diff.document')
local ribbons = require('iter.diff.ribbons')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

--- A document from a row spec: `c` context, `d` del, `a` add, in file order,
--- with `pack` one packed hunk.
---@param spec string
---@param pack? boolean
---@return IterDocument
local function doc_of(spec, pack)
    local rows = { { kind = 'header', text = 'f' } }
    local line = 0

    for kind in spec:gmatch('.') do
        line = line + 1

        local name = ({ c = 'context', d = 'del', a = 'add' })[kind]

        table.insert(rows, {
            kind = name,
            text = name .. line,
            old = kind ~= 'a' and line or nil,
            new = kind ~= 'd' and line or nil,
            hunk = pack and 1 or nil,
        })
    end

    ---@type any
    local file = { side = 'unstaged', path = 'f', rows = rows }

    return document.build({ { file = file } }, 'split', pack)
end

local function plain_top(lnum)
    return lnum - 1
end

local PALETTE = {
    add = { 0, 200, 0 },
    del = { 200, 0, 0 },
    add_active = { 0, 250, 0 },
    del_active = { 250, 0, 0 },
}

local T = new_set()

--- A change of lines `first` to `last`, all on the new side.
---@param first integer
---@param last integer
---@return IterDocChange
local function added(first, last)
    return {
        section = 1,
        first = first,
        last = last,
        new_first = first,
        new_last = last,
        old_origin = first - 1,
        new_origin = first - 1,
    }
end

T['shapes()'] = new_set()

T['shapes()']['an added chunk starts from a point on the left'] = function()
    local chunks = { added(5, 7) }
    local shape = ribbons.shapes(chunks, 20, plain_top, 1, 20)[1]

    eq(shape.kind, 'add')
    eq({ shape.lt, shape.lb, shape.rt, shape.rb }, { 4, 4, 4, 7 })
    eq(shape.left_empty, true)
    eq(shape.right_empty, false)
end

T['shapes()']['a same-size change is a straight band'] = function()
    local chunks = doc_of('cdac').changes
    local shape = ribbons.shapes(chunks, 20, plain_top, 1, 20)[1]

    eq(shape.kind, 'change')
    eq(shape.lt, shape.rt)
    eq(shape.lb, shape.rb)
end

T['shapes()']['the point sits under the origin of its own side'] = function()
    local chunk = added(6, 6)

    chunk.old_origin = 3

    local shape = ribbons.shapes({ chunk }, 20, plain_top, 1, 20)[1]

    eq({ shape.lt, shape.lb, shape.rt, shape.rb }, { 3, 3, 5, 6 })
end

T['shapes()']['keeps a change whose origin alone is in view'] = function()
    -- A packed deletion after 30 added lines: its old line sits far above
    -- the spot on the new side.
    local deleted = {
        section = 1,
        first = 5,
        last = 5,
        old_first = 5,
        old_last = 5,
        old_origin = 4,
        new_origin = 34,
    }
    local shapes = ribbons.shapes({ deleted }, 20, function(lnum)
        return lnum - 20
    end, 20, 40)

    eq(#shapes, 1)
    eq({ shapes[1].lt, shapes[1].lb, shapes[1].rt, shapes[1].rb }, {
        -15,
        -14,
        15,
        15,
    })
end

T['shapes()']['an annotation above moves the band by its rows'] = function()
    local chunks = { added(5, 5) }
    local shape = ribbons.shapes(chunks, 20, function(lnum)
        return lnum <= 4 and lnum - 1 or lnum + 1
    end, 1, 20)[1]

    -- The point stays under line 4, the band starts below the annotation.
    eq({ shape.lt, shape.rt, shape.rb }, { 4, 6, 7 })
end

T['shapes()']['keeps a chunk sloping off the edge, drops the far ones'] = function()
    local chunks = { added(2, 3), added(9, 12), added(40, 41) }
    local shapes = ribbons.shapes(chunks, 10, function(lnum)
        return lnum - 8
    end, 8, 17)

    eq(#shapes, 1)
    eq(shapes[1].rt, 1)
end

T['shapes()']['marks the active chunk'] = function()
    local chunks = doc_of('cdcac').changes
    local shapes = ribbons.shapes(chunks, 20, plain_top, 1, 20, chunks[2])

    eq(shapes[1].active, false)
    eq(shapes[2].active, true)
end

T['paint()'] = new_set()

T['paint()']['a change fades from red to green'] = function()
    local surface = Surface.new(100, 80)

    ribbons.paint(surface, {
        {
            kind = 'change',
            active = false,
            lt = 1,
            lb = 2,
            rt = 1,
            rb = 2,
            left_empty = false,
            right_empty = false,
        },
    }, {}, PALETTE, 20)

    local left, right = surface:pixel(1, 30), surface:pixel(98, 30)

    eq(left[4], 255)
    eq(right[4], 255)
    eq(left[1] > 190 and left[2] < 10, true)
    eq(right[2] > 190 and right[1] < 10, true)
    eq(surface:pixel(50, 10)[4], 0)
    eq(surface:pixel(50, 50)[4], 0)
end

T['paint()']['an added band narrows to a line on the left'] = function()
    local surface = Surface.new(100, 180)

    ribbons.paint(surface, {
        {
            kind = 'add',
            active = false,
            lt = 1,
            lb = 1,
            rt = 1,
            rb = 8,
            left_empty = true,
            right_empty = false,
        },
    }, {}, PALETTE, 20)

    eq(surface:pixel(0, 100)[4], 0)
    eq(surface:pixel(99, 100)[2] > 190, true)
    eq(surface:pixel(99, 100)[4] > 200, true)
end

T['paint()']['the active chunk takes the stronger tint'] = function()
    local surface = Surface.new(100, 80)

    ribbons.paint(surface, {
        {
            kind = 'add',
            active = true,
            lt = 1,
            lb = 2,
            rt = 1,
            rb = 2,
            left_empty = false,
            right_empty = false,
        },
    }, {}, PALETTE, 20)

    eq(surface:pixel(50, 30), { 0, 250, 0, 255 })
end

--- A band of added lines from line 2 to line 3 on the right, its point at
--- the bottom of line 1 on the left.
---@return IterRibbonShape
local function added_point()
    return {
        kind = 'add',
        active = false,
        lt = 2,
        lb = 2,
        rt = 2,
        rb = 3,
        left_empty = true,
        right_empty = false,
    }
end

T['paint()']['a point ends on the row edge'] = function()
    local surface = Surface.new(100, 112)

    -- Rows of 28 pixels: the thin end is 2 pixels thick.
    ribbons.paint(surface, { added_point() }, {}, PALETTE, 28)

    eq(surface:pixel(0, 53)[4], 0)
    eq(surface:pixel(0, 54)[4] > 200, true)
    eq(surface:pixel(0, 55)[4] > 200, true)
    -- Only the slope's first samples spill below the edge.
    eq(surface:pixel(0, 56)[4] < 10, true)
    eq(surface:pixel(0, 57)[4], 0)
end

T['paint()']['the thin line is whole pixels at the same rows in the cover and the ribbon'] = function()
    for row = 10, 48 do
        local cover, ribbon = Surface.new(1, 4 * row), Surface.new(100, 4 * row)

        ribbons.paint(cover, {}, {
            { y = 1, color = { 4, 5, 6 }, line = true },
        }, PALETTE, row)
        ribbons.paint(ribbon, { added_point() }, {}, PALETTE, row)

        local bottom = 2 * row
        local thickness = math.max(1, math.floor(row / 14 + 0.5))
        local solid = {}

        for y = 0, 4 * row - 1 do
            if cover:pixel(0, y)[4] == 255 then
                table.insert(solid, y)
            end
        end

        eq({ row, solid[1], #solid }, { row, bottom - thickness, thickness })
        eq({ row, solid[#solid] }, { row, bottom - 1 })
        eq({ row, cover:pixel(0, bottom)[4] }, { row, 0 })

        for _, y in ipairs(solid) do
            eq({ row, y, ribbon:pixel(0, y)[4] >= 250 }, { row, y, true })
        end

        eq({ row, ribbon:pixel(0, bottom)[4] < 10 }, { row, true })
        eq({ row, ribbon:pixel(0, solid[1] - 1)[4] < 10 }, { row, true })
    end

    -- A Rex row of 43 pixels: the line is 3 pixels.
    local surface = Surface.new(1, 172)

    ribbons.paint(surface, {}, {
        { y = 1, color = { 4, 5, 6 }, line = true },
    }, PALETTE, 43)
    eq({ surface:pixel(0, 82)[4], surface:pixel(0, 83)[4] }, { 0, 255 })
    eq({ surface:pixel(0, 85)[4], surface:pixel(0, 86)[4] }, { 255, 0 })
end

T['paint()']['an added band starts in the thin line colour'] = function()
    local surface = Surface.new(100, 112)
    local palette = vim.tbl_extend('force', PALETTE, {
        add_line = { 0, 100, 0 },
        del_line = { 100, 0, 0 },
    })

    ribbons.paint(surface, { added_point() }, {}, palette, 28)

    -- Each pixel column takes the share at its middle.
    eq(math.abs(surface:pixel(0, 54)[2] - 100) <= 1, true)
    eq(math.abs(surface:pixel(99, 70)[2] - 200) <= 1, true)
end

T['paint()']["a line band runs along its row's bottom edge"] = function()
    local surface = Surface.new(20, 112)

    ribbons.paint(surface, {}, {
        { y = 1, color = { 4, 5, 6 }, line = true },
    }, PALETTE, 28)

    eq(surface:pixel(10, 53)[4], 0)
    eq(surface:pixel(10, 54), { 4, 5, 6, 255 })
    eq(surface:pixel(10, 55), { 4, 5, 6, 255 })
    eq(surface:pixel(10, 56)[4], 0)
    eq(surface:pixel(10, 40)[4], 0)
end

T['paint()']['bands fill their row, rules a thin line'] = function()
    local surface = Surface.new(20, 80)

    ribbons.paint(surface, {}, {
        { y = 0, color = { 1, 2, 3 } },
        { y = 2, color = { 4, 5, 6 }, rule = true },
    }, PALETTE, 20)

    eq(surface:pixel(10, 10), { 1, 2, 3, 255 })
    eq(surface:pixel(10, 30)[4], 0)
    eq(surface:pixel(10, 49), { 4, 5, 6, 255 })
    eq(surface:pixel(10, 42)[4], 0)
end

T['gutter cover_bands()'] = new_set()

T['gutter cover_bands()']['paints the old side rows, the cursor line included'] = function()
    local graphics = require('iter.graphics')
    local Gutter = require('iter.diff.gutter')
    local colors = {
        IterDiffHeader = 0x010101,
        IterDiffDelete = 0x020202,
        IterDiffDeleteCursor = 0x030303,
        CursorLine = 0x040404,
    }

    for name, bg in pairs(colors) do
        vim.api.nvim_set_hl(0, name, { bg = bg })
    end

    local gutter = Gutter.new(vim.api.nvim_get_current_win())

    -- Lines: the header, context, the deleted line, context, context.
    gutter:set_document(doc_of('cdcc'), 3)

    ---@return table<string, integer[]>
    local function bands()
        local out = {}

        for _, band in
            ipairs(gutter:cover_bands(1, 5, function(lnum)
                return lnum - 1
            end))
        do
            out[band.y + 1] = band.color
        end

        return out
    end

    ---@param name string
    ---@return integer[]
    local function pixel(name)
        return graphics.pixel(colors[name])
    end

    gutter.cursor = nil
    eq(bands(), {
        [1] = pixel('IterDiffHeader'),
        [3] = pixel('IterDiffDelete'),
    })

    gutter.cursor = 4
    eq(bands(), {
        [1] = pixel('IterDiffHeader'),
        [3] = pixel('IterDiffDelete'),
        [4] = pixel('CursorLine'),
    })

    gutter.cursor = 3
    eq(bands(), {
        [1] = pixel('IterDiffHeader'),
        [3] = pixel('IterDiffDeleteCursor'),
    })

    -- A cursor line with a band of its own keeps it.
    gutter.cursor = 1
    eq(bands(), {
        [1] = pixel('IterDiffHeader'),
        [3] = pixel('IterDiffDelete'),
    })

    gutter:close()
end

--- Run `fn` as in a terminal that places images relative to others.
---@param fn fun()
local function with_relative(fn)
    local graphics = require('iter.graphics')
    local relative = graphics.relative

    ---@diagnostic disable-next-line: duplicate-set-field
    graphics.relative = function()
        return true
    end

    local ok, err = pcall(fn)

    graphics.relative = relative
    assert(ok, err)
end

T['gutter cover_bands()']['draws the thin line of an addition, not of a deletion'] = function()
    local graphics = require('iter.graphics')
    local Gutter = require('iter.diff.gutter')

    vim.api.nvim_set_hl(0, 'IterDiffHeader', { bg = 0x010101 })
    vim.api.nvim_set_hl(0, 'IterDiffDelete', { bg = 0x020202 })
    vim.api.nvim_set_hl(0, 'IterDiffAddLine', { sp = 0x050505 })
    vim.api.nvim_set_hl(0, 'CursorLine', { bg = 0x040404 })

    local gutter = Gutter.new(vim.api.nvim_get_current_win())

    -- Packed lines: the header, then old `c c d c` beside new `c a c c`.
    with_relative(function()
        gutter:set_document(doc_of('cacdc', true), 3)
    end)
    -- The cursor line keeps its colour under the line.
    gutter.cursor = 2

    eq(
        gutter:cover_bands(1, 5, function(lnum)
            return lnum - 1
        end),
        {
            { y = 0, color = graphics.pixel(0x010101) },
            { y = 1, color = graphics.pixel(0x040404) },
            { y = 3, color = graphics.pixel(0x020202) },
            { y = 1, color = graphics.pixel(0x050505), line = true },
        }
    )

    gutter:close()
end

T['gutter rail_background()'] = new_set()

T['gutter rail_background()']['takes LineNr, else Normal or NormalNC by the focus'] = function()
    local Gutter = require('iter.diff.gutter')
    local rail = vim.api.nvim_get_current_win()

    vim.cmd('vsplit')

    local other = vim.api.nvim_get_current_win()

    vim.api.nvim_set_hl(0, 'Normal', { bg = 0x010101 })
    vim.api.nvim_set_hl(0, 'NormalNC', { bg = 0x020202 })
    vim.api.nvim_set_hl(0, 'LineNr', {})

    -- Another window is current: the rail's window shows `NormalNC`.
    eq(Gutter.rail_background(rail), 0x020202)

    vim.api.nvim_set_current_win(rail)
    eq(Gutter.rail_background(rail), 0x010101)

    -- `LineNr` comes first.
    vim.api.nvim_set_hl(0, 'LineNr', { bg = 0x040404 })
    eq(Gutter.rail_background(rail), 0x040404)

    vim.api.nvim_win_close(other, true)
    vim.cmd('highlight clear')
end

T['gutter set_document()'] = new_set()

T['gutter set_document()']['finds the origin rows of one-sided changes, packed only'] = function()
    local Gutter = require('iter.diff.gutter')
    local gutter = Gutter.new(vim.api.nvim_get_current_win())

    with_relative(function()
        gutter:set_document(doc_of('cacdc', true), 3)
        eq(gutter.lines, { old = { [2] = 'add' }, new = { [4] = 'del' } })

        -- A change with lines on both sides has none.
        gutter:set_document(doc_of('cdac', true), 3)
        eq(gutter.lines, { old = {}, new = {} })

        gutter:set_document(doc_of('cacdc'), 3)
        eq(gutter.lines, { old = {}, new = {} })
    end)

    gutter:close()
end

T['gutter set_document()']['finds none where the terminal places no image relative to another'] = function()
    local Gutter = require('iter.diff.gutter')
    local gutter = Gutter.new(vim.api.nvim_get_current_win())

    gutter:set_document(doc_of('cacdc', true), 3)
    eq(gutter.lines, { old = {}, new = {} })

    gutter:close()
end

return T
