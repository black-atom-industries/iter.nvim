local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo

local R = H.R
local V = R .. '.view'

--- `f.lua`: a changed line, a deleted line, two added lines, far enough apart
--- to be chunks of their own, and a second hunk where line 45 changes.
---@return string
local function create_repo()
    local lines = {}

    for i = 1, 60 do
        lines[i] = 'local v = ' .. i
    end

    local path = helpers.create_repo({ ['f.lua'] = lines })
    local new = vim.deepcopy(lines)

    new[3] = 'local v = 3 + 0'
    new[45] = 'local v = 45 + 0'
    table.insert(new, 9, 'local w = 1')
    table.insert(new, 10, 'local w = 2')
    table.remove(new, 5)
    helpers.write_file(vim.fs.joinpath(path, 'f.lua'), new)

    return path
end

--- Make the child believe a terminal with images is attached: its writes to
--- the terminal land in `_G.sent`. It places images relative to others
--- unless `relative` is false.
---@param relative? boolean
local function terminal_with_images(relative)
    child.lua(
        [[
        local relative = ...
        _G.sent = {}
        _G.notes = {}
        vim.env.TMUX = nil
        vim.o.termguicolors = true
        vim.notify = function(msg) table.insert(_G.notes, msg) end
        vim.api.nvim_ui_send = function(bytes)
            table.insert(_G.sent, bytes)
        end
        vim.api.nvim_list_uis = function()
            return { { stdout_tty = true } }
        end
        local graphics = require('iter.graphics')
        graphics.probe()
        for _, sequence in ipairs({
            '\27_Gi=' .. 0x1A0000 .. ';OK\27\\',
            '\27_Gi=' .. (0x1A0000 - 1) .. ';'
                .. (relative and 'ENOPARENT: parent image not found' or 'OK')
                .. '\27\\',
            '\27[?62;22c',
        }) do
            vim.api.nvim_exec_autocmds('TermResponse', {
                data = { sequence = sequence },
            })
        end
    ]],
        { relative ~= false }
    )
    helpers.wait_until(child, [[require('iter.graphics').on()]])
end

local function open_split()
    H.open(child)
    helpers.wait_until(child, V .. ':is_shown()')
    child.lua('vim.api.nvim_set_current_win(' .. R .. '.diff_win)')
    child.type_keys('gl')
    helpers.wait_until(child, V .. '.old ~= nil')
end

---@return integer
local function images_sent()
    return child.lua_get([[(function()
        local count = 0
        for _, bytes in ipairs(_G.sent) do
            if bytes:find('a=T', 1, true) then
                count = count + 1
            end
        end
        return count
    end)()]])
end

---@param text string
---@return integer
local function line_of(text)
    return child.lua_get([[(function(text)
            local lines = vim.api.nvim_buf_get_lines(]] .. V .. [[.buf, 0, -1, false)
            for lnum, line in ipairs(lines) do
                if line == text then
                    return lnum
                end
            end
        end)(...)]], { text })
end

--- Row kinds of both panes as `old | new`.
---@return string[]
local function kinds()
    return child.lua_get([[(function()
        local v = ]] .. V .. [[
        local out = {}
        for lnum, row in ipairs(v.rows) do
            out[lnum] = v.old.rows[lnum].kind .. ' | ' .. row.kind
        end
        return out
    end)()]])
end

--- The lines of the pane on `side`.
---@param side 'old'|'new'
---@return string[]
local function pane_lines(side)
    return child.lua_get([[(function(side)
        local v = ]] .. V .. [[
        local pane = side == 'old' and v.old or v
        return vim.api.nvim_buf_get_lines(pane.buf, 0, -1, false)
    end)(...)]], { side })
end

--- Focus the pane on `side` and put its cursor on `lnum`.
---@param side 'old'|'new'
---@param lnum integer
local function cursor_in(side, lnum)
    child.lua([[
        local side, lnum = ...
        local v = ]] .. V .. [[
        local pane = side == 'old' and v.old or v
        vim.api.nvim_set_current_win(pane.win)
        vim.api.nvim_win_set_cursor(pane.win, { lnum, 0 })
        v:sync(pane)
    ]], { side, lnum })
    child.cmd('redraw')
end

--- The cursor line of the current window.
---@return integer
local function cursor_line()
    return child.lua_get('vim.api.nvim_win_get_cursor(0)[1]')
end

---@param args string[]
---@return string
local function git_out(args)
    return helpers.git(repo, args)
end

local T = new_set({
    hooks = {
        pre_case = function()
            repo = create_repo()
            helpers.start_child(child, repo, { lines = 30, columns = 120 })
            child.lua(
                [[require('iter').config = require('iter.config').resolve({ status = { style = 'drawer' } })]]
            )
            terminal_with_images()
        end,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['gutter'] = new_set()

T['gutter']['sits between the old and the new numbers'] = function()
    open_split()

    local config = child.lua_get(
        'vim.api.nvim_win_get_config(' .. V .. '.gutter.canvas.win)'
    )
    local height = child.lua_get('vim.api.nvim_win_get_height(' .. V .. '.win)')

    eq(config.relative, 'win')
    eq(config.win, child.lua_get(V .. '.win'))
    eq(config.width, 5)
    -- Right of the old side's number, three digits at least, a blank and
    -- the sign.
    eq(config.col, 5)
    eq(config.height, height)
    eq(config.focusable, false)
    eq(config.zindex, 1)
end

T['gutter']['a cover one cell wide sits on the separator'] = function()
    open_split()

    local config = child.lua_get(
        'vim.api.nvim_win_get_config(' .. V .. '.gutter.cover.win)'
    )

    eq(config.relative, 'win')
    eq(config.win, child.lua_get(V .. '.win'))
    eq(config.width, 1)
    eq(config.col, -1)
    eq(
        config.height,
        child.lua_get('vim.api.nvim_win_get_height(' .. V .. '.win)')
    )
    eq(config.focusable, false)
    eq(config.zindex, 1)
    eq(
        child.lua_get(
            'vim.api.nvim_win_get_position('
                .. V
                .. '.old.win)[2] + vim.api.nvim_win_get_width('
                .. V
                .. '.old.win)'
        ),
        child.lua_get('vim.api.nvim_win_get_position(' .. V .. '.win)[2] - 1')
    )

    local cover = child.lua_get(V .. '.gutter.cover.id')

    eq(
        child.lua_get(
            [[(function(id)
                return vim.iter(_G.sent):any(function(bytes)
                    return bytes:find('a=T', 1, true) ~= nil
                        and bytes:find('i=' .. id .. ',p=1,s=', 1, true) ~= nil
                end)
            end)(...)]],
            { cover }
        ),
        true
    )
end

T['gutter']['the float does not follow the binds'] = function()
    open_split()

    local win = V .. '.gutter.canvas.win'

    eq(child.lua_get('vim.wo[' .. win .. '].scrollbind'), false)
    eq(child.lua_get('vim.wo[' .. win .. '].cursorbind'), false)
    eq(child.lua_get('vim.wo[' .. V .. '.win].scrollbind'), true)
    child.type_keys('<C-f>')
    eq(child.lua_get([[vim.fn.line('w0', ]] .. win .. ')'), 1)
end

--- The text width of each pane's window, left to right: its width without
--- its rail.
---@return integer[]
local function text_widths()
    return child.lua_get([[(function()
        local out = {}
        for _, pane in ipairs(]] .. V .. [[:panes()) do
            local info = vim.fn.getwininfo(pane.win)[1]
            table.insert(out, info.width - info.textoff)
        end
        return out
    end)()]])
end

T['gutter']['the old side has no rail, the new side holds both'] = function()
    open_split()

    local old =
        child.lua_get('vim.fn.getwininfo(' .. V .. '.old.win)[1].textoff')
    local new = child.lua_get('vim.fn.getwininfo(' .. V .. '.win)[1].textoff')

    eq(old, 0)
    eq(
        child.lua_get(
            [[vim.api.nvim_eval_statusline(vim.wo[]]
                .. V
                .. [[.old.win].statuscolumn, {
            winid = ]]
                .. V
                .. [[.old.win,
            use_statuscol_lnum = 3,
        }).str]]
        ),
        ''
    )
    -- Three digits, a blank and the sign per side, the gutter, a blank.
    eq(new, 2 * 3 + 5 + 5)
end

T['gutter']['leaves both sides the same width of text'] = function()
    open_split()

    local widths = text_widths()

    eq(widths[2] - widths[1] >= 0 and widths[2] - widths[1] <= 1, true)
    eq(
        child.lua_get(
            '{ '
                .. V
                .. ':text_width('
                .. V
                .. '.old), '
                .. V
                .. ':text_width() }'
        ),
        widths
    )
end

T['gutter']['filler rows are blank'] = function()
    open_split()

    local catch_up = child.lua_get([[(function()
        local v = ]] .. V .. [[
        for lnum, row in ipairs(v.old.rows) do
            if row.kind == 'filler' then
                local rail = vim.api.nvim_eval_statusline(
                    vim.wo[v.win].statuscolumn,
                    { winid = v.win, use_statuscol_lnum = lnum }
                ).str
                local marks = vim.api.nvim_buf_get_extmarks(
                    v.old.buf, -1, { lnum - 1, 0 }, { lnum - 1, -1 }, {}
                )
                return { rail = rail, marks = #marks }
            end
        end
        return vim.NIL
    end)()]])

    eq(type(catch_up), 'table')
    -- The old side's half, three digits, a blank and the sign, stays blank.
    eq(catch_up.rail:sub(1, 5), '     ')
    eq(catch_up.marks, 0)

    local marks = child.lua_get([[(function()
        local v = ]] .. V .. [[
        local count = 0
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(
            v.old.buf, -1, 0, -1, { details = true }
        )) do
            local text = mark[4].virt_text and mark[4].virt_text[1][1] or ''
            if text:find('╱', 1, true) then
                count = count + 1
            end
        end
        return count
    end)()]])

    eq(marks, 0)
end

T['gutter']['stays under the other floats'] = function()
    open_split()
    child.type_keys('?')

    local zindex = child.lua_get([[(function()
        local top = 0
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
            top = math.max(top, vim.api.nvim_win_get_config(win).zindex or 0)
        end
        return top
    end)()]])

    eq(zindex > 1, true)
end

T['gutter']['follows the height of its window'] = function()
    open_split()

    child.lua('vim.o.lines = 20')
    helpers.wait_until(
        child,
        'vim.api.nvim_win_get_height('
            .. V
            .. '.gutter.canvas.win) == vim.api.nvim_win_get_height('
            .. V
            .. '.win)'
    )

    local lines = child.lua_get(
        'vim.api.nvim_buf_line_count(' .. V .. '.gutter.canvas.buf)'
    )

    eq(lines, child.lua_get('vim.api.nvim_win_get_height(' .. V .. '.win)'))
end

T['gutter']['closes with the split and frees the image'] = function()
    open_split()

    local win = child.lua_get(V .. '.gutter.canvas.win')
    local id = child.lua_get(V .. '.gutter.canvas.id')
    local cover = child.lua_get(V .. '.gutter.cover.win')
    local cover_id = child.lua_get(V .. '.gutter.cover.id')

    child.type_keys('gl')
    helpers.wait_until(child, V .. '.old == nil')

    eq(child.lua_get('vim.api.nvim_win_is_valid(' .. win .. ')'), false)
    eq(child.lua_get('vim.api.nvim_win_is_valid(' .. cover .. ')'), false)
    eq(child.lua_get(V .. '.gutter == nil'), true)
    for _, freed in ipairs({ cover_id, id }) do
        eq(
            child.lua_get(
                [[vim.tbl_contains(_G.sent, require('iter.graphics.protocol').delete(...))]],
                { freed }
            ),
            true
        )
    end
end

T['gutter']['closes with the review'] = function()
    open_split()

    local win = child.lua_get(V .. '.gutter.canvas.win')

    child.type_keys('q')
    helpers.wait_until(child, R .. ' == nil')
    eq(child.lua_get('vim.api.nvim_win_is_valid(' .. win .. ')'), false)
end

T['gutter']['leaves the status sidebar a tab it can restore'] = function()
    child.lua(
        [[require('iter').config = require('iter.config').resolve({ status = { style = 'sidebar' } })]]
    )

    local before = child.lua_get('vim.api.nvim_tabpage_list_wins(0)')
    local sizes = child.fn.winrestcmd()

    child.cmd('Iter status')
    helpers.wait_until(
        child,
        [[require('iter').drawer ~= nil]]
            .. [[ and require('iter').drawer.preview.view ~= nil]]
            .. [[ and require('iter').drawer.preview.view:is_shown()]]
    )
    child.lua([[require('iter').drawer.preview.view:set_layout('split')]])
    helpers.wait_until(
        child,
        [[require('iter').drawer.preview.view.gutter ~= nil]]
    )
    child.lua([[require('iter').drawer:close()]])

    eq(child.lua_get('vim.api.nvim_tabpage_list_wins(0)'), before)
    eq(child.fn.winrestcmd(), sizes)
end

T['image'] = new_set()

T['image']['is sent once for one picture'] = function()
    open_split()

    local sent = images_sent()

    eq(sent >= 1, true)
    child.lua(V .. ':draw_gutter()')
    eq(images_sent(), sent)
end

T['image']['is sent again when the view scrolls past a change'] = function()
    open_split()

    local sent = images_sent()

    child.type_keys('<C-e>')
    helpers.wait_until(child, 'vim.fn.line("w0", ' .. V .. '.win) == 2')
    eq(images_sent() > sent, true)
end

--- Put the cursor on `lnum` of the new side.
---@param lnum integer
local function cursor_to(lnum)
    child.lua(
        'vim.api.nvim_win_set_cursor(' .. V .. '.win, { ' .. lnum .. ', 0 })'
    )
    child.lua(V .. ':sync(' .. V .. ')')
    child.cmd('redraw')
end

--- The screen attribute past the end of `lnum`'s text in the new side.
---@param lnum integer
---@return string
local function attr_past_text(lnum)
    local position = child.lua_get([[(function(lnum)
            local win = ]] .. V .. [[.win
            return {
                row = vim.fn.screenpos(win, lnum, 1).row,
                edge = vim.api.nvim_win_get_position(win)[2]
                    + vim.api.nvim_win_get_width(win),
            }
        end)(...)]], { lnum })

    return child.get_screenshot().attr[position.row][position.edge]
end

T['active chunk'] = new_set()

T['active chunk']['follows the cursor into a chunk and out'] = function()
    open_split()

    local added = line_of('local w = 1')

    cursor_to(added)

    local chunk = V .. '.gutter.active'

    eq(child.lua_get(chunk .. '.new_first'), added)
    eq(child.lua_get(chunk .. '.new_last'), added + 1)

    cursor_to(line_of('local v = 1'))
    eq(child.lua_get(chunk .. ' == nil'), true)
end

T['active chunk']['tints its rows and its rail, then lets go'] = function()
    open_split()

    local added = line_of('local w = 1')
    local other = added + 1

    child.o.cursorline = false
    cursor_to(line_of('local v = 1'))

    local plain = attr_past_text(other)

    cursor_to(added)

    if attr_past_text(other) == plain then
        error('the other row of the chunk under the cursor keeps its tint')
    end

    local highlights = child.lua_get([[(function(lnum)
            local win = ]] .. V .. [[.win
            return vim.api.nvim_eval_statusline(vim.wo[win].statuscolumn, {
                winid = win,
                use_statuscol_lnum = lnum,
                highlights = true,
            }).highlights
        end)(...)]], { other })

    eq(highlights[#highlights].group, 'IterDiffAddCursor')

    cursor_to(line_of('local v = 1'))
    eq(attr_past_text(other), plain)
end

T['active chunk']['survives a redraw of the view'] = function()
    open_split()

    local added = line_of('local w = 1')

    cursor_to(added)

    local tinted = attr_past_text(added + 1)

    child.lua(V .. ':show_document(' .. V .. '.document)')
    child.cmd('redraw')
    eq(attr_past_text(added + 1), tinted)
end

T['screen rows'] = new_set()

T['screen rows']['an annotation moves the chunks below it'] = function()
    open_split()

    local context = line_of('local v = 1')
    local added = line_of('local w = 1')

    child.lua(
        [[
        local lnum = ...
        local v = require('iter').current_review.view
        for _, pane in ipairs(v:panes()) do
            vim.api.nvim_buf_set_extmark(pane.buf, vim.api.nvim_create_namespace('t'),
                lnum - 1, 0, { virt_lines = { { { 'a', 'Normal' } }, { { 'b', 'Normal' } } } })
        end
        v:draw_gutter()
    ]],
        { context }
    )
    child.cmd('redraw')

    local shape_row = child.lua_get([[(function(added)
            local v = ]] .. V .. [[
            local win = v.win
            local top = vim.fn.line('w0', win)
            local position = vim.fn.screenpos(win, added, 1)
            local origin = vim.api.nvim_win_get_position(win)[1]
            return {
                screen = position.row - origin - 1,
                text = vim.api.nvim_win_text_height(win, {
                    start_row = top - 1,
                    end_row = added - 2,
                }).all,
            }
        end)(...)]], { added })

    eq(shape_row.text, shape_row.screen)
end

T['packed'] = new_set()

T['packed']['each side of a hunk keeps its own height'] = function()
    open_split()

    local old, new = pane_lines('old'), pane_lines('new')

    eq(child.lua_get(V .. '.document.packed'), true)
    eq(kinds(), {
        'header | header',
        'hunk | hunk',
        'context | context',
        'context | context',
        'del | add',
        'context | context',
        'del | context',
        'context | context',
        'context | context',
        'context | add',
        'context | add',
        'context | context',
        'context | context',
        'filler | context',
        'gap | gap',
        'hunk | hunk',
        'context | context',
        'context | context',
        'context | context',
        'del | add',
        'context | context',
        'context | context',
        'context | context',
        'gap | gap',
    })
    eq({ old[7], new[7] }, { 'local v = 5', 'local v = 6' })
    eq({ old[10], new[10] }, { 'local v = 8', 'local w = 1' })
    eq({ old[14], new[14] }, { '', 'local v = 11' })
    eq({ old[20], new[20] }, { 'local v = 45', 'local v = 45 + 0' })
end

T['packed']['screenshot side by side'] = function()
    open_split()
    child.type_keys('gg')

    -- The ribbons are an image, which a screenshot can't hold.
    child.lua(V .. '.gutter:hide()')
    helpers.expect_screenshot(child, 'review-split-ribbons')
end

T['packed'][']c stops at each change from either pane'] = function()
    open_split()

    ---@param side 'old'|'new'
    ---@return integer[]
    local function stops(side)
        local out = {}

        cursor_in(side, 3)

        for _ = 1, 5 do
            child.type_keys(']c')
            table.insert(out, cursor_line())
        end

        return out
    end

    eq(stops('new'), { 5, 6, 10, 20, 20 })
    eq(stops('old'), { 5, 7, 10, 20, 20 })

    cursor_in('old', 12)
    child.type_keys('[c')
    eq(cursor_line(), 10)

    cursor_in('new', 8)
    child.type_keys('[c')
    eq(cursor_line(), 6)
end

T['packed']['the active change follows the side of the cursor'] = function()
    open_split()

    ---@param side 'old'|'new'
    ---@return integer[]
    local function tinted(side)
        return child.lua_get([[(function(side)
            local v = ]] .. V .. [[
            local pane = side == 'old' and v.old or v
            local ns = vim.api.nvim_create_namespace('iter.diff.active')
            local out = {}
            for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(pane.buf, ns, 0, -1, {})) do
                table.insert(out, mark[2] + 1)
            end
            return out
        end)(...)]], { side })
    end

    cursor_in('old', 7)
    eq(child.lua_get(V .. '.gutter.active.old_first'), 7)
    eq({ tinted('old'), tinted('new') }, { { 7 }, {} })

    cursor_in('new', 7)
    eq(child.lua_get(V .. '.gutter.active == nil'), true)

    cursor_in('new', 10)
    eq({ tinted('old'), tinted('new') }, { {}, { 10, 11 } })
end

--- Open the split wide enough for the header's counter beside its other
--- stats.
local function open_wide_split()
    child.o.columns = 200
    open_split()
end

--- The counter in the right part of the file's header, which only the new
--- pane shows.
---@return string
local function counter()
    return child.lua_get([[(function()
        local v = ]] .. V .. [[
        local ns = vim.api.nvim_create_namespace('iter.diff')
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(v.buf, ns, 0, 0, { details = true })) do
            if mark[4].virt_text_pos == 'right_align' then
                local text = ''
                for _, chunk in ipairs(mark[4].virt_text) do
                    text = text .. chunk[1]
                end
                return text:match('(%S+) · %+')
            end
        end
    end)()]])
end

T['packed']['the header counts the change of either pane, origin rows included'] = function()
    open_wide_split()

    eq(counter(), '4')

    cursor_in('new', 6)
    eq(counter(), '2/4')
    cursor_in('new', 7)
    eq(counter(), '4')
    cursor_in('old', 6)
    eq(counter(), '4')
    cursor_in('old', 7)
    eq(counter(), '2/4')
    cursor_in('old', 10)
    eq(counter(), '3/4')
    cursor_in('new', 11)
    eq(counter(), '3/4')
    cursor_in('new', 20)
    eq(counter(), '4/4')
end

T['packed']['the header counts again when the cursor switches panes'] = function()
    open_wide_split()

    -- New line 6 is the origin of the deleted line, old line 6 context.
    cursor_in('new', 6)
    eq(counter(), '2/4')
    child.type_keys('<C-w>h')
    eq(
        child.lua_get('vim.api.nvim_get_current_win() == ' .. V .. '.old.win'),
        true
    )
    eq(counter(), '4')
    child.type_keys('<C-w>l')
    eq(counter(), '2/4')
end

T['packed']['sync from the old pane counts from the line it gives the view'] = function()
    open_wide_split()

    -- With the tree focused, the old pane's line 10 goes to the new pane,
    -- where it is the first added line.
    child.lua([[
        local v = ]] .. V .. [[
        vim.api.nvim_set_current_win(]] .. H.LIST_WIN .. [[)
        vim.api.nvim_win_set_cursor(v.win, { 3, 0 })
        vim.api.nvim_win_set_cursor(v.old.win, { 10, 0 })
        v:sync(v.old)
    ]])

    eq(child.lua_get('vim.api.nvim_win_get_cursor(' .. V .. '.win)[1]'), 10)
    eq(counter(), '3/4')
end

--- The highlight groups of the new side's rail on `lnum`, each as the cell
--- it starts at, from 0, and its name.
---@param lnum integer
---@return string[]
local function rail_groups(lnum)
    return child.lua_get([[(function(lnum)
            local win = ]] .. V .. [[.win
            local out = {}
            for _, hl in ipairs(vim.api.nvim_eval_statusline(vim.wo[win].statuscolumn, {
                winid = win,
                use_statuscol_lnum = lnum,
                highlights = true,
            }).highlights) do
                table.insert(out, hl.start .. ' ' .. hl.group)
            end
            return out
        end)(...)]], { lnum })
end

T['packed']['the rail of the old pane marks its side of the active change'] = function()
    open_split()
    cursor_in('old', 7)
    child.lua('vim.wo[' .. V .. '.old.win].cursorline = false')
    child.lua('vim.wo[' .. V .. '.win].cursorline = false')

    eq(rail_groups(7)[1], '0 IterDiffDeleteCursor')
end

T['packed']['a redraw keeps the cursor on its line of the old pane'] = function()
    open_split()
    cursor_in('old', 11)
    child.lua(V .. ':show_document(' .. V .. '.document)')

    eq(cursor_line(), 11)
    eq(pane_lines('old')[11], 'local v = 9')
end

--- Write `f.lua` with three lines added after line 10 and line 12 deleted,
--- in one hunk, and lines 40 to 42 deleted in another.
local function write_uneven()
    local lines = {}

    for i = 1, 60 do
        if i == 11 then
            vim.list_extend(
                lines,
                { 'local a = 1', 'local a = 2', 'local a = 3' }
            )
        end

        if i ~= 12 and (i < 40 or i > 42) then
            table.insert(lines, 'local v = ' .. i)
        end
    end

    helpers.write_file(vim.fs.joinpath(repo, 'f.lua'), lines)
end

T['packed']['a rebuild keeps the cursor and the top line on a catch-up row'] = function()
    write_uneven()
    open_split()
    eq({ kinds()[12], kinds()[22] }, { 'filler | context', 'context | filler' })

    for _, spot in ipairs({ { 'old', 12 }, { 'new', 22 } }) do
        cursor_in(spot[1], spot[2])
        child.type_keys('zt')
        eq({ cursor_line(), child.lua_get("vim.fn.line('w0')") }, {
            spot[2],
            spot[2],
        })

        child.lua(V .. ':show_document(' .. V .. '.document)')

        eq({ cursor_line(), child.lua_get("vim.fn.line('w0')") }, {
            spot[2],
            spot[2],
        })
    end
end

T['packed']['s on a catch-up row stages its hunk'] = function()
    open_split()
    eq(kinds()[14], 'filler | context')
    cursor_in('old', 14)
    child.type_keys('s')
    helpers.wait_until(child, '#' .. R .. '.changes.staged == 1')

    local staged = git_out({ 'diff', '--cached' })

    eq(staged:find('+local w = 1', 1, true) ~= nil, true)
    eq(staged:find('45 + 0', 1, true), nil)
end

T['packed']['s in the new pane stages the hunk of its line'] = function()
    open_split()
    cursor_in('new', 20)
    child.type_keys('s')
    helpers.wait_until(child, '#' .. R .. '.changes.staged == 1')

    local staged = git_out({ 'diff', '--cached' })

    eq(staged:find('+local v = 45 + 0', 1, true) ~= nil, true)
    eq(staged:find('local w = 1', 1, true), nil)
end

T['packed']['visual s in the old pane stages its lines and their partners'] = function()
    open_split()
    cursor_in('old', 5)
    -- Down to `local v = 9`, which faces the second added line.
    child.type_keys('V', '6j', 's')
    helpers.wait_until(child, '#' .. R .. '.changes.staged == 1')

    eq(
        git_out({ 'diff', '--cached', '--unified=0' }):match('@@.*'),
        '@@ -3 +3 @@ local v = 2\n-local v = 3\n+local v = 3 + 0\n'
            .. '@@ -5 +4,0 @@ local v = 4\n-local v = 5\n'
    )
end

T['packed']['visual s over old lines that face added ones stages nothing'] = function()
    open_split()
    cursor_in('old', 10)
    child.type_keys('V', 'j', 's')
    helpers.wait_until(
        child,
        [[vim.iter(_G.notes):any(function(note)
            return note:find('No added or deleted lines selected', 1, true) ~= nil
        end)]]
    )

    eq(git_out({ 'diff', '--cached', '--name-only' }), '')
end

T['packed']['visual s in the new pane stages the added lines'] = function()
    open_split()
    cursor_in('new', 10)
    child.type_keys('V', 'j', 's')
    helpers.wait_until(child, '#' .. R .. '.changes.staged == 1')

    eq(
        git_out({ 'diff', '--cached', '--unified=0' }):match('@@.*'),
        '@@ -8,0 +9,2 @@ local v = 8\n+local w = 1\n+local w = 2\n'
    )
end

T['packed']['expanding a gap between two hunks keeps the lines level'] = function()
    open_split()
    cursor_in('old', 15)
    eq(kinds()[15], 'gap | gap')
    child.type_keys('<CR>')

    local old, new = pane_lines('old'), pane_lines('new')

    eq(#old, #new)
    eq({ old[14], new[14] }, { '', 'local v = 11' })
    eq({ old[15], new[15] }, { 'local v = 12', 'local v = 12' })
    eq(child.lua_get(V .. '.document.packed'), true)
end

--- The lines, per pane, that the namespace `name` has a mark on.
---@param name string
---@return integer[][]
local function marked_lines(name)
    return child.lua_get([[(function(name)
        local v = ]] .. V .. [[
        local ns = vim.api.nvim_create_namespace(name)
        local out = {}
        for _, pane in ipairs(v:panes()) do
            local lnums = {}
            for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(pane.buf, ns, 0, -1, {})) do
                table.insert(lnums, mark[2] + 1)
            end
            table.insert(out, lnums)
        end
        return out
    end)(...)]], { name })
end

--- Annotate the cursor line or the selection with `body` and wait for it,
--- the `count`th annotation, the first by default.
---@param body string
---@param count? integer
local function annotate(body, count)
    child.type_keys('a')
    helpers.wait_until(child, [[require('iter.annotations.editor').is_shown()]])
    child.type_keys(body, '<C-s>')
    helpers.wait_until(child, '#' .. R .. '.annotations == ' .. (count or 1))
    child.cmd('redraw')
end

T['packed']['an annotation on context in the old pane sits under its new-side line'] = function()
    open_split()
    cursor_in('old', 8)
    eq(pane_lines('old')[8], 'local v = 6')
    annotate('Context note')

    eq(child.lua_get(R .. '.annotations[1].anchor.side'), 'new')
    eq(marked_lines('iter.diff.annotations'), { { 7 }, { 7 } })
end

T['packed']['an old-side range ending on context sits under its old-side line'] = function()
    open_split()
    cursor_in('old', 7)
    child.type_keys('V', 'j')
    annotate('Old note')

    eq(child.lua_get(R .. '.annotations[1].anchor.side'), 'old')
    eq(marked_lines('iter.diff.annotations'), { { 8 }, { 8 } })
    eq(marked_lines('iter.diff.annotation_text'), { { 7, 8 }, {} })
end

T['packed'][']a and [a visit every annotated line in screen order'] = function()
    write_uneven()
    open_split()

    -- The deleted line on old line 8 sits above the added line on new
    -- line 9, though it comes after it in the file's rows.
    local spots = { { 'new', 4 }, { 'new', 9 }, { 'old', 8 }, { 'old', 20 } }

    for count, spot in ipairs(spots) do
        cursor_in(spot[1], spot[2])
        annotate('Note ' .. count, count)
    end

    eq(
        child.lua_get([[vim.tbl_map(function(a)
            return a.anchor.side
        end, ]] .. R .. [[.annotations)]]),
        { 'new', 'new', 'old', 'old' }
    )

    local last = #pane_lines('new')

    ---@param side 'old'|'new'
    ---@param from integer
    ---@param key string
    ---@return integer[]
    local function stops(side, from, key)
        local out = {}

        cursor_in(side, from)

        for _ = 1, 5 do
            child.type_keys(key)
            table.insert(out, cursor_line())
        end

        return out
    end

    for _, side in ipairs({ 'old', 'new' }) do
        eq(stops(side, 1, ']a'), { 4, 8, 9, 20, 20 })
        eq(stops(side, last, '[a'), { 20, 9, 8, 4, 4 })
    end
end

T['rail'] = new_set()

--- The new side's rail on `lnum` as the screen shows it, with the gutter's
--- floats closed, since their cells hold placeholders.
---@param lnum integer
---@return string
local function rail_on_screen(lnum)
    child.lua(V .. '.gutter:hide()')
    child.cmd('redraw')

    return child.lua_get([[(function(lnum)
        local win = ]] .. V .. [[.win
        local info = vim.fn.getwininfo(win)[1]
        local row = vim.fn.screenpos(win, lnum, 1).row
        local out = ''
        for col = info.wincol, info.wincol + info.textoff - 1 do
            out = out .. vim.fn.screenstring(row, col)
        end
        return out
    end)(...)]], { lnum })
end

T['rail']['shows both sides numbers and signs around the gutter'] = function()
    open_split()

    local gutter = string.rep(' ', 5)

    -- Context on both sides.
    eq(rail_on_screen(3), '  1  ' .. gutter .. '    1 ')
    -- A changed line: deleted on the left, added on the right.
    eq(rail_on_screen(5), '  3 -' .. gutter .. '+   3 ')
    -- A deleted line facing context.
    eq(rail_on_screen(7), '  5 -' .. gutter .. '    5 ')
    -- Context facing an added line.
    eq(rail_on_screen(10), '  8  ' .. gutter .. '+   8 ')
    -- A catch-up row facing context.
    eq(rail_on_screen(14), '     ' .. gutter .. '   12 ')
end

T['rail']['marks the change and the cursor line in both halves'] = function()
    open_split()
    child.lua('vim.wo[' .. V .. '.old.win].cursorline = false')
    child.lua('vim.wo[' .. V .. '.win].cursorline = false')
    cursor_in('new', 3)

    eq(rail_groups(5), { '0 IterDiffDeleteNr', '5 LineNr', '10 IterDiffAddNr' })
    eq(rail_groups(3)[1], '0 IterDiffNr')

    cursor_in('new', 5)
    eq(
        rail_groups(5),
        { '0 IterDiffDeleteCursor', '5 LineNr', '10 IterDiffAddCursor' }
    )

    -- Old line 7 is deleted, new line 7 context outside every change: the
    -- cursor line marks it through the old side's 'cursorline'.
    cursor_in('new', 7)
    eq(rail_groups(7)[1], '0 IterDiffDeleteNr')
    child.lua('vim.wo[' .. V .. '.old.win].cursorline = true')
    eq(rail_groups(7)[1], '0 IterDiffDeleteCursor')
end

T['rail']['grows with the digits, the panes even and the gutter beside them'] = function()
    local short, long = {}, {}

    for i = 1, 1200 do
        long[i] = 'local x = ' .. i
    end

    for i = 1, 5 do
        short[i] = 'local y = ' .. i
    end

    helpers.write_file(vim.fs.joinpath(repo, 'a.lua'), short)
    helpers.write_file(vim.fs.joinpath(repo, 'c.lua'), long)
    open_split()

    ---@param path string
    ---@param digits integer
    local function expect(path, digits)
        H.select(child, nil, path)
        helpers.wait_until(
            child,
            V .. '.files[1].path == "' .. path .. '" and ' .. V .. ':is_shown()'
        )
        helpers.wait_until(
            child,
            'vim.api.nvim_win_get_config('
                .. V
                .. '.gutter.canvas.win).col == '
                .. (digits + 2)
        )

        local widths = text_widths()

        eq(
            child.lua_get('vim.fn.getwininfo(' .. V .. '.win)[1].textoff'),
            2 * digits + 10
        )
        eq(widths[2] - widths[1] >= 0 and widths[2] - widths[1] <= 1, true)
    end

    -- Line numbers take three digits at least.
    expect('a.lua', 3)
    expect('c.lua', 4)
    expect('f.lua', 3)
    expect('c.lua', 4)
end

--- The local 'fillchars' of the window `win`, an expression for the child.
---@param win string
---@return string
local function local_fillchars(win)
    return child.lua_get(
        [[vim.api.nvim_get_option_value('fillchars', { scope = 'local', win = ]]
            .. win
            .. [[ })]]
    )
end

T['rail']['blanks the separator and keeps the other fillchars'] = function()
    child.o.fillchars = 'eob:x,fold:-,vert:|'
    open_split()

    eq(local_fillchars(V .. '.old.win'), 'eob:x,fold:-,vert: ')
    -- The new side's end of the buffer would show between the numbers.
    eq(local_fillchars(V .. '.win'), 'fold:-,vert:|,eob: ')

    child.lua(V .. '.gutter:hide()')
    child.cmd('redraw')
    eq(
        child.lua_get([[(function()
            local win = ]] .. V .. [[.win
            local row = vim.api.nvim_win_get_position(win)[1] + 3
            local col = vim.api.nvim_win_get_position(win)[2]
            return vim.fn.screenstring(row, col)
        end)()]]),
        ' '
    )
end

T['rail']['keeps a comma and a multibyte character in fillchars'] = function()
    child.o.fillchars = 'vert:┃,eob:·,fold:,'
    open_split()

    eq(child.lua_get(V .. '.old ~= nil and ' .. V .. '.gutter ~= nil'), true)
    eq(local_fillchars(V .. '.old.win'), 'eob:·,fold:,,vert: ')
    eq(local_fillchars(V .. '.win'), 'vert:┃,fold:,,eob: ')

    -- Without a local value before, the window has none after.
    child.type_keys('gl')
    helpers.wait_until(child, V .. '.old == nil')
    eq(local_fillchars(V .. '.win'), '')
end

T['rail']['gives each window back the fillchars it had'] = function()
    H.open(child)
    helpers.wait_until(child, V .. ':is_shown()')
    child.lua(
        [[vim.api.nvim_set_option_value('fillchars', 'fold:x', { scope = 'local', win = ]]
            .. R
            .. [[.diff_win })]]
    )
    child.lua('vim.api.nvim_set_current_win(' .. R .. '.diff_win)')
    child.type_keys('gl')
    helpers.wait_until(child, V .. '.old ~= nil')
    eq(local_fillchars(V .. '.win'), 'fold:x,eob: ')

    -- The old side's window gets a local value of its own while a UI that
    -- cannot be asked has the ribbons off, then they come back.
    child.lua([[
        vim.api.nvim_list_uis = function()
            return {}
        end
        vim.api.nvim_exec_autocmds('UIEnter', {})
    ]])
    helpers.wait_until(child, V .. '.gutter == nil')
    eq(local_fillchars(V .. '.old.win'), '')
    eq(local_fillchars(V .. '.win'), 'fold:x')
    child.lua(
        [[vim.api.nvim_set_option_value('fillchars', 'fold:y', { scope = 'local', win = ]]
            .. V
            .. [[.old.win })]]
    )
    terminal_with_images()
    helpers.wait_until(child, V .. '.gutter ~= nil')
    eq(local_fillchars(V .. '.old.win'), 'fold:y,vert: ')
    eq(local_fillchars(V .. '.win'), 'fold:x,eob: ')

    child.lua(
        [[vim.api.nvim_exec_autocmds('TermResponse', {
            data = { sequence = ... },
        })]],
        {
            '\27_Gi='
                .. child.lua_get(V .. '.gutter.canvas.id')
                .. ';ENOMEM:no room\27\\',
        }
    )
    helpers.wait_until(child, V .. '.gutter == nil')
    eq(local_fillchars(V .. '.old.win'), 'fold:y')
    eq(local_fillchars(V .. '.win'), 'fold:x')
end

T['rail']['gives the window its fillchars back after a file showed in it'] = function()
    open_split()
    eq(local_fillchars(V .. '.win') ~= '', true)

    child.cmd('edit f.lua')
    helpers.wait_until(
        child,
        'vim.api.nvim_win_get_buf(' .. V .. '.win) == ' .. V .. '.buf'
    )
    child.lua('vim.api.nvim_set_current_win(' .. V .. '.win)')
    child.type_keys('gl')
    helpers.wait_until(child, V .. '.old == nil')

    eq(local_fillchars(V .. '.win'), '')
end

T['rail']['the drawer leaves the window of a file its own fillchars'] = function()
    local D = [[require('iter').drawer]]

    child.lua(
        [[require('iter').config = require('iter.config').resolve({ status = { style = 'drawer' }, diff = { layout = 'split' } })]]
    )

    for _, before in ipairs({ '', 'fold:x' }) do
        child.cmd('edit f.lua')

        local win = child.lua_get('vim.api.nvim_get_current_win()')
        local buf = child.lua_get('vim.api.nvim_get_current_buf()')

        child.lua(
            [[vim.api.nvim_set_option_value('fillchars', ..., { scope = 'local', win = 0 })]],
            { before }
        )
        child.cmd('Iter')
        helpers.wait_until(
            child,
            D
                .. ' ~= nil and '
                .. D
                .. '.view.gutter ~= nil and '
                .. D
                .. '.view:is_shown()'
        )
        eq(child.lua_get(D .. '.view.win'), win)
        -- The view's buffer has the window's options of its own.
        eq(vim.endswith(local_fillchars(tostring(win)), 'eob: '), true)

        child.lua(D .. ':close()')
        helpers.wait_until(
            child,
            'vim.api.nvim_win_get_buf(' .. win .. ') == ' .. buf
        )
        eq(local_fillchars(tostring(win)), before)

        child.cmd('edit other.txt')
        child.cmd('edit f.lua')
        eq(local_fillchars(tostring(win)), before)
    end
end

--- Step through `keys` in the current pane, and check after each that the
--- screen a plain redraw leaves is the screen a full redraw draws.
---@param keys string[]
local function expect_current_screen(keys)
    child.cmd('redraw!')

    for _, key in ipairs(keys) do
        child.type_keys(key)
        child.cmd('redraw')

        local drawn = tostring(child.get_screenshot())

        child.cmd('redraw!')

        if tostring(child.get_screenshot()) ~= drawn then
            error(
                'the screen after '
                    .. key
                    .. ' on line '
                    .. cursor_line()
                    .. ' is stale'
            )
        end
    end
end

T['rail']['the old half on screen follows the cursor'] = function()
    open_split()

    -- From the change on line 5 onto line 6, out of it.
    cursor_in('new', 5)
    expect_current_screen({ 'j', 'j', 'k' })

    -- With 'cursorline' only in the old side's window, from that window.
    child.lua('vim.wo[' .. V .. '.win].cursorline = false')
    child.lua('vim.wo[' .. V .. '.old.win].cursorline = true')
    cursor_in('old', 3)
    expect_current_screen({ 'j', 'j', 'j', 'j', 'k' })
end

T['rail']['the cover paints the rows of the old side'] = function()
    open_split()
    child.lua('vim.wo[' .. V .. '.old.win].cursorline = false')
    cursor_in('old', 7)

    --- The cover's colour per line, keyed by the line as a string.
    ---@return table<string, integer[]>
    local function colors()
        return child.lua_get([[(function()
            local out = {}
            for _, band in ipairs(]] .. V .. [[.gutter:cover_bands(1, 24, function(lnum)
                return lnum - 1
            end)) do
                out[tostring(band.y + 1)] = band.color
            end
            return out
        end)()]])
    end

    ---@param name string
    ---@return integer[]
    local function bg(name)
        return child.lua_get(
            [[require('iter.graphics').pixel(vim.api.nvim_get_hl(0, { name = ..., link = false }).bg)]],
            { name }
        )
    end

    local active = colors()

    eq(active['1'], bg('IterDiffHeader'))
    eq(active['5'], bg('IterDiffDelete'))
    eq(active['7'], bg('IterDiffDeleteCursor'))
    eq(active['20'], bg('IterDiffDelete'))
    -- Context and catch-up rows keep the cover clear; line 10, the origin
    -- of an addition, carries its thin line.
    eq({ active['3'], active['14'] }, {})

    cursor_in('old', 3)
    eq(colors()['7'], bg('IterDiffDelete'))

    -- New line 7 is context outside every change, and old line 7 is the
    -- cursor line there.
    child.lua('vim.wo[' .. V .. '.old.win].cursorline = true')
    cursor_in('new', 7)
    eq(colors()['7'], bg('IterDiffDeleteCursor'))
end

T['thin line'] = new_set()

--- The origin rows of the thin lines per pane, each as its line and its kind.
---@return table<string, string[]>
local function origins()
    return child.lua_get([[(function()
        local out = { old = {}, new = {} }
        for side, rows in pairs(]] .. V .. [[.gutter.lines) do
            for lnum, kind in pairs(rows) do
                table.insert(out[side], lnum .. ' ' .. kind)
            end
        end
        return out
    end)()]])
end

-- The fixture's addition faces old line 10, its deletion new line 6.
local ORIGINS = { old = { '10 add' }, new = { '6 del' } }

--- The thin lines the gutter placed last, each as its kind, the cells right
--- of and the rows below the canvas's top-left cell on screen, and its
--- width. Every one sits under the text, one row high, relative to the
--- canvas.
---@return string[]
local function placed_lines()
    return child.lua_get([[(function()
        local gutter = ]] .. V .. [[.gutter
        local ids = gutter.line_ids
        local kinds = { [ids.add] = 'add', [ids.del] = 'del' }
        local last = ''
        for _, bytes in ipairs(_G.sent) do
            if bytes:find('a=t,f=32,i=' .. ids.add .. ',', 1, true) then
                last = bytes
            end
        end
        local out = {}
        for keys in last:gmatch('\27_G(a=p,[^;]*);') do
            local k = {}
            for name, value in keys:gmatch('(%a)=(%-?%d+)') do
                k[name] = tonumber(value)
            end
            assert(
                k.P == gutter.canvas.id and k.Q == 1 and k.r == 1 and k.z == -1,
                keys
            )
            table.insert(
                out,
                string.format('%s %d %d %d', kinds[k.i], k.H, k.V, k.c)
            )
        end
        return out
    end)()]])
end

--- The cells from the old pane's left edge to the canvas's, and from the
--- canvas's right edge to the new window's.
---@return { old: integer, new: integer }
local function reach()
    return child.lua_get([[(function()
        local v = ]] .. V .. [[
        local left = vim.api.nvim_win_get_position(v.win)[2]
        local canvas = left + v.gutter.canvas.placed_col
        return {
            old = canvas - vim.api.nvim_win_get_position(v.old.win)[2],
            new = left + vim.api.nvim_win_get_width(v.win) - canvas - 5,
        }
    end)()]])
end

--- The fixture's thin lines as `placed_lines` gives them: the deletion's
--- under screen row 5, the addition's under row 9, measured from the
--- canvas's row `top`, 0 by default.
---@param top? integer
---@return string[]
local function lines_in_view(top)
    local cells = reach()

    top = top or 0

    return {
        string.format('del 5 %d %d', 5 - top, cells.new),
        string.format('add %d %d %d', -cells.old, 9 - top, cells.old),
    }
end

--- The image of the thin line of `kind` the gutter sent last: its height,
--- its solid pixel rows and the colour of its last row.
---@param kind 'add'|'del'
---@return { height: integer, rows: integer[], color: integer[] }
local function line_image(kind)
    return child.lua_get([[(function(kind)
        local head = 'a=t,f=32,i=' .. ]] .. V .. [[.gutter.line_ids[kind] .. ','
        local payload, height
        for _, bytes in ipairs(_G.sent) do
            local at = bytes:find(head, 1, true)
            if at then
                height = tonumber(bytes:match('v=(%d+)', at))
                payload = bytes:match(';([^\27]*)\27', at)
            end
        end
        local data = vim.base64.decode(payload)
        local rows = {}
        for y = 0, height - 1 do
            if data:byte(y * 4 + 4) == 255 then
                table.insert(rows, y)
            end
        end
        local last = (height - 1) * 4
        return {
            height = height,
            rows = rows,
            color = { data:byte(last + 1), data:byte(last + 2), data:byte(last + 3) },
        }
    end)(...)]], { kind })
end

T['thin line']['marks the origin row on the side without lines'] = function()
    open_split()

    eq({ kinds()[6], kinds()[10] }, { 'context | context', 'context | add' })
    eq(origins(), ORIGINS)
    eq(placed_lines(), lines_in_view())

    -- Each line image is deleted before it is sent again, its placements
    -- with it.
    eq(
        child.lua_get([[(function()
            local ids = ]] .. V .. [[.gutter.line_ids
            local delete = require('iter.graphics.protocol').delete
            local last
            for _, bytes in ipairs(_G.sent) do
                if bytes:find('a=t,f=32,i=' .. ids.add .. ',', 1, true) then
                    last = bytes
                end
            end
            local out = {}
            for _, id in ipairs({ ids.add, ids.del }) do
                local deleted = last:find(delete(id), 1, true)
                local stored = last:find('a=t,f=32,i=' .. id .. ',', 1, true)
                table.insert(out, deleted ~= nil and deleted < stored)
            end
            return out
        end)()]]),
        { true, true }
    )
end

T['thin line']['shows only in the split with ribbons'] = function()
    H.open(child)
    helpers.wait_until(child, V .. ':is_shown()')
    eq(child.lua_get(V .. '.gutter == nil'), true)

    child.lua('vim.api.nvim_set_current_win(' .. R .. '.diff_win)')
    child.type_keys('gl')
    helpers.wait_until(child, V .. '.old ~= nil')
    eq(origins(), ORIGINS)

    local ids = child.lua_get(
        '{ ' .. V .. '.gutter.line_ids.add, ' .. V .. '.gutter.line_ids.del }'
    )

    -- The unified layout: the lines' images go with the canvases.
    child.type_keys('gl')
    helpers.wait_until(child, V .. '.gutter == nil')

    for _, id in ipairs(ids) do
        eq(
            child.lua_get(
                [[vim.list_contains(_G.sent, ...)]],
                { '\27_Ga=d,d=I,i=' .. id .. ',q=2;\27\\' }
            ),
            true
        )
    end
end

T['thin line']['survives a rebuild, an expand and staging'] = function()
    open_split()
    child.lua(V .. ':show_document(' .. V .. '.document)')
    eq(origins(), ORIGINS)
    eq(placed_lines(), lines_in_view())

    cursor_in('old', 15)
    eq(kinds()[15], 'gap | gap')
    child.type_keys('<CR>')
    eq(child.lua_get(V .. '.document.packed'), true)
    eq(origins(), ORIGINS)

    local generation = child.lua_get(V .. '.generation')

    -- The hunk that holds both one-sided changes.
    cursor_in('new', 10)
    child.type_keys('s')
    helpers.wait_until(child, '#' .. R .. '.changes.staged == 1')
    helpers.wait_until(child, V .. '.generation ~= ' .. generation)

    -- The staged hunk moves below the unstaged one, each line with it.
    local after = origins()
    local old = tonumber(after.old[1]:match('%d+'))
    local new = tonumber(after.new[1]:match('%d+'))

    eq(after, { old = { old .. ' add' }, new = { new .. ' del' } })
    eq(pane_lines('old')[old], 'local v = 8')
    eq(pane_lines('new')[new], 'local v = 4')
    eq(pane_lines('new')[old], 'local w = 1')
    eq(kinds()[new + 1], 'del | context')
end

T['thin line']['an added file marks its hunk row on the old side'] = function()
    helpers.write_file(vim.fs.joinpath(repo, 'a.lua'), { 'local y = 1' })
    open_split()
    H.select(child, nil, 'a.lua')
    helpers.wait_until(
        child,
        V .. '.files[1].path == "a.lua" and ' .. V .. ':is_shown()'
    )

    local cells = reach()

    eq(kinds()[2], 'hunk | hunk')
    eq(origins(), { old = { '2 add' }, new = {} })
    eq(placed_lines(), { string.format('add %d 1 %d', -cells.old, cells.old) })
end

--- The underline colour on screen of line `lnum` in the window `win`, `col`
--- cells from its left edge, false without an underline. The gutter's floats
--- are closed, since their cells hold placeholders.
---@param win string an expression for the window
---@param lnum integer
---@param col integer
---@return integer|false
local function underline(win, lnum, col)
    child.lua(V .. '.gutter:hide()')
    child.cmd('redraw!')

    return child.lua_get([[(function(win, lnum, col)
        local row = vim.fn.screenpos(win, lnum, 1).row
        local attrs = vim.api.nvim__inspect_cell(1, row - 1, vim.fn.getwininfo(win)[1].wincol - 1 + col)[2]
        return attrs.underline and attrs.special or false
    end)(]] .. win .. [[, ...)]], { lnum, col })
end

---@param name string
---@return integer
local function bg_of(name)
    return child.lua_get(
        [[vim.api.nvim_get_hl(0, { name = ..., link = false }).bg]],
        { name }
    )
end

T['thin line']['runs under the text, with the rail as on other rows'] = function()
    open_split()
    child.lua('vim.wo[' .. V .. '.old.win].cursorline = false')
    child.lua('vim.wo[' .. V .. '.win].cursorline = false')
    cursor_in('new', 3)

    eq(rail_groups(10), { '0 IterDiffNr', '5 LineNr', '10 IterDiffAddNr' })
    eq(rail_groups(6), { '0 IterDiffNr', '5 LineNr', '10 IterDiffNr' })
    eq(placed_lines(), lines_in_view())

    -- No terminal underline: the text, the rail and the window's edge.
    for _, at in ipairs({
        { V .. '.old.win', 10, 0 },
        { V .. '.old.win', 10, 33 },
        { V .. '.win', 10, 0 },
        { V .. '.win', 6, 10 },
        { V .. '.win', 6, 33 },
    }) do
        eq(underline(at[1], at[2], at[3]), false)
    end

    -- A rebuild places them again.
    child.lua(V .. ':show_document(' .. V .. '.document)')
    eq(placed_lines(), lines_in_view())
    expect_current_screen({ 'j', 'k' })
end

---@param name string
---@param field string
---@return integer[]
local function pixel_of(name, field)
    return child.lua_get(
        [[require('iter.graphics').pixel(vim.api.nvim_get_hl(0, { name = (...), link = false })[select(2, ...)])]],
        { name, field }
    )
end

T['thin line']['keeps its colour while its change is under the cursor'] = function()
    open_split()
    child.lua('vim.wo[' .. V .. '.old.win].cursorline = true')
    child.lua('vim.wo[' .. V .. '.win].cursorline = true')

    local add, del =
        pixel_of('IterDiffAddLine', 'sp'), pixel_of('IterDiffDeleteLine', 'sp')

    -- The tint of changed words, stronger than the rows'.
    eq(
        bg_of('IterDiffAddText') ~= bg_of('IterDiffAdd')
            and bg_of('IterDiffDeleteText') ~= bg_of('IterDiffDelete'),
        true
    )

    -- On the origin row of either change, from the pane without its lines,
    -- on its lines, and away from both.
    for _, at in ipairs({
        { 'old', 10 },
        { 'new', 10 },
        { 'new', 6 },
        { 'old', 7 },
        { 'old', 3 },
    }) do
        cursor_in(at[1], at[2])
        eq(line_image('add').color, add)
        eq(line_image('del').color, del)
        eq(placed_lines(), lines_in_view())
    end

    cursor_in('old', 10)
    eq(child.lua_get(V .. '.gutter.active.new_first'), 10)

    local cover = child.lua_get([[(function()
        local out = {}
        for _, band in ipairs(]] .. V .. [[.gutter:cover_bands(1, 24, function(lnum)
            return lnum - 1
        end)) do
            if band.line then
                table.insert(out, { band.y + 1, band.color })
            end
        end
        return out
    end)()]])

    eq(cover, { { 10, add } })

    cursor_in('new', 6)
    eq(child.lua_get(V .. '.gutter.active.old_first'), 7)

    -- Across both origin rows, the active change coming and going.
    cursor_in('old', 9)
    expect_current_screen({ 'j', 'j', 'k' })
    cursor_in('new', 5)
    expect_current_screen({ 'j', 'j', 'k' })
end

--- Keep the surface each canvas sends last in `_G.surfaces`, and the count
--- of images it sent in `_G.draws`, by its id.
local function keep_surfaces()
    child.lua([[
        _G.surfaces, _G.draws = {}, {}
        local Canvas = require('iter.graphics.canvas')
        local draw = Canvas.draw
        Canvas.draw = function(self, surface)
            _G.surfaces[self.id] = surface
            _G.draws[self.id] = (_G.draws[self.id] or 0) + 1
            return draw(self, surface)
        end
    ]])
end

--- The pixel rows of the canvas `name` ('canvas' or 'cover') whose pixel
--- in column `x` is solid, in the colour `color` when given, within the
--- screen row `row` when given.
---@param name string
---@param x integer
---@param color? integer[]
---@param row? integer
---@return integer[]
local function solid_rows(name, x, color, row)
    return child.lua_get([[(function(name, x, color, row)
        local surface = _G.surfaces[]] .. V .. [[.gutter[name].id]
        local h = require('iter.graphics').cell_size().h
        local first = row ~= vim.NIL and row * h or 0
        local last = row ~= vim.NIL and (row + 1) * h - 1 or surface.height - 1
        local out = {}
        for y = first, last do
            local p = surface:pixel(x, y)
            local hue = color == vim.NIL
                or (p[1] == color[1] and p[2] == color[2] and p[3] == color[3])
            if hue and p[4] == 255 then
                table.insert(out, y)
            end
        end
        return out
    end)(...)]], { name, x, color or vim.NIL, row or vim.NIL })
end

T['thin line']["sits on the row's bottom edge in its image, the cover and the ribbon"] = function()
    keep_surfaces()
    open_split()

    local line = pixel_of('IterDiffAddLine', 'sp')
    local h = child.lua_get([[require('iter.graphics').cell_size().h]])
    local thickness = math.max(1, math.floor(h / 14 + 0.5))
    local rows, tenth = {}, {}

    for y = h - thickness, h - 1 do
        table.insert(rows, y)
        table.insert(tenth, 9 * h + y)
    end

    -- A row high, so the terminal scales it only across.
    eq(line_image('add'), { height = h, rows = rows, color = line })
    eq(line_image('del').rows, rows)

    -- Old line 10, the addition's origin, is the tenth screen row. The
    -- ribbon's thin end starts there, in about the line's colour.
    eq(solid_rows('cover', 0, line), tenth)
    eq(solid_rows('canvas', 0, nil, 9), tenth)
end

T['thin line']['is placed again after the canvas is sent'] = function()
    open_split()
    cursor_in('new', 1)

    local mark = child.lua_get('#_G.sent')

    -- Onto the deletion: its band takes the stronger tint in a new image.
    cursor_in('old', 7)

    eq(
        child.lua_get([[(function(mark)
            local gutter = ]] .. V .. [[.gutter
            local canvas, lines
            for n = mark + 1, #_G.sent do
                local bytes = _G.sent[n]
                if bytes:find('a=T,U=1', 1, true) and bytes:find('i=' .. gutter.canvas.id .. ',p=1,', 1, true) then
                    canvas = n
                elseif bytes:find('a=t,f=32,i=' .. gutter.line_ids.add .. ',', 1, true) then
                    lines = n
                end
            end
            return canvas ~= nil and lines ~= nil and lines > canvas
        end)(...)]], { mark }),
        true
    )
    eq(placed_lines(), lines_in_view())
end

T['thin line']['leaves out the cells other floats cover'] = function()
    open_split()

    ---@param config table
    ---@return integer
    local function float(config)
        return child.lua_get(
            [[vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, ...)]],
            { config }
        )
    end

    local function settle()
        child.lua('vim.wait(50)')
    end

    local origin = child.lua_get([[(function()
        local v = ]] .. V .. [[
        local old = vim.api.nvim_win_get_position(v.old.win)
        local new = vim.api.nvim_win_get_position(v.win)
        return { row = new[1], old = old[2], canvas = new[2] + v.gutter.canvas.placed_col }
    end)()]])
    local cells = reach()

    -- Over old line 10, the addition's origin: the line runs on both sides
    -- of it, its border included.
    local over = float({
        relative = 'editor',
        row = origin.row + 8,
        col = origin.old + 4,
        width = 6,
        height = 1,
        border = 'single',
    })

    settle()
    eq(placed_lines(), {
        string.format('del 5 5 %d', cells.new),
        string.format('add %d 9 4', -cells.old),
        string.format('add %d 9 %d', 12 - cells.old, cells.old - 12),
    })

    child.lua('vim.api.nvim_win_close(' .. over .. ', true)')
    settle()
    eq(placed_lines(), lines_in_view())

    -- Over the canvas's top two rows: the terminal places from its first
    -- row on screen.
    float({
        relative = 'editor',
        row = origin.row,
        col = origin.canvas - 1,
        width = 7,
        height = 2,
    })
    settle()
    eq(placed_lines(), lines_in_view(2))
end

--- Open a float on an empty buffer with `config`.
---@param config table
---@return integer
local function open_float(config)
    return child.lua_get(
        [[vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, ...)]],
        { config }
    )
end

--- The screen row of the canvas's first row, and the screen columns of the
--- old pane's left edge and of the canvas.
---@return { row: integer, old: integer, canvas: integer }
local function screen_origin()
    return child.lua_get([[(function()
        local v = ]] .. V .. [[
        local new = vim.api.nvim_win_get_position(v.win)
        return {
            row = new[1] + vim.fn.getwininfo(v.win)[1].winbar,
            old = vim.api.nvim_win_get_position(v.old.win)[2],
            canvas = new[2] + v.gutter.canvas.placed_col,
        }
    end)()]])
end

--- The fixture's thin lines with the addition's cut out from `from` to
--- past `to`, in cells from the old pane's left edge.
---@param from integer
---@param to integer
---@return string[]
local function lines_cut(from, to)
    local cells = reach()

    return {
        string.format('del 5 5 %d', cells.new),
        string.format('add %d 9 %d', -cells.old, from),
        string.format('add %d 9 %d', to - cells.old, cells.old - to),
    }
end

T['thin line']['a float a callback places by a window or the cursor cuts the line'] = function()
    -- Windows from the screen's corner: a child without a UI counts the
    -- anchor's position twice in such a float's until a redraw from outside.
    child.o.showtabline = 0
    open_split()

    local origin = screen_origin()

    eq(origin.row, 0)

    -- The view redraws before it cuts, so the float has its position.
    child.lua([[
        _G.calls = {}
        local redraw = vim.cmd.redraw
        vim.cmd.redraw = function(...)
            table.insert(_G.calls, 'redraw')
            return redraw(...)
        end
        local gutter = ]] .. V .. [[.gutter
        local draw_lines = gutter.draw_lines
        gutter.draw_lines = function(...)
            table.insert(_G.calls, 'draw_lines')
            return draw_lines(...)
        end
    ]])
    child.lua([[
        local config = ...
        vim.schedule(function()
            config.win = ]] .. H.LIST_WIN .. [[
            _G.over = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, config)
        end)
    ]], {
        {
            relative = 'win',
            row = 9,
            col = origin.old + 4,
            width = 6,
            height = 1,
        },
    })
    child.lua('vim.wait(50)')
    eq(child.lua_get('_G.calls'), { 'redraw', 'draw_lines' })
    eq(placed_lines(), lines_cut(4, 10))

    child.lua('vim.api.nvim_win_close(_G.over, true)')
    child.lua('vim.wait(50)')
    eq(placed_lines(), lines_in_view())

    -- From the cursor on the tree's first line.
    child.lua([[
        local col = ...
        vim.api.nvim_set_current_win(]] .. H.LIST_WIN .. [[)
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        vim.schedule(function()
            local at = vim.fn.screenpos(0, 1, 1)
            _G.over = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, {
                relative = 'cursor',
                row = 9 - (at.row - 1),
                col = col - (at.col - 1),
                width = 6,
                height = 1,
            })
        end)
    ]], { origin.old + 4 })
    child.lua('vim.wait(50)')
    eq(placed_lines(), lines_cut(4, 10))
end

T['thin line']['a winbar moves the cuts and the canvases down a row'] = function()
    child.o.winbar = 'bar'
    open_split()

    local origin = screen_origin()
    local text = child.lua_get('vim.fn.getwininfo(' .. V .. '.win)[1].height')

    -- The canvases end at the window's last text row.
    for _, name in ipairs({ 'canvas', 'cover' }) do
        eq(
            child.lua_get(
                'vim.api.nvim_win_get_height('
                    .. V
                    .. '.gutter.'
                    .. name
                    .. '.win)'
            ),
            text
        )
    end

    -- Over old line 10 alone.
    open_float({
        relative = 'editor',
        row = origin.row + 9,
        col = origin.old + 4,
        width = 6,
        height = 1,
    })
    child.lua('vim.wait(50)')
    eq(placed_lines(), lines_cut(4, 10))
end

T['thin line']["a float's border cuts only the cells it takes"] = function()
    open_split()

    local origin = screen_origin()

    -- On the row above old line 10, with a border left and right only.
    local sides = open_float({
        relative = 'editor',
        row = origin.row + 8,
        col = origin.old + 4,
        width = 6,
        height = 1,
        border = { '', '', '', '>', '', '', '', '<' },
    })

    child.lua('vim.wait(50)')
    eq(placed_lines(), lines_in_view())

    -- A shadow takes a row below and a column right.
    child.lua('vim.api.nvim_win_close(' .. sides .. ', true)')
    open_float({
        relative = 'editor',
        row = origin.row + 8,
        col = origin.old + 4,
        width = 6,
        height = 1,
        border = 'shadow',
    })
    child.lua('vim.wait(50)')
    eq(placed_lines(), lines_cut(4, 11))
end

T['thin line']['the help float over the gutter hides every line'] = function()
    open_split()
    child.lua('vim.api.nvim_set_current_win(' .. V .. '.win)')
    child.type_keys('?')
    child.lua('vim.wait(50)')

    -- It covers every cell of the canvas, so the terminal has none to
    -- place from.
    eq(placed_lines(), {})

    child.type_keys('q')
    child.lua('vim.wait(50)')
    eq(placed_lines(), lines_in_view())
end

T['thin line']['places none for an origin row out of view'] = function()
    open_split()
    -- New line 6, the deletion's origin, above the top line.
    child.lua([[
        local v = ]] .. V .. [[
        vim.api.nvim_set_current_win(v.win)
        vim.fn.winrestview({ topline = 8 })
        v:sync(v)
        v:draw_gutter()
    ]])

    local cells = reach()

    eq(placed_lines(), { string.format('add %d 2 %d', -cells.old, cells.old) })
end

T['thin line']['shows none where the terminal places no image relative to another'] = function()
    keep_surfaces()
    child.lua([[vim.api.nvim_exec_autocmds('UIEnter', {})]])
    terminal_with_images(false)
    open_split()

    eq(child.lua_get([[require('iter.graphics').relative()]]), false)
    eq(origins(), { old = {}, new = {} })
    -- Not even their images.
    eq(
        child.lua_get(
            [[vim.iter(_G.sent):any(function(bytes) return bytes:find('a=t,f=32,i=' .. ]]
                .. V
                .. [[.gutter.line_ids.add .. ',', 1, true) ~= nil end)]]
        ),
        false
    )
    -- The cover draws none either, and the ribbon keeps its thin end.
    eq(solid_rows('cover', 0, pixel_of('IterDiffAddLine', 'sp')), {})
    eq(#solid_rows('canvas', 0, nil, 9) > 0, true)
end

T['thin line']['without a line colour takes the band colour'] = function()
    keep_surfaces()
    child.lua([[
        vim.api.nvim_set_hl(0, 'IterDiffAddLine', { underdouble = true })
        vim.api.nvim_exec_autocmds('ColorScheme', {})
    ]])
    open_split()

    local band = pixel_of('IterDiffAdd', 'bg')

    eq(#solid_rows('cover', 0, band, 9) > 0, true)
    eq(#solid_rows('canvas', 0, band, 9) > 0, true)
    eq(line_image('add').color, band)
end

T['thin line']['a focus change keeps the active change and the images'] = function()
    child.lua([[
        vim.api.nvim_set_hl(0, 'Normal', { bg = 0x20252a })
        vim.api.nvim_set_hl(0, 'NormalNC', { bg = 0x1a1d21 })
        vim.api.nvim_set_hl(0, 'LineNr', { fg = 0x7b8187 })
    ]])
    open_split()
    -- The deletion on old line 7 is the active change.
    cursor_in('old', 7)
    eq(child.lua_get(V .. '.gutter.active.old_first'), 7)

    local sent = images_sent()

    ---@return integer
    local function background()
        return child.lua_get(
            [[vim.api.nvim_get_hl(0, { name = ]]
                .. V
                .. [[.gutter.canvas.group }).bg]]
        )
    end

    child.lua('vim.api.nvim_set_current_win(' .. H.LIST_WIN .. ')')
    eq(child.lua_get(V .. '.gutter.active.old_first'), 7)
    eq(background(), 0x1a1d21)

    child.lua('vim.api.nvim_set_current_win(' .. V .. '.old.win)')
    eq(child.lua_get(V .. '.gutter.active.old_first'), 7)
    eq(images_sent(), sent)

    -- The rail is the new side's: its window in focus shows `Normal`.
    child.lua('vim.api.nvim_set_current_win(' .. V .. '.win)')
    eq(background(), 0x20252a)
end

T['thin line']['the cover follows a cursorline that follows the focus'] = function()
    keep_surfaces()
    -- A config that shows 'cursorline' in the current window only.
    child.lua([[
        local group = vim.api.nvim_create_augroup('test.cursorline', {})
        vim.api.nvim_create_autocmd('WinLeave', {
            group = group,
            callback = function() vim.wo.cursorline = false end,
        })
        vim.api.nvim_create_autocmd('WinEnter', {
            group = group,
            callback = function() vim.wo.cursorline = true end,
        })
    ]])
    open_split()
    -- Old line 10 is context, the origin of the addition, which is active.
    cursor_in('old', 10)
    eq(child.lua_get('vim.wo[' .. V .. '.old.win].cursorline'), true)
    eq(child.lua_get(V .. '.gutter.active.new_first'), 10)

    local band = pixel_of('CursorLine', 'bg')
    local ribbons = child.lua_get('_G.draws[' .. V .. '.gutter.canvas.id]')

    --- The cover's colour in the upper half of old line 10, above its line.
    ---@return integer[]
    local function cover_row()
        return child.lua_get([[(function()
            local h = require('iter.graphics').cell_size().h
            return _G.surfaces[]] .. V .. [[.gutter.cover.id]:pixel(0, 9 * h + 1)
        end)()]])
    end

    eq(vim.list_slice(cover_row(), 1, 3), band)

    -- The view checks after every `WinEnter` has run.
    child.lua('vim.api.nvim_set_current_win(' .. H.LIST_WIN .. ')')
    child.cmd('redraw')
    eq(child.lua_get('vim.wo[' .. V .. '.old.win].cursorline'), false)
    eq(cover_row()[4], 0)

    child.lua('vim.api.nvim_set_current_win(' .. V .. '.old.win)')
    child.cmd('redraw')
    eq(vim.list_slice(cover_row(), 1, 3), band)
    eq(child.lua_get(V .. '.gutter.active.new_first'), 10)
    eq(child.lua_get('_G.draws[' .. V .. '.gutter.canvas.id]'), ribbons)
end

T['thin line']['the canvases take the background of the rail, not of the current window'] = function()
    child.lua([[
        vim.api.nvim_set_hl(0, 'Normal', { bg = 0x20252a })
        vim.api.nvim_set_hl(0, 'NormalNC', { bg = 0x1a1d21 })
        vim.api.nvim_set_hl(0, 'LineNr', { fg = 0x7b8187 })
        vim.api.nvim_set_hl(0, 'IterSidebar', { bg = 0x12171b })
    ]])
    open_split()

    ---@return integer[]
    local function backgrounds()
        return child.lua_get([[(function()
            local gutter = ]] .. V .. [[.gutter
            return {
                vim.api.nvim_get_hl(0, { name = gutter.canvas.group }).bg,
                vim.api.nvim_get_hl(0, { name = gutter.cover.group }).bg,
            }
        end)()]])
    end

    -- The tree is current, its `Normal` the darker sidebar colour, which
    -- `nvim_get_hl` gives for `Normal` there.
    child.lua('vim.api.nvim_set_current_win(' .. H.LIST_WIN .. ')')
    child.cmd('redraw')
    eq(bg_of('Normal'), 0x12171b)
    eq(backgrounds(), { 0x1a1d21, 0x1a1d21 })

    -- The cover's cursor line takes `CursorLine`, not the tree's mapping of it.
    child.lua([[
        vim.api.nvim_set_hl(0, 'CursorLine', { bg = 0x0f0f0f })
        vim.api.nvim_set_hl(0, 'IterDrawerSelected', { bg = 0x0e0e0e })
    ]])
    child.lua(V .. '.gutter.cursor = 3')
    eq(
        child.lua_get(
            V .. [[.gutter:cover_bands(3, 3, function() return 0 end)[1].color]]
        ),
        child.lua_get([[require('iter.graphics').pixel(0x0f0f0f)]])
    )

    cursor_in('new', 3)
    eq(backgrounds(), { 0x20252a, 0x20252a })

    child.lua([[
        vim.api.nvim_set_hl(0, 'LineNr', { bg = 0x010203 })
        vim.api.nvim_exec_autocmds('ColorScheme', {})
    ]])
    eq(backgrounds(), { 0x010203, 0x010203 })
end

T['thin line']['takes the colours of a new colorscheme'] = function()
    open_split()
    child.lua([[
        vim.cmd('highlight clear')
        vim.api.nvim_set_hl(0, 'IterDiffAddText', { bg = 0x123456 })
        vim.api.nvim_exec_autocmds('ColorScheme', {})
    ]])

    eq(
        child.lua_get(
            [[vim.api.nvim_get_hl(0, { name = 'IterDiffAddLine', link = false }).sp]]
        ),
        0x123456
    )
end

T['fallback'] = new_set()

T['fallback']['a rejected image brings the fillers back'] = function()
    open_split()
    eq(child.lua_get(V .. '.document.packed'), true)

    local win = child.lua_get(V .. '.gutter.canvas.win')
    local cover = child.lua_get(V .. '.gutter.cover.win')
    local id = child.lua_get(V .. '.gutter.canvas.id')

    child.lua(
        [[vim.api.nvim_exec_autocmds('TermResponse', {
            data = { sequence = ... },
        })]],
        { '\27_Gi=' .. id .. ';ENOMEM:no room\27\\' }
    )
    helpers.wait_until(child, V .. '.gutter == nil')

    eq(child.lua_get('vim.api.nvim_win_is_valid(' .. win .. ')'), false)
    eq(child.lua_get('vim.api.nvim_win_is_valid(' .. cover .. ')'), false)
    eq(child.lua_get(V .. '.old ~= nil'), true)
    eq(child.lua_get([[_G.notes[1]:find('rejected', 1, true) ~= nil]]), true)
    -- Each side's rail is back: three digits, a blank, the sign, a blank.
    eq(child.lua_get('vim.fn.getwininfo(' .. V .. '.win)[1].textoff'), 6)
    eq(child.lua_get('vim.fn.getwininfo(' .. V .. '.old.win)[1].textoff'), 6)

    local widths = text_widths()

    eq(widths[2] - widths[1] >= 0 and widths[2] - widths[1] <= 1, true)
    eq(
        child.lua_get(
            'vim.wo[' .. V .. '.old.win].fillchars == vim.go.fillchars'
        ),
        true
    )
    eq(child.lua_get(V .. '.document.packed'), false)
    eq(vim.list_slice(kinds(), 3, 11), {
        'context | context',
        'context | context',
        'del | add',
        'context | context',
        'del | filler',
        'context | context',
        'context | context',
        'context | context',
        'filler | add',
    })
end

T['fallback']['a UI that cannot be asked closes the gutter'] = function()
    open_split()

    local win = child.lua_get(V .. '.gutter.canvas.win')

    child.lua([[
        vim.api.nvim_list_uis = function()
            return {}
        end
        vim.api.nvim_exec_autocmds('UIEnter', {})
    ]])
    helpers.wait_until(child, V .. '.gutter == nil')

    eq(child.lua_get('vim.api.nvim_win_is_valid(' .. win .. ')'), false)
    eq(child.lua_get(V .. '.old ~= nil'), true)
end

return T
