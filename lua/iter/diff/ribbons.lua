-- The curve and the thin end follow diffbandit.nvim's
-- lua/diffbandit/kitty/raster.lua
-- (https://github.com/CoreyKaylor/diffbandit.nvim), Apache License 2.0, see
-- LICENSES/Apache-2.0-diffbandit.txt. Changed: rewritten for iter's changes,
-- colours and gutter.

--- The bands between the two sides of the split layout, see
--- tests/visual_contract.md, one band per change of the document. The
--- functions here are pure, from the changes and the rows they take on
--- screen to shapes and pixels; `iter.diff.view` shows them.

local M = {}

--- Cells of the gutter, blank cells in the middle of the new side's rail,
--- between the old side's numbers and the new side's.
M.COLS = 5

-- Thickness of the rule between two files, as a share of a row.
local RULE = 1 / 18

-- Thickness of the thin line under an origin row and of a band's thin end,
-- as a share of a row, about as thick as a terminal's underline.
local THIN_LINE = 1 / 14

-- Curve control points, as shares of the gutter's width.
local CONTROL_1, CONTROL_2 = 0.3, 0.7

-- Samples per pixel column, for smooth edges.
local SAMPLES = 4

---@class IterRibbonShape
---@field kind 'add'|'del'|'change'
---@field active boolean the change under the cursor
---@field lt number top on the left, in screen rows
---@field lb number bottom on the left
---@field rt number top on the right
---@field rb number bottom on the right
---@field left_empty boolean
---@field right_empty boolean

--- The shapes of `changes` that show in `rows` screen rows.
---@param changes IterDocChange[]
---@param rows integer
---@param top_of fun(lnum: integer): number screen row of a line, also off screen
---@param first integer first line in view
---@param last integer last line in view
---@param active? IterDocChange
---@return IterRibbonShape[]
function M.shapes(changes, rows, top_of, first, last, active)
    local shapes = {}

    for _, change in ipairs(changes) do
        -- A packed side's origin can lie far from the other side's lines.
        local top = math.min(change.first, change.old_origin, change.new_origin)
        local bottom =
            math.max(change.last, change.old_origin, change.new_origin)

        if bottom >= first - 1 and top <= last + 1 then
            local has_old = change.old_first ~= nil
            local has_new = change.new_first ~= nil
            -- The side without text is a point at the bottom of its line
            -- above, past any annotation there.
            local old_origin = top_of(change.old_origin) + 1
            local new_origin = top_of(change.new_origin) + 1
            local shape = {
                kind = not has_old and 'add'
                    or not has_new and 'del'
                    or 'change',
                active = change == active,
                lt = has_old and top_of(change.old_first) or old_origin,
                lb = has_old and top_of(change.old_last) + 1 or old_origin,
                rt = has_new and top_of(change.new_first) or new_origin,
                rb = has_new and top_of(change.new_last) + 1 or new_origin,
                left_empty = not has_old,
                right_empty = not has_new,
            }

            if
                math.max(shape.lb, shape.rb) > 0
                and math.min(shape.lt, shape.rt) < rows
            then
                table.insert(shapes, shape)
            end
        end
    end

    return shapes
end

--- Progress of a curve at each sample: 0 at the left of the gutter, 1 at the
--- right, the height of a cubic bezier whose control points sit at the start's
--- and the end's height.
---@param width integer pixels
---@return number[] 0-based, `SAMPLES` per pixel
local function curve(width)
    local progress = {}

    for sample = 0, width * SAMPLES - 1 do
        local x = (sample + 0.5) / (width * SAMPLES)
        local low, high = 0, 1

        for _ = 1, 24 do
            local t = (low + high) / 2
            local u = 1 - t
            local at = 3 * CONTROL_1 * u * u * t
                + 3 * CONTROL_2 * u * t * t
                + t * t * t

            if at < x then
                low = t
            else
                high = t
            end
        end

        local t = (low + high) / 2

        progress[sample] = 3 * t * t - 2 * t * t * t
    end

    return progress
end

---@type table<integer, number[]>
local curves = {}

---@class IterRibbonPalette
---@field add integer[] band of added lines
---@field del integer[] band of deleted lines
---@field add_active integer[] band of added lines in the change under the cursor
---@field del_active integer[] band of deleted lines in the change under the cursor
---@field add_line? integer[] thin line where added lines start, the band's colour without
---@field del_line? integer[] thin line where deleted lines start, the band's colour without

---@param a integer[]
---@param b integer[]
---@param share number
---@return integer[]
local function mix(a, b, share)
    return {
        a[1] + (b[1] - a[1]) * share,
        a[2] + (b[2] - a[2]) * share,
        a[3] + (b[3] - a[3]) * share,
    }
end

--- Draw the fill of `shape`.
---@param surface IterSurface
---@param shape IterRibbonShape
---@param palette IterRibbonPalette
---@param progress number[]
---@param row integer pixels per row
---@param thickness integer pixels of the thin line
local function fill(surface, shape, palette, progress, row, thickness)
    local width = surface.width
    local add = shape.active and palette.add_active or palette.add
    local del = shape.active and palette.del_active or palette.del

    -- An empty side ends in the thin line along its origin row's bottom
    -- edge.
    ---@param top number
    ---@param bottom number
    ---@param empty boolean
    ---@return number, number
    local function extent(top, bottom, empty)
        if empty then
            return top * row - thickness, top * row
        end

        return top * row, bottom * row
    end

    local lt, lb = extent(shape.lt, shape.lb, shape.left_empty)
    local rt, rb = extent(shape.rt, shape.rb, shape.right_empty)

    for x = 0, width - 1 do
        local share = (x + 0.5) / width
        -- From the thin line's colour at the empty side into the band's.
        local color = shape.kind == 'add'
                and mix(palette.add_line or add, add, share)
            or shape.kind == 'del' and mix(del, palette.del_line or del, share)
            or mix(del, add, share)
        local spans = {}

        for k = 0, SAMPLES - 1 do
            local s = progress[x * SAMPLES + k]

            spans[k + 1] = { lt + (rt - lt) * s, lb + (rb - lb) * s }
        end

        surface:column(x, spans, color)
    end
end

---@class IterRibbonBand
---@field y integer screen row
---@field color integer[] fills the row
---@field rule? boolean a thin line through the row's middle instead
---@field line? boolean a thin line along the row's bottom edge instead, where a band's thin end runs

--- Draw the rows that run through the gutter, then `shapes`. The thin
--- lines sit on a row's bottom edge, whole pixels inside the row.
---@param surface IterSurface
---@param shapes IterRibbonShape[]
---@param bands IterRibbonBand[]
---@param palette IterRibbonPalette
---@param row integer pixels per row
function M.paint(surface, shapes, bands, palette, row)
    local width = surface.width
    local thin = math.max(1, math.floor(THIN_LINE * row + 0.5))

    curves[width] = curves[width] or curve(width)

    local progress = curves[width]

    for _, band in ipairs(bands) do
        if band.rule then
            local thickness = math.max(1, math.floor(RULE * row))

            surface:rect(
                0,
                band.y * row + math.floor((row - thickness) / 2),
                width,
                thickness,
                band.color
            )
        elseif band.line then
            local bottom = (band.y + 1) * row

            surface:rect(0, bottom - thin, width, thin, band.color)
        else
            surface:rect(0, band.y * row, width, row, band.color)
        end
    end

    for _, shape in ipairs(shapes) do
        fill(surface, shape, palette, progress, row, thin)
    end
end

return M
