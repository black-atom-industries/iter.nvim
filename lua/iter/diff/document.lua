--- A diff document: the file diffs a view shows, as sections in order, and
--- the lines they take in a buffer. Each line maps to a section and a model
--- row of its file, so callers never count offsets themselves.
---
--- The unified layout gives every model row one line. The split layout
--- shows the old version left and the new one right on lines of their own:
--- a deleted line and the added line it pairs with (`model.pairs`) share a
--- line, a deleted or added line without a pair faces a filler row, the
--- rows of an old image face those of the new one, and every other row
--- shows on both sides. Both put one blank line between two files. A
--- collapsed section shows its header row alone.
---
--- A packed split moves each side of a hunk's body up on its own: the old
--- side's context and deleted rows, the new side's context and added rows,
--- with the shorter side's filler rows at the hunk's end. A context row
--- then sits on a different line on each side.
---
--- A change is a run of deleted and added rows. The document lists them in
--- line order, for the jumps between changes, the ribbons and the count in
--- each file's header.

local model = require('iter.diff.model')

local M = {}

-- The side of each kind of changed row.
local CHANGE_SIDE = { del = 'old', add = 'new' }

---@alias IterDocLayout 'unified'|'split'

---@class IterDocEntry
---@field file IterFileDiff
---@field new_follows? boolean a staged file's index is its worktree version
---@field collapsed? boolean only the header row shows

---@class IterDocSection: IterDocEntry
---@field key string `side \0 path` of the file
---@field first integer line of the file's header row
---@field last integer line of the file's last row
---@field lnums table<integer, integer> line of each model row, the new side's where it shows on both
---@field old_lnums? table<integer, integer> split layout: line of each model row on the old side
---@field change_count integer changes of the file the section shows

---@class IterDocChange
---@field section integer index of the file's section
---@field nth integer place among the changes of its section, from 1
---@field first integer first line of either side
---@field last integer last line of either side
---@field old_first? integer first line of the deleted rows, nil without
---@field old_last? integer
---@field new_first? integer first line of the added rows, nil without
---@field new_last? integer
---@field old_origin integer line above the change on the old side
---@field new_origin integer line above the change on the new side

---@class IterDocLine
---@field section integer
---@field row? integer model row of the section's file, nil on a separator; in the split layout the new side's, else the old side's
---@field old? integer split layout: model row on the old side, nil on a filler
---@field new? integer split layout: model row on the new side, nil on a filler

---@class IterDocSeparator
---@field kind 'blank'|'filler'
---@field text string

---@alias IterDocRow IterDiffRow|IterDocSeparator

---@class IterDocument
---@field layout IterDocLayout
---@field packed boolean a split whose hunks have each side packed
---@field changes IterDocChange[] in line order
---@field sections IterDocSection[]
---@field lines IterDocLine[] one per buffer line
---@field rows IterDocRow[] one per buffer line; the new side in the split layout
---@field old_rows? IterDocRow[] split layout: the old side, one per buffer line

--- The key of a file diff or a change: its side and path.
---@param file { side: IterSide, path: string }
---@return string
function M.key(file)
    return file.side .. '\0' .. file.path
end

--- The lines of `rows` in the split layout: the model row on each side,
--- nil where that side shows a filler row. With `pack` each hunk's body
--- has its sides packed.
---@param rows IterDiffRow[]
---@param pack? boolean
---@return { old?: integer, new?: integer }[]
function M.split_lines(rows, pack)
    local partner = {}

    for _, pair in ipairs(model.pairs(rows)) do
        partner[pair.del], partner[pair.add] = pair.add, pair.del
    end

    local lines = {}
    local index = 1

    while index <= #rows do
        local kind = rows[index].kind

        if kind == 'image' then
            local sides = { old = {}, new = {} }

            while rows[index] ~= nil and rows[index].kind == 'image' do
                table.insert(sides[rows[index].side], index)
                index = index + 1
            end

            for i = 1, math.max(#sides.old, #sides.new) do
                table.insert(lines, { old = sides.old[i], new = sides.new[i] })
            end
        elseif pack and rows[index].hunk ~= nil and kind ~= 'hunk' then
            local hunk = rows[index].hunk
            local sides = { old = {}, new = {} }

            while
                rows[index] ~= nil
                and rows[index].hunk == hunk
                and rows[index].kind ~= 'hunk'
            do
                if rows[index].kind ~= 'add' then
                    table.insert(sides.old, index)
                end

                if rows[index].kind ~= 'del' then
                    table.insert(sides.new, index)
                end

                index = index + 1
            end

            for i = 1, math.max(#sides.old, #sides.new) do
                table.insert(lines, { old = sides.old[i], new = sides.new[i] })
            end
        elseif kind ~= 'del' and kind ~= 'add' then
            table.insert(lines, { old = index, new = index })
            index = index + 1
        else
            -- One change group: its del rows, then its add rows.
            local dels, adds = {}, {}

            while rows[index] ~= nil and rows[index].kind == 'del' do
                table.insert(dels, index)
                index = index + 1
            end

            while rows[index] ~= nil and rows[index].kind == 'add' do
                table.insert(adds, index)
                index = index + 1
            end

            local d, a = 1, 1

            while d <= #dels or a <= #adds do
                local del, add = dels[d], adds[a]

                if del ~= nil and partner[del] == add then
                    table.insert(lines, { old = del, new = add })
                    d, a = d + 1, a + 1
                elseif del ~= nil and partner[del] == nil then
                    table.insert(lines, { old = del })
                    d = d + 1
                else
                    table.insert(lines, { new = add })
                    a = a + 1
                end
            end
        end
    end

    return lines
end

local FILLER = { kind = 'filler', text = '' }

--- Add the changes of section `index` to `doc`: each run of deleted and
--- added rows among the `rows` it shows.
---@param doc IterDocument
---@param index integer
---@param rows IterDiffRow[]
local function add_changes(doc, index, rows)
    local section = doc.sections[index]
    local row = 1

    while row <= #rows do
        if CHANGE_SIDE[rows[row].kind] then
            section.change_count = section.change_count + 1

            local change = {
                section = index,
                nth = section.change_count,
                old_origin = M.line_of(doc, index, row - 1, 'old'),
                new_origin = M.line_of(doc, index, row - 1, 'new'),
            }

            while rows[row] ~= nil and CHANGE_SIDE[rows[row].kind] do
                local side = CHANGE_SIDE[rows[row].kind]
                local lnum = M.line_of(doc, index, row, side)

                change[side .. '_first'] = change[side .. '_first'] or lnum
                change[side .. '_last'] = lnum
                row = row + 1
            end

            change.first = math.min(
                change.old_first or math.huge,
                change.new_first or math.huge
            )
            change.last = math.max(change.old_last or 0, change.new_last or 0)
            table.insert(doc.changes, change)
        else
            row = row + 1
        end
    end
end

--- The document of `entries` in `layout`, unified by default. `pack` packs
--- the sides of a split.
---@param entries IterDocEntry[]
---@param layout? IterDocLayout
---@param pack? boolean
---@return IterDocument
function M.build(entries, layout, pack)
    local split = layout == 'split'
    ---@type IterDocument
    local doc = {
        layout = split and 'split' or 'unified',
        packed = split and pack == true,
        changes = {},
        sections = {},
        lines = {},
        rows = {},
        old_rows = split and {} or nil,
    }

    for index, entry in ipairs(entries) do
        if index > 1 then
            local blank = { kind = 'blank', text = '' }

            table.insert(doc.rows, blank)
            table.insert(doc.lines, { section = index - 1 })

            if split then
                table.insert(doc.old_rows, blank)
            end
        end

        local rows = entry.collapsed and { entry.file.rows[1] }
            or entry.file.rows
        local first = #doc.rows + 1
        local lnums = {}
        local old_lnums = split and {} or nil

        if split then
            for _, line in ipairs(M.split_lines(rows, doc.packed)) do
                local lnum = #doc.rows + 1

                table.insert(doc.old_rows, rows[line.old] or FILLER)
                table.insert(doc.rows, rows[line.new] or FILLER)
                table.insert(doc.lines, {
                    section = index,
                    row = line.new or line.old,
                    old = line.old,
                    new = line.new,
                })

                if line.new ~= nil then
                    lnums[line.new] = lnum
                end

                if line.old ~= nil then
                    old_lnums[line.old] = lnum
                    lnums[line.old] = lnums[line.old] or lnum
                end
            end
        else
            for row, model_row in ipairs(rows) do
                table.insert(doc.rows, model_row)
                table.insert(doc.lines, { section = index, row = row })
                lnums[row] = #doc.rows
            end
        end

        table.insert(doc.sections, {
            file = entry.file,
            new_follows = entry.new_follows,
            collapsed = entry.collapsed,
            key = M.key(entry.file),
            first = first,
            last = #doc.rows,
            lnums = lnums,
            old_lnums = old_lnums,
            change_count = 0,
        })
        add_changes(doc, index, rows)
    end

    return doc
end

--- The section and model row at `lnum`. A separator belongs to the file
--- above it and has no row. In the split layout `side` picks the row of
--- that side, the other side's on a filler; without `side` the new side's
--- comes first.
---@param doc IterDocument
---@param lnum integer
---@param side? 'old'|'new'
---@return IterDocSection? section
---@return integer? row
---@return integer? index of the section
function M.at(doc, lnum, side)
    local line = doc.lines[lnum]

    if line == nil then
        return nil, nil, nil
    end

    local row = side ~= nil and line[side] or line.row

    return doc.sections[line.section], row, line.section
end

--- The side whose row `at` gives for `lnum` and `side`: in the split
--- layout the other side on a filler of `side`, else `side`.
---@param doc IterDocument
---@param lnum integer
---@param side? 'old'|'new'
---@return 'old'|'new'|nil
function M.side_at(doc, lnum, side)
    local line = doc.lines[lnum]

    if
        doc.layout == 'split'
        and side ~= nil
        and line ~= nil
        and line.row ~= nil
        and line[side] == nil
    then
        return side == 'old' and 'new' or 'old'
    end

    return side
end

--- The line of model row `row` of section `index`, nil for a row a
--- collapsed section hides. In the split layout `side` gives the line
--- where that side shows the row, nil where it doesn't show it. Without
--- `side` it is the new side's line, or the old side's for a row the new
--- side doesn't show, such as a deleted one. In a packed split a context
--- row sits on a different line per side. The unified layout has one line
--- per row and ignores `side`.
---@param doc IterDocument
---@param index integer
---@param row integer
---@param side? 'old'|'new'
---@return integer? lnum
function M.line_of(doc, index, row, side)
    local section = doc.sections[index]

    if section == nil then
        return nil
    elseif side == nil or doc.layout ~= 'split' then
        return section.lnums[row]
    elseif side == 'old' then
        return section.old_lnums[row]
    end

    local lnum = section.lnums[row]

    return lnum ~= nil and doc.lines[lnum].new == row and lnum or nil
end

--- The lines `change` spans and the line its jump stops at, the first: the
--- lines of both sides, unless the document is packed. Then they are the
--- lines of `side`, the new side by default, or that side's origin where
--- it has none.
---@param doc IterDocument
---@param change IterDocChange
---@param side? 'old'|'new'
---@return integer first
---@return integer last
function M.span(doc, change, side)
    if not doc.packed then
        return change.first, change.last
    end

    side = side or 'new'

    local first = change[side .. '_first']

    if first == nil then
        return change[side .. '_origin'], change[side .. '_origin']
    end

    return first, change[side .. '_last']
end

--- The change whose span holds `lnum`, seen from `side` as `span` does,
--- nil on a line outside them.
---@param doc IterDocument
---@param lnum integer
---@param side? 'old'|'new'
---@return IterDocChange?
function M.change_at(doc, lnum, side)
    local low, high = 1, #doc.changes

    while low <= high do
        local middle = math.floor((low + high) / 2)
        local first, last = M.span(doc, doc.changes[middle], side)

        if lnum < first then
            high = middle - 1
        elseif lnum > last then
            low = middle + 1
        else
            return doc.changes[middle]
        end
    end

    return nil
end

--- The model rows on lines `first` to `last`, which lie in one section, in
--- row order: in the split layout those of `side`, of both sides without.
---@param doc IterDocument
---@param first integer
---@param last integer
---@param side? 'old'|'new'
---@return integer[]
function M.rows_in(doc, first, last, side)
    local seen, result = {}, {}

    for lnum = first, last do
        local line = doc.lines[lnum]

        if line ~= nil then
            local rows = doc.layout ~= 'split' and { line.row }
                or side ~= nil and { line[side] }
                or { line.old, line.new }

            for _, row in pairs(rows) do
                if not seen[row] then
                    seen[row] = true
                    table.insert(result, row)
                end
            end
        end
    end

    table.sort(result)

    return result
end

--- The index of the section with `key`.
---@param doc IterDocument
---@param key string
---@return integer?
function M.find(doc, key)
    for index, section in ipairs(doc.sections) do
        if section.key == key then
            return index
        end
    end

    return nil
end

--- Indexes of the sections that have a line between `first` and `last`.
---@param doc IterDocument
---@param first integer
---@param last integer
---@return integer[]
function M.sections_in(doc, first, last)
    local result = {}

    for index, section in ipairs(doc.sections) do
        if section.first > last then
            break
        end

        -- A separator line belongs to the section above it.
        local stop = doc.sections[index + 1] ~= nil and section.last + 1
            or section.last

        if stop >= first then
            table.insert(result, index)
        end
    end

    return result
end

return M
