--- The ribbons of one split view on screen: the changes of its document, the
--- canvas over its gutter, the canvas covering the separator between the
--- panes, the thin lines placed relative to the canvas, and the images sent
--- last, so an image that wouldn't change isn't sent again.

local Canvas = require('iter.graphics.canvas')
local Surface = require('iter.graphics.surface')
local document = require('iter.diff.document')
local graphics = require('iter.graphics')
local protocol = require('iter.graphics.protocol')
local ribbons = require('iter.diff.ribbons')
local util = require('iter.util')

---@class IterDiffGutter
---@field win integer the new side's window
---@field old_win? integer the old side's window
---@field canvas IterCanvas the ribbons, in the middle of the new side's rail
---@field cover IterCanvas one cell over the separator left of `win`, in the old side's row colours
---@field document IterDocument
---@field active? IterDocChange the change under the cursor
---@field cursor? integer the old side's cursor line, while its window shows 'cursorline'
---@field lines { old: table<integer, 'add'>, new: table<integer, 'del'> } per side, the origin rows of changes without lines there, in a packed document
---@field line_ids { add: integer, del: integer } the image of each kind's thin line
---@field key? string what the ribbons' image sent last shows
---@field cover_key? string what the cover's image sent last shows
---@field lines_key? string what the thin lines sent last show
local Gutter = {}
Gutter.__index = Gutter

-- Rows whose background runs through the gutter.
local BAND_HL = {
    header = 'IterDiffHeader',
    hunk = 'IterDiffHunk',
    gap = 'IterDiffGap',
}

--- The background of the rail of `win` as the screen shows it: `LineNr`'s,
--- else the window's own, `NormalNC` while another window is current. The
--- groups are read inside `win`, so its 'winhighlight' applies, and not the
--- current window's.
---@param win integer
---@return integer?
function Gutter.rail_background(win)
    local own = win == vim.api.nvim_get_current_win() and 'Normal' or 'NormalNC'

    return vim.api.nvim_win_call(win, function()
        for _, name in ipairs({ 'LineNr', own, 'Normal' }) do
            local bg = vim.api.nvim_get_hl(0, { name = name, link = false }).bg

            if bg ~= nil then
                return bg
            end
        end
    end)
end

---@param win integer
---@return IterDiffGutter
function Gutter.new(win)
    local function background()
        return Gutter.rail_background(win)
    end

    return setmetatable({
        win = win,
        canvas = Canvas.new({
            anchor = win,
            col = 0,
            cols = ribbons.COLS,
            background = background,
        }),
        cover = Canvas.new({
            anchor = win,
            col = -1,
            cols = 1,
            background = background,
        }),
        document = document.build({}, 'split'),
        lines = { old = {}, new = {} },
        line_ids = { add = graphics.take_id(), del = graphics.take_id() },
    }, Gutter)
end

--- Show the changes of `doc` from now on, between the old side's line
--- numbers and signs, `digits` and 2 cells, and the new side's. In a
--- packed document, where the terminal places images relative to others,
--- it also finds the origin rows of the changes that have no lines on one
--- side, where the thin line sits.
---@param doc IterDocument
---@param digits integer
function Gutter:set_document(doc, digits)
    self.document = doc
    self.active = nil
    self.key = nil
    self.cover_key = nil
    self.canvas.col = digits + 2
    self.lines = { old = {}, new = {} }

    if doc.packed and graphics.relative() then
        for _, change in ipairs(doc.changes) do
            if change.old_first == nil then
                self.lines.old[change.old_origin] = 'add'
            elseif change.new_first == nil then
                self.lines.new[change.new_origin] = 'del'
            end
        end
    end
end

--- Make the change at `lnum` of `side` the active one.
---@param lnum integer
---@param side? 'old'|'new'
---@return boolean changed
function Gutter:set_cursor(lnum, side)
    local change = document.change_at(self.document, lnum, side)

    if change == self.active then
        return false
    end

    self.active = change

    return true
end

--- Whether `lnum` of `side` belongs to the change under the cursor.
---@param lnum integer
---@param side? 'old'|'new'
---@return boolean
function Gutter:is_active(lnum, side)
    if self.active == nil then
        return false
    end

    local first, last = document.span(self.document, self.active, side)

    return lnum >= first and lnum <= last
end

---@param name string
---@param field 'bg'|'fg'|'sp'
---@return integer?
local function hl_color(name, field)
    return vim.api.nvim_get_hl(0, { name = name, link = false })[field]
end

--- The colour of a thin line: the `sp` of its group `name`, else the
--- background of its band's group `band`.
---@param name string
---@param band string
---@return integer?
local function line_color(name, band)
    return hl_color(name, 'sp') or hl_color(band, 'bg')
end

---@return IterRibbonPalette
local function palette()
    ---@param name string
    ---@return integer[]
    local function band(name)
        return graphics.pixel(hl_color(name, 'bg') or 0x808080)
    end

    return {
        add = band('IterDiffAdd'),
        del = band('IterDiffDelete'),
        add_active = band('IterDiffAddCursor'),
        del_active = band('IterDiffDeleteCursor'),
        add_line = graphics.pixel(
            line_color('IterDiffAddLine', 'IterDiffAdd') or 0x808080
        ),
        del_line = graphics.pixel(
            line_color('IterDiffDeleteLine', 'IterDiffDelete') or 0x808080
        ),
    }
end

--- A function from a line to its screen row, also off screen: lines above the
--- top line end above row 0, and rows between lines hold their `virt_lines`.
---@param win integer
---@param top integer
---@return fun(lnum: integer): number
local function screen_rows(win, top)
    local topfill = vim.api.nvim_win_call(win, vim.fn.winsaveview).topfill or 0

    ---@param from integer
    ---@param to integer
    ---@return integer
    local function height(from, to)
        return vim.api.nvim_win_text_height(win, {
            start_row = from - 1,
            end_row = to - 1,
        }).all
    end

    return function(lnum)
        if lnum == top then
            return topfill
        elseif lnum > top then
            return topfill + height(top, lnum - 1)
        end

        return -height(lnum, top - 1)
    end
end

--- The rows in view that run through the gutter.
---@param first integer
---@param last integer
---@param top_of fun(lnum: integer): number
---@return IterRibbonBand[]
function Gutter:bands(first, last, top_of)
    local bands = {}

    for lnum = first, last do
        local row = self.document.rows[lnum]
        local kind = row and row.kind

        if kind == 'blank' then
            local color = hl_color('IterDiffHeaderRule', 'fg')

            if color ~= nil then
                table.insert(bands, {
                    y = top_of(lnum),
                    color = graphics.pixel(color),
                    rule = true,
                })
            end
        elseif BAND_HL[kind] ~= nil then
            local color = hl_color(BAND_HL[kind], 'bg')

            if color ~= nil then
                table.insert(bands, {
                    y = top_of(lnum),
                    color = graphics.pixel(color),
                })
            end
        end
    end

    return bands
end

--- The rows in view as the cover over the separator paints them: the rows
--- that run through the gutter, and the old side's deleted rows in their
--- tint, the stronger one on the change under the cursor and on the cursor
--- line. Any other cursor line without a band of its own takes the
--- background of `CursorLine`.
--- On top, the thin line under the origin row of each addition.
---@param first integer
---@param last integer
---@param top_of fun(lnum: integer): number
---@return IterRibbonBand[]
function Gutter:cover_bands(first, last, top_of)
    local bands = self:bands(first, last, top_of)
    local old_rows = self.document.old_rows or {}
    local banded = {}

    for _, band in ipairs(bands) do
        banded[band.y] = true
    end

    for lnum = first, last do
        local row = old_rows[lnum]
        local group

        if row ~= nil and row.kind == 'del' then
            local strong = lnum == self.cursor or self:is_active(lnum, 'old')

            group = strong and 'IterDiffDeleteCursor' or 'IterDiffDelete'
        elseif lnum == self.cursor and not banded[top_of(lnum)] then
            group = 'CursorLine'
        end

        -- Read in the view, not through the current window's 'winhighlight',
        -- such as the tree's `CursorLine`.
        local color = group
            and vim.api.nvim_win_call(self.win, function()
                return hl_color(group, 'bg')
            end)

        if color then
            table.insert(bands, {
                y = top_of(lnum),
                color = graphics.pixel(color),
            })
        end
    end

    local line = line_color('IterDiffAddLine', 'IterDiffAdd')

    for lnum = first, last do
        if self.lines.old[lnum] ~= nil and line ~= nil then
            table.insert(bands, {
                y = top_of(lnum),
                color = graphics.pixel(line),
                line = true,
            })
        end
    end

    return bands
end

--- Open the canvases if they aren't, and send each image that changed.
function Gutter:draw()
    local rows = self.canvas:place()
    local cell = graphics.cell_size()
    local first = vim.fn.line('w0', self.win)
    local last = vim.fn.line('w$', self.win)
    local top_of = screen_rows(self.win, first)
    local shapes = ribbons.shapes(
        self.document.changes,
        rows,
        top_of,
        first,
        last,
        self.active
    )
    local bands = self:bands(first, last, top_of)
    local colors = palette()
    local key = vim.inspect({ rows, cell, shapes, bands, colors })
    local changed = key ~= self.key

    if changed then
        local surface = Surface.new(ribbons.COLS * cell.w, rows * cell.h)

        ribbons.paint(surface, shapes, bands, colors, cell.h)
        self.canvas:draw(surface)
        self.key = key
    end

    self:draw_lines(changed)
    self:draw_cover()
end

--- The cells a float's border takes on its top, right, bottom and left.
--- `nvim_win_get_config` gives every border style as its eight parts,
--- clockwise from the top-left corner, and no border as 'none'. A side
--- with an empty part has no cells.
---@param border any
---@return integer[]
local function border_cells(border)
    local cells = { 0, 0, 0, 0 }

    if type(border) == 'table' then
        for side = 1, 4 do
            local part = border[side * 2]
            local char = type(part) == 'table' and part[1] or part

            cells[side] = (char or '') ~= '' and 1 or 0
        end
    end

    return cells
end

--- The cells that floats other than `own` cover in the tabpage of `win`,
--- per screen row, as ranges of columns from the first to past the last.
---@param win integer
---@param own table<integer, true>
---@return table<integer, integer[][]>
local function covered(win, own)
    local rows = {}
    local tab = vim.api.nvim_win_get_tabpage(win)

    for _, float in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
        local config = vim.api.nvim_win_get_config(float)

        if config.relative ~= '' and not config.hide and not own[float] then
            -- The position is the border's top-left corner.
            local border = border_cells(config.border)
            local position = vim.api.nvim_win_get_position(float)
            local left = position[2]
            local right = left
                + border[4]
                + vim.api.nvim_win_get_width(float)
                + border[2]
            local bottom = position[1]
                + border[1]
                + vim.api.nvim_win_get_height(float)
                + border[3]

            for row = position[1], bottom - 1 do
                rows[row] = rows[row] or {}
                table.insert(rows[row], { left, right })
            end
        end
    end

    return rows
end

--- The parts of the columns `from` to past `to` that no range of `cuts`
--- covers.
---@param from integer
---@param to integer
---@param cuts? integer[][]
---@return integer[][]
local function uncovered(from, to, cuts)
    local parts = from < to and { { from, to } } or {}

    for _, cut in ipairs(cuts or {}) do
        local rest = {}

        for _, part in ipairs(parts) do
            if cut[1] > part[1] then
                table.insert(rest, { part[1], math.min(part[2], cut[1]) })
            end

            if cut[2] < part[2] then
                table.insert(rest, { math.max(part[1], cut[2]), part[2] })
            end
        end

        parts = rest
    end

    return parts
end

--- Place the thin line of each origin row on screen, along its bottom edge:
--- across the text and the rail's half of the side without lines, up to the
--- canvas, one image under the text for each run of cells that no other
--- float covers. Each is placed relative to the canvas, from the top-left
--- placeholder cell the screen shows. With `force` the canvas's image was
--- sent again, which took the lines and their images along.
---@param force? boolean
function Gutter:draw_lines(force)
    local canvas = self.canvas

    -- Without origin rows there is nothing to place, and the canvas sent for
    -- the document took any older lines along.
    if
        not util.is_valid_win(canvas.win)
        or not util.is_valid_win(self.old_win)
        or (next(self.lines.old) == nil and next(self.lines.new) == nil)
    then
        return
    end

    local own =
        { [canvas.win] = true, [self.win] = true, [self.old_win] = true }

    if self.cover.win ~= nil then
        own[self.cover.win] = true
    end

    local cuts = covered(self.win, own)
    -- From the window: a float's position follows its window at the next
    -- redraw only. The canvas starts at the first text row, below a winbar.
    local origin = vim.api.nvim_win_get_position(self.win)

    origin[1] = origin[1] + vim.fn.getwininfo(self.win)[1].winbar
    origin[2] = origin[2] + canvas.placed_col

    local anchor_x, anchor_y

    for row = origin[1], origin[1] + canvas.rows - 1 do
        for _, part in
            ipairs(uncovered(origin[2], origin[2] + canvas.cols, cuts[row]))
        do
            anchor_y = anchor_y or row
            anchor_x = math.min(anchor_x or part[1], part[1])
        end
    end

    local spans = {
        old = { vim.api.nvim_win_get_position(self.old_win)[2], origin[2] },
        new = {
            origin[2] + canvas.cols,
            origin[2] - canvas.placed_col + vim.api.nvim_win_get_width(
                self.win
            ),
        },
    }
    local first = vim.fn.line('w0', self.win)
    -- Without a placeholder cell on screen there is nothing to place from.
    local last = anchor_y ~= nil and vim.fn.line('w$', self.win) or 0
    local top_of = screen_rows(self.win, first)
    local placements = {}

    for lnum = first, last do
        local y = top_of(lnum)

        for _, side in ipairs({ 'old', 'new' }) do
            local kind = self.lines[side][lnum]

            if kind ~= nil and y >= 0 and y < canvas.rows then
                local span = spans[side]

                for _, part in
                    ipairs(uncovered(span[1], span[2], cuts[origin[1] + y]))
                do
                    table.insert(placements, {
                        kind = kind,
                        x = part[1] - anchor_x,
                        y = origin[1] + y - anchor_y,
                        cols = part[2] - part[1],
                    })
                end
            end
        end
    end

    local cell = graphics.cell_size()
    local colors = palette()
    local key =
        vim.inspect({ cell.h, colors.add_line, colors.del_line, placements })

    if key == self.lines_key and not force then
        return
    end

    local out = {}

    -- An image a row high, so the terminal scales it only across. Deleted
    -- first, since the protocol leaves open whether an image sent again
    -- keeps its placements.
    for _, kind in ipairs({ 'add', 'del' }) do
        local surface = Surface.new(1, cell.h)

        table.insert(out, protocol.delete(self.line_ids[kind]))
        ribbons.paint(surface, {}, {
            { y = 0, color = colors[kind .. '_line'], line = true },
        }, colors, cell.h)
        table.insert(
            out,
            protocol.store({
                id = self.line_ids[kind],
                width = 1,
                height = cell.h,
                data = surface:bytes(),
            })
        )
    end

    for n, placement in ipairs(placements) do
        table.insert(
            out,
            protocol.place_relative({
                id = self.line_ids[placement.kind],
                placement = n,
                parent = canvas.id,
                x = placement.x,
                y = placement.y,
                cols = placement.cols,
            })
        )
    end

    graphics.send(table.concat(out))
    self.lines_key = key
end

--- Open the cover over the separator if it isn't, and send its image if it
--- changed.
function Gutter:draw_cover()
    local rows = self.cover:place()
    local cell = graphics.cell_size()
    local first = vim.fn.line('w0', self.win)
    local bands = self:cover_bands(
        first,
        vim.fn.line('w$', self.win),
        screen_rows(self.win, first)
    )
    local key = vim.inspect({ rows, cell, bands })

    if key == self.cover_key then
        return
    end

    local surface = Surface.new(cell.w, rows * cell.h)

    ribbons.paint(surface, {}, bands, palette(), cell.h)
    self.cover:draw(surface)
    self.cover_key = key
end

--- Give both canvases the rail's background again, which the focus can
--- change; their images stay.
function Gutter:apply_background()
    self.canvas:apply_highlight()
    self.cover:apply_highlight()
end

--- Close the canvases until the next `draw`.
function Gutter:hide()
    self.canvas:hide()
    self.cover:hide()
    self.key = nil
    self.cover_key = nil
    self.lines_key = nil
end

--- Close the canvases and free their images and the thin lines'.
function Gutter:close()
    self.cover:close()
    self.canvas:close()

    for _, id in pairs(self.line_ids) do
        if graphics.on() then
            graphics.send(protocol.delete(id))
        end

        graphics.release_id(id)
    end
end

return Gutter
