--- A file tree page of the panel, the review's or a commit's: a header,
--- the changed files as a directory tree, an optional footer, and two lines
--- of key hints at the bottom. Optional lines go above the header and below
--- the hints.

local keymap = require('iter.keymap')
local layout = require('iter.ui.layout')
local panel = require('iter.ui.panel')
local render = require('iter.ui.render')
local tree = require('iter.ui.tree')

local M = {}

-- Whether the trees show line counts, chosen last in any tree and held for the
-- session. Before any choice, a tree starts with `review.tree_counts`.
---@type boolean?
local counts_shown = nil

---@alias IterTreeFold 'toggle'|'collapse'|'expand'|'collapse_all'|'expand_all'

---@class IterReviewTreeOptions
---@field view IterView the keys view the page maps
---@field keys table<string, string[]> resolved keys of `view`
---@field padding IterPanelPadding the empty cells at the left and right of the rows
---@field handlers table<string, fun()> tree actions by name
---@field header fun(width: integer): IterRenderLine[] the lines above the rows
---@field decorate fun(node: IterTreeDir|IterTreeFile, collapsed?: boolean): IterTreeDecor
---@field hints fun(): [string, string][][] action and label, one list per hint line
---@field footer? fun(width: integer): IterRenderLine[], table<integer, any> lines above the hints and the item of each of its lines that has one
---@field top? fun(width: integer): IterRenderLine[] lines above the header
---@field bottom? fun(width: integer, room: integer): IterRenderLine[] lines below the hints, at the bottom of the page; `room` is the rows the page has left for them
---@field on_select fun(node?: IterTreeDir|IterTreeFile, extra?: any) after the cursor moved onto another row: a tree row's node, or a footer line's item

---@class IterReviewTree: IterPanelPage
---@field buf integer
---@field root IterTreeDir
---@field collapsed table<string, true> directory paths the user closed
---@field rows IterTreeRow[] the visible rows of the last render
---@field items table<integer, IterTreeRow> buffer line → row
---@field extras table<integer, any> buffer line → footer item
---@field lnum integer the cursor line the page saw last
---@field opts IterReviewTreeOptions
local Tree = {}
Tree.__index = Tree

--- The page with an empty tree; `root` takes the files.
---@param opts IterReviewTreeOptions
---@return IterReviewTree
function M.new(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.view', opts.view, 'string')
    vim.validate('opts.keys', opts.keys, 'table')
    vim.validate('opts.padding', opts.padding, 'table')
    vim.validate('opts.handlers', opts.handlers, 'table')
    vim.validate('opts.header', opts.header, 'function')
    vim.validate('opts.decorate', opts.decorate, 'function')
    vim.validate('opts.hints', opts.hints, 'function')
    vim.validate('opts.on_select', opts.on_select, 'function')
    vim.validate('opts.footer', opts.footer, 'function', true)
    vim.validate('opts.top', opts.top, 'function', true)
    vim.validate('opts.bottom', opts.bottom, 'function', true)

    local buf = vim.api.nvim_create_buf(false, true)

    vim.bo[buf].bufhidden = 'hide'
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype = 'iter'
    keymap.attach(buf, opts.view, opts.keys, opts.handlers)

    return setmetatable({
        buf = buf,
        root = tree.build({}),
        collapsed = {},
        rows = {},
        items = {},
        extras = {},
        lnum = 1,
        opts = opts,
    }, Tree)
end

--- The columns of a page without names to fit, such as a list of subjects:
--- a fixed `review.tree_width`, else `review.tree_min_width`.
---@param options IterResolvedOptions
---@return integer
function M.least_columns(options)
    local review = options.review

    return panel.bounded(
        review.tree_width == 'auto' and review.tree_min_width
            or review.tree_width --[[@as integer]]
    )
end

--- Whether the trees show line counts.
---@param options IterResolvedOptions
---@return boolean
function M.counts_shown(options)
    if counts_shown == nil then
        return options.review.tree_counts
    end

    return counts_shown
end

--- Show the line counts if the trees hide them, else hide them.
---@param options IterResolvedOptions
function M.toggle_counts(options)
    counts_shown = not M.counts_shown(options)
end

--- The hint chunks of each line for `width` cells, between the padding.
---@param self IterReviewTree
---@param width integer
---@return [string, string][][]
local function hint_chunks(self, width)
    local bound =
        keymap.list(self.opts.view, self.opts.keys, self.opts.handlers)

    return vim.tbl_map(function(actions)
        local padding = self.opts.padding

        return layout.hints(
            bound,
            actions,
            width - padding.left - padding.right
        )
    end, self.opts.hints())
end

--- The columns of the panel for the page. Under `review.tree_width = 'auto'`
--- the longest name asks, from `least_columns` to `review.tree_max_width` or
--- half the editor, whichever is less, and under `diff.layout = 'auto'` to no
--- more than leaves the diff the split layout it has at the least.
---@param options IterResolvedOptions
---@param available integer the cells the panel, its separator and the diff share
---@return integer
function Tree:columns(options, available)
    local least = M.least_columns(options)

    if options.review.tree_width ~= 'auto' then
        return least
    end

    local most = math.max(
        least,
        math.min(options.review.tree_max_width, math.floor(vim.o.columns / 2))
    )

    if options.diff.layout == 'auto' then
        local room = available - 1 - options.diff.split_breakpoint

        if room >= least then
            most = math.min(most, room)
        end
    end

    return math.min(
        most,
        math.max(
            least,
            tree.width(self.root, self.opts.decorate, self.opts.padding)
        )
    )
end

---@param width integer
---@param height integer
function Tree:render(width, height)
    local lines = self.opts.top ~= nil and self.opts.top(width) or {}

    vim.list_extend(lines, self.opts.header(width))
    table.insert(lines, render.line(''))

    self.rows = tree.rows(self.root, self.collapsed)
    self.items = {}

    if #self.rows == 0 then
        local clean = render.line(
            string.rep(' ', self.opts.padding.left) .. 'Working tree clean'
        )

        render.add_highlight(clean, 'IterDrawerHint', 0, #clean.text)
        table.insert(lines, clean)
    end

    local first = #lines

    for index, line in
        ipairs(
            tree.lines(
                self.rows,
                width,
                self.collapsed,
                self.opts.decorate,
                self.opts.padding
            )
        )
    do
        table.insert(lines, line)
        self.items[first + index] = self.rows[index]
    end

    local hints = hint_chunks(self, width)
    -- Rows left under the hints, which may follow the lines directly.
    local below = self.opts.bottom ~= nil
            and self.opts.bottom(width, height - #lines - #hints)
        or {}
    local bottom = height - #below

    self.extras = {}

    if self.opts.footer ~= nil then
        local footer, extras = self.opts.footer(width)

        if #footer > 0 then
            local gap = bottom - #lines - #footer - #hints

            for _ = 1, math.max(gap, 1) do
                table.insert(lines, render.line(''))
            end

            for index, item in pairs(extras) do
                self.extras[#lines + index] = item
            end

            vim.list_extend(lines, footer)
            bottom = #lines + #hints
        end
    end

    layout.bottom_hints(lines, hints, bottom, self.opts.padding.left)
    vim.list_extend(lines, below)

    vim.bo[self.buf].modifiable = true
    vim.api.nvim_buf_set_lines(self.buf, 0, -1, false, render.text_lines(lines))
    vim.bo[self.buf].modifiable = false
    render.apply(self.buf, lines)
end

--- The line of a row or footer item nearest to `lnum`, looking in
--- direction `dir` first; nil without either.
---@param lnum integer
---@param dir 1|-1
---@return integer?
function Tree:nearest(lnum, dir)
    local last = vim.api.nvim_buf_line_count(self.buf)

    for _, step in ipairs({ dir, -dir }) do
        local l = lnum

        while l >= 1 and l <= last do
            if self.items[l] ~= nil or self.extras[l] ~= nil then
                return l
            end

            l = l + step
        end
    end

    return nil
end

--- Snap the cursor to a row or footer item and tell the page's owner what
--- it is on.
---@param lnum integer
---@param prev integer
function Tree:on_cursor(lnum, prev)
    local target = self:nearest(lnum, lnum < prev and -1 or 1)

    if target ~= nil and target ~= lnum then
        vim.api.nvim_win_set_cursor(0, { target, 0 })
    end

    self.lnum = target or lnum

    local row = self.items[self.lnum]

    if row ~= nil then
        self.opts.on_select(row.node)
    elseif self.extras[self.lnum] ~= nil then
        self.opts.on_select(nil, self.extras[self.lnum])
    end
end

--- The footer item under the cursor.
---@return any
function Tree:extra()
    return self.extras[self.lnum]
end

--- The node under the cursor.
---@return (IterTreeDir|IterTreeFile)?
function Tree:node()
    local row = self.items[self.lnum]

    return row and row.node
end

--- The file under the cursor; nil on a directory.
---@return IterTreeFile?
function Tree:file()
    local node = self:node()

    return node ~= nil and node.kind == 'file' and node or nil
end

--- The line of the row of `path`, a file or directory path, nil while it is
--- not visible.
---@param path string
---@return integer?
function Tree:line_of(path)
    for lnum, row in pairs(self.items) do
        if row.node.path == path then
            return lnum
        end
    end

    return nil
end

--- Open the directories that hold `path`, so its row shows at the next
--- render.
---@param path string
function Tree:open_to(path)
    for _, dir in ipairs(tree.ancestors(path)) do
        self.collapsed[dir] = nil
    end
end

--- Close directory `dir`, or open it when it is closed.
---@param dir IterTreeDir
function Tree:toggle(dir)
    local closed = false

    for _, span in ipairs(dir.spans) do
        closed = closed or self.collapsed[span] == true
    end

    if closed then
        for _, span in ipairs(dir.spans) do
            self.collapsed[span] = nil
        end
    else
        self.collapsed[dir.path] = true
    end
end

--- Close every directory, the ones inside closed directories included.
--- Returns the node whose row the cursor belongs on: the top directory that
--- holds the node under the cursor, or the node itself at the top level.
---@return (IterTreeDir|IterTreeFile)?
function Tree:collapse_all()
    local node = self:node()

    for _, row in ipairs(tree.rows(self.root, {})) do
        if row.node.kind == 'dir' then
            self.collapsed[row.node.path] = true

            if
                node ~= nil
                and row.depth == 0
                and vim.startswith(node.path, row.node.path)
            then
                node = row.node
            end
        end
    end

    return node
end

--- Open every directory. Returns the node under the cursor.
---@return (IterTreeDir|IterTreeFile)?
function Tree:expand_all()
    self.collapsed = {}

    return self:node()
end

--- Close every directory that holds one of `paths` and whose files all
--- pass `done` (files for which `done` returns nil don't count, and a
--- directory with none stays as it is). Returns the outermost directory
--- that closed over the node under the cursor, or nil.
---@param paths string[]
---@param done fun(file: IterTreeFile): boolean?
---@return IterTreeDir?
function Tree:collapse_done(paths, done)
    vim.validate('paths', paths, 'table')
    vim.validate('done', done, 'function')

    ---@type table<string, true>
    local touched = {}

    for _, path in ipairs(paths) do
        touched[path] = true
    end

    ---@type table<string, IterTreeDir>
    local closed = {}

    ---@param dir IterTreeDir
    ---@return boolean has_touched
    ---@return integer counted
    ---@return boolean all_done
    local function walk(dir)
        local has_touched, counted, all_done = false, 0, true

        for _, child in ipairs(dir.children) do
            if child.kind == 'dir' then
                ---@cast child IterTreeDir
                local sub_touched, sub_counted, sub_done = walk(child)

                has_touched = has_touched or sub_touched
                counted = counted + sub_counted
                all_done = all_done and sub_done
            else
                ---@cast child IterTreeFile
                has_touched = has_touched or touched[child.path] == true

                local ok = done(child)

                if ok ~= nil then
                    counted = counted + 1
                    all_done = all_done and ok
                end
            end
        end

        if dir ~= self.root and has_touched and counted > 0 and all_done then
            self.collapsed[dir.path] = true
            closed[dir.path] = dir
        end

        return has_touched, counted, all_done
    end

    walk(self.root)

    local node = self:node()

    if node == nil then
        return nil
    end

    for _, row in ipairs(tree.rows(self.root, {})) do
        local dir = row.node

        if
            dir.kind == 'dir'
            and closed[dir.path] ~= nil
            and node.path ~= dir.path
            and vim.startswith(node.path, dir.path)
        then
            ---@cast dir IterTreeDir
            return dir
        end
    end

    return nil
end

--- Fold the directory under the cursor: `toggle` closes or opens it,
--- `collapse` closes it, `expand` opens it. On a file `toggle` and
--- `collapse` close the file's directory. `collapse_all` and `expand_all`
--- fold every directory. Returns the node whose row the cursor belongs on,
--- or nil when nothing applies or no node is under the cursor.
---@param action IterTreeFold
---@return (IterTreeDir|IterTreeFile)?
function Tree:fold(action)
    if action == 'collapse_all' then
        return self:collapse_all()
    elseif action == 'expand_all' then
        return self:expand_all()
    end

    local node = self:node()

    if node == nil then
        return nil
    end

    if node.kind == 'file' then
        local parent = action ~= 'expand' and self:parent(node)

        if not parent then
            return nil
        end

        node = parent
    end

    ---@cast node IterTreeDir
    local closed = false

    for _, span in ipairs(node.spans) do
        closed = closed or self.collapsed[span] == true
    end

    if action == 'toggle' or (action == 'collapse') ~= closed then
        self:toggle(node)
    end

    return node
end

--- The directory that holds `node`, nil at the top level. Nodes match by
--- path, so a node of an earlier read finds its place in the current tree.
---@param node IterTreeDir|IterTreeFile
---@return IterTreeDir?
function Tree:parent(node)
    local found

    local function walk(dir)
        for _, child in ipairs(dir.children) do
            if child.kind == node.kind and child.path == node.path then
                found = dir
                return
            elseif child.kind == 'dir' then
                walk(child)
            end
        end
    end

    walk(self.root)

    return found ~= self.root and found or nil
end

--- Wipe the page's buffer.
function Tree:close()
    if vim.api.nvim_buf_is_valid(self.buf) then
        vim.api.nvim_buf_delete(self.buf, { force = true })
    end
end

return M
