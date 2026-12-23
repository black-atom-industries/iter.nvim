local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo

local R = H.R
local V = R .. '.view'

local FIXTURES = vim.fs.joinpath(vim.fn.getcwd(), 'tests', 'fixtures', 'images')

--- Copy fixture `name` into the repo at `path`.
---@param name string
---@param path string
local function copy(name, path)
    vim.fn.mkdir(vim.fs.dirname(vim.fs.joinpath(repo, path)), 'p')
    assert(
        vim.uv.fs_copyfile(
            vim.fs.joinpath(FIXTURES, name),
            vim.fs.joinpath(repo, path)
        )
    )
end

--- A repo with `changed.png` (sample.png, then transparent.png in the
--- worktree), `gone.png` deleted, `added.png` untracked and `notes.txt`
--- edited.
local function create_repo()
    repo = helpers.create_repo({ ['notes.txt'] = { 'one' } })
    copy('sample.png', 'changed.png')
    copy('sample.png', 'gone.png')
    helpers.git(repo, { 'add', '--all' })
    helpers.git(repo, { 'commit', '--quiet', '-m', 'images' })
    copy('transparent.png', 'changed.png')
    copy('transparent.png', 'added.png')
    vim.fn.delete(vim.fs.joinpath(repo, 'gone.png'))
    helpers.write_file(vim.fs.joinpath(repo, 'notes.txt'), { 'one', 'two' })
end

--- Make the child believe a terminal with images is attached, its cells 10
--- by 20 pixels: its writes to the terminal land in `_G.sent`.
local function terminal_with_images()
    child.lua([[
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
        graphics.cell_size = function()
            return { w = 10, h = 20 }
        end
        graphics.probe()
        for _, sequence in ipairs({
            '\27_Gi=' .. 0x1A0000 .. ';OK\27\\',
            '\27[?62;22c',
        }) do
            vim.api.nvim_exec_autocmds('TermResponse', {
                data = { sequence = sequence },
            })
        end
    ]])
    helpers.wait_until(child, [[require('iter.graphics').on()]])
end

--- Open the review on `path`, with only what showing it sent in `_G.sent`.
---@param path string
local function show(path)
    H.open(child)
    helpers.wait_until(child, V .. ':is_shown()')

    if child.lua_get(V .. '.files[1].path') ~= path then
        child.lua('_G.sent = {}')
        H.select(child, 'unstaged', path)
    end

    H.wait_diff(child, 'unstaged ' .. path)
end

local function to_split()
    child.lua('vim.api.nvim_set_current_win(' .. R .. '.diff_win)')
    child.type_keys('gl')
    helpers.wait_until(child, V .. '.old ~= nil')
end

---@class IterTestPng
---@field id integer
---@field cols integer
---@field rows integer
---@field bytes integer size of the PNG sent

--- The PNG files sent to the terminal, in order.
---@return IterTestPng[]
local function pngs()
    return child.lua_get([[(function()
        local result = {}
        for _, bytes in ipairs(_G.sent) do
            for head, rest in bytes:gmatch('\27_G([^;]*f=100[^;]*);([^\27]*)') do
                local data = rest
                for more in bytes:gmatch('\27_Gq=2,m=%d;([^\27]*)') do
                    data = data .. more
                end
                table.insert(result, {
                    id = tonumber(head:match('i=(%d+)')),
                    cols = tonumber(head:match('c=(%d+)')),
                    rows = tonumber(head:match('r=(%d+)')),
                    bytes = #vim.base64.decode(data),
                })
            end
        end
        return result
    end)()]])
end

---@class IterTestOverlay
---@field lnum integer buffer line
---@field id integer image id its group shows as the foreground
---@field text string
---@field pos string `virt_text_pos`

--- The image overlays of the view's pane on `side`, the view itself by
--- default.
---@param side? 'old'|'new'
---@return IterTestOverlay[]
local function overlays(side)
    return child.lua_get([[(function(side)
        local v = ]] .. V .. [[
        local buf = side == 'old' and v.old.buf or v.buf
        local ns = vim.api.nvim_create_namespace('iter.diff.images')
        local result = {}
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(
            buf, ns, 0, -1, { details = true }
        )) do
            local chunk = mark[4].virt_text[1]
            table.insert(result, {
                lnum = mark[2] + 1,
                id = vim.api.nvim_get_hl(0, { name = chunk[2] }).fg,
                text = chunk[1],
                pos = mark[4].virt_text_pos,
            })
        end
        return result
    end)(...)]], { side or 'new' })
end

--- The lines of the view's pane on `side` (the view itself by default).
---@param side? 'old'|'new'
---@return string[]
local function lines(side)
    return child.lua_get([[(function(side)
        local v = ]] .. V .. [[
        local buf = side == 'old' and v.old.buf or v.buf
        return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    end)(...)]], { side or 'new' })
end

--- Placeholder text of row `row` of an image `cols` by `rows` cells.
---@param cols integer
---@param rows integer
---@param row integer
---@return string
local function placeholder(cols, rows, row)
    return require('iter.graphics.protocol').placeholders(cols, rows)[row]
end

--- Compare the screen without placeholder cells, whose combining marks a
--- reference can't hold: the overlays and the ribbons' float go first.
---@param name string
local function expect_screenshot(name)
    child.lua([[
        local v = ]] .. V .. [[
        local ns = vim.api.nvim_create_namespace('iter.diff.images')
        for _, pane in ipairs(v:panes()) do
            vim.api.nvim_buf_clear_namespace(pane.buf, ns, 0, -1)
        end
        if v.gutter ~= nil then
            v.gutter:hide()
        end
    ]])
    helpers.expect_screenshot(child, name)
end

--- Check that `marks` are the rows of `png` from line `first` on.
---@param marks IterTestOverlay[]
---@param png IterTestPng
---@param first integer
local function expect_rows(marks, png, first)
    eq(#marks, png.rows)

    for row, mark in ipairs(marks) do
        eq(mark.lnum, first + row - 1)
        eq(mark.id, png.id)
        eq(mark.text, placeholder(png.cols, png.rows, row))
        eq(mark.pos, 'overlay')
    end
end

--- The virtual text on the view's buffer, which holds the file header's.
---@return string
local function header()
    return child.lua_get([[(function()
        local v = ]] .. V .. [[
        local text = {}
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(
            v.buf, -1, 0, -1, { details = true }
        )) do
            for _, chunk in ipairs(mark[4].virt_text or {}) do
                table.insert(text, chunk[1])
            end
        end
        return table.concat(text)
    end)()]])
end

---@param marks IterTestOverlay[]
---@param id integer
---@return IterTestOverlay[]
local function of(marks, id)
    return vim.tbl_filter(function(mark)
        return mark.id == id
    end, marks)
end

local T = new_set({
    hooks = {
        pre_case = function()
            create_repo()
            helpers.start_child(child, repo, { lines = 40, columns = 160 })
            child.lua(
                [[require('iter').config = require('iter.config').resolve({ status = { style = 'drawer' } })]]
            )
        end,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['unified'] = new_set({ hooks = { pre_case = terminal_with_images } })

T['unified']['stacks the old image over the new one under their labels'] = function()
    show('changed.png')

    local sent = pngs()

    eq(#sent, 2)
    -- 480 by 320 and 320 by 240 pixels at their own size.
    eq({ sent[1].cols, sent[1].rows }, { 48, 16 })
    eq({ sent[2].cols, sent[2].rows }, { 32, 12 })
    eq(sent[1].bytes, vim.uv.fs_stat(FIXTURES .. '/sample.png').size)
    eq(sent[2].bytes, vim.uv.fs_stat(FIXTURES .. '/transparent.png').size)

    local text = lines()

    eq(text[2], 'old')
    eq(text[19], 'new')
    eq(#text, 1 + 1 + 16 + 1 + 12)

    local marks = overlays()

    expect_rows(of(marks, sent[1].id), sent[1], 3)
    expect_rows(of(marks, sent[2].id), sent[2], 20)
    expect_screenshot('images-unified')
end

T['unified']['an added image shows its new side alone'] = function()
    show('added.png')

    local sent = pngs()

    eq(#sent, 1)
    eq(lines()[2], 'new')
    expect_rows(overlays(), sent[1], 3)
end

T['unified']['a deleted image shows its old side alone'] = function()
    show('gone.png')

    local sent = pngs()

    eq(#sent, 1)
    eq({ sent[1].cols, sent[1].rows }, { 48, 16 })
    eq(lines()[2], 'old')
    expect_rows(overlays(), sent[1], 3)
end

T['unified']['an image renamed without an edit shows both sides'] = function()
    helpers.git(repo, { 'checkout', '--quiet', '--', 'gone.png' })
    helpers.git(repo, { 'mv', 'gone.png', 'moved.png' })
    H.open(child)
    helpers.wait_until(child, V .. ':is_shown()')
    H.select(child, 'staged', 'moved.png')
    H.wait_diff(child, 'staged moved.png')

    local text = lines()

    eq(text[2], 'old')
    eq(text[19], 'new')
    eq(#text, 1 + 1 + 16 + 1 + 16)
    eq(#overlays(), 32)
end

T['unified']['a narrower window shrinks the image, aspect kept'] = function()
    show('gone.png')
    child.lua('vim.api.nvim_win_set_width(' .. R .. '.diff_win, 40)')
    helpers.wait_until(child, [[(function()
        local marks = vim.api.nvim_buf_get_extmarks(]] .. V .. [[.buf,
            vim.api.nvim_create_namespace('iter.diff.images'), 0, -1, {})
        return #marks == 10
    end)()]])

    local sent = pngs()
    local id = sent[1].id
    local width = child.lua_get(V .. ':text_width()')
    local replaced = child.lua_get(
        [[vim.tbl_contains(_G.sent, require('iter.graphics.protocol').replace(...))]],
        { { id = id, cols = 30, rows = 10 } }
    )

    -- Placed anew in its new cells, its bytes sent once.
    eq(width, 30)
    eq(#sent, 1)
    eq(replaced, true)
    expect_rows(overlays(), { id = id, cols = 30, rows = 10, bytes = 0 }, 3)
end

T['unified']['the image that leaves the view is freed'] = function()
    show('gone.png')

    local id = pngs()[1].id

    H.select(child, 'unstaged', 'notes.txt')
    H.wait_diff(child, 'unstaged notes.txt')

    local deleted = child.lua_get(
        [[vim.tbl_contains(_G.sent, require('iter.graphics.protocol').delete(...))]],
        { id }
    )

    eq(deleted, true)
    eq(#overlays(), 0)
end

for _, path in ipairs({ 'added.png', 'changed.png' }) do
    T['unified']['a rewritten ' .. path .. ' shows its new image'] = function()
        show(path)
        child.lua('_G.sent = {}')

        -- sample.png with a byte more, so it differs from the index too.
        local source = assert(io.open(FIXTURES .. '/sample.png', 'rb'))
        local fd = assert(io.open(vim.fs.joinpath(repo, path), 'wb'))

        fd:write(source:read('*a') .. '\0')
        fd:close()
        source:close()
        child.lua(R .. ':refresh()')
        helpers.wait_until(
            child,
            [[(function()
            for _, bytes in ipairs(_G.sent) do
                if bytes:find('f=100', 1, true) then
                    return true
                end
            end
        end)()]]
        )

        local sent = pngs()

        eq(
            sent[#sent].bytes,
            vim.uv.fs_stat(FIXTURES .. '/sample.png').size + 1
        )
        H.wait_diff(child, 'unstaged ' .. path)
    end
end

T['unified']['staging on an image row works as on the header'] = function()
    show('changed.png')
    child.lua('vim.api.nvim_set_current_win(' .. R .. '.diff_win)')
    child.lua('_G.notes = {}')
    child.lua('vim.api.nvim_win_set_cursor(0, { 1, 0 })')
    child.type_keys('s')

    local on_header = child.lua_get('_G.notes')

    eq(on_header, { '[iter] No hunk under the cursor' })
    child.lua('_G.notes = {}')
    child.lua('vim.api.nvim_win_set_cursor(0, { 5, 0 })')
    child.type_keys('s')

    eq(child.lua_get('_G.notes'), on_header)
end

T['unified']['all-files mode shows the images among the text'] = function()
    show('changed.png')
    child.lua('vim.api.nvim_set_current_win(' .. H.LIST_WIN .. ')')
    child.type_keys('=')
    helpers.wait_until(child, '#' .. V .. '.document.sections == 4')

    local sent = {}
    local ids = {}

    for _, png in ipairs(pngs()) do
        sent[png.id] = true
    end

    for _, mark in ipairs(overlays()) do
        ids[mark.id] = true
        eq(sent[mark.id], true)
    end

    -- added.png new, changed.png old and new, gone.png old.
    eq(vim.tbl_count(ids), 4)
    eq(vim.tbl_contains(lines(), 'two'), true)
end

T['unified']['a reviewed image collapses to its header in all-files mode'] = function()
    show('changed.png')
    H.focus_list(child)
    child.type_keys('=')
    helpers.wait_until(child, '#' .. V .. '.document.sections == 4')
    H.select(child, 'unstaged', 'changed.png')
    child.type_keys('r')
    helpers.wait_until(
        child,
        V .. '.document.sections[2].collapsed == true',
        5000
    )

    local section = child.lua_get(
        '{ '
            .. V
            .. '.document.sections[2].first, '
            .. V
            .. '.document.sections[2].last }'
    )
    local ids = {}

    eq(section[1], section[2])

    for _, mark in ipairs(overlays()) do
        ids[mark.id] = true
    end

    -- added.png and gone.png only.
    eq(vim.tbl_count(ids), 2)
end

T['unified']['a terminal rejecting an image takes the images away'] = function()
    show('changed.png')
    child.lua([[vim.api.nvim_exec_autocmds('TermResponse', {
        data = { sequence = '\27_Gi=' .. (0x1A0000 + 1) .. ';ENOMEM:no room\27\\' },
    })]])
    helpers.wait_until(child, '#' .. V .. '.rows == 1')

    eq(lines(), { 'changed.png' })
    eq(#overlays(), 0)
end

T['unified']['a terminal attached anew gets the images again'] = function()
    show('changed.png')
    eq(#pngs(), 2)

    child.lua([[
        _G.sent = {}
        vim.api.nvim_exec_autocmds('UIEnter', {})
        for _, sequence in ipairs({
            '\27_Gi=' .. 0x1A0000 .. ';OK\27\\',
            '\27[?62;22c',
        }) do
            vim.api.nvim_exec_autocmds('TermResponse', {
                data = { sequence = sequence },
            })
        end
    ]])
    helpers.wait_until(child, [[require('iter.graphics').on()]])

    local sent = pngs()

    eq(#sent, 2)
    expect_rows(of(overlays(), sent[1].id), sent[1], 3)
end

T['split'] = new_set({ hooks = { pre_case = terminal_with_images } })

T['split']['puts the old image left of the new one'] = function()
    show('changed.png')
    to_split()

    local sent = pngs()
    local old, new = sent[1], sent[2]

    -- The split's sides have room for both at their own size.
    eq(#sent, 2)
    eq({ old.cols, old.rows }, { 48, 16 })
    eq({ new.cols, new.rows }, { 32, 12 })

    eq(lines('old')[2], '')
    eq(lines()[2], '')
    expect_rows(overlays('old'), old, 3)
    expect_rows(overlays(), new, 3)
    expect_screenshot('images-split')
end

T['split']['an added image faces fillers'] = function()
    show('added.png')
    to_split()

    eq(#overlays('old'), 0)
    eq(#overlays(), pngs()[#pngs()].rows)
end

T['split']['the next change skips the fillers beside a deleted image'] = function()
    show('gone.png')
    to_split()
    child.lua('vim.api.nvim_win_set_cursor(0, { 1, 0 })')
    child.type_keys(']c')

    eq(H.diff_cursor(child), 1)
end

T['without images'] = new_set()

T['without images']['a PNG stays a binary file with its header alone'] = function()
    show('changed.png')

    eq(lines(), { 'changed.png' })
    eq(header():find('binary', 1, true) ~= nil, true)
    eq(#overlays(), 0)
end

T['without images']['images come when the terminal answers late'] = function()
    show('changed.png')
    eq(#lines(), 1)

    terminal_with_images()
    helpers.wait_until(child, '#' .. V .. '.rows > 1')

    eq(#pngs(), 2)
end

local CONVERTER_LOG = vim.fs.joinpath(vim.env.ITER_TEST_HOME, 'converter.log')

--- The calls of the fake converters in tests/bin.
---@return string[]
local function conversions()
    return vim.fn.filereadable(CONVERTER_LOG) == 1
            and vim.fn.readfile(CONVERTER_LOG)
        or {}
end

--- Add `photo.jpg`, changed from sample.jpg to that JPEG with one byte more,
--- and `anim.gif` untracked, with the converter's cache and log empty. The
--- fake converters make every image sample.png.
local function with_converted()
    copy('sample.jpg', 'photo.jpg')
    helpers.git(repo, { 'add', 'photo.jpg' })
    helpers.git(repo, { 'commit', '--quiet', '-m', 'photo' })

    local fd = assert(io.open(vim.fs.joinpath(repo, 'photo.jpg'), 'ab'))

    fd:write('\0')
    fd:close()
    copy('sample.gif', 'anim.gif')
    vim.fn.delete(require('iter.graphics.convert').dir(), 'rf')
    vim.fn.delete(CONVERTER_LOG)
    terminal_with_images()
end

--- Wait until the shown file's conversions ended and its images show.
local function wait_converted()
    helpers.wait_until(
        child,
        'next('
            .. V
            .. '.files[1].image_sources or {}) == nil and #'
            .. V
            .. '.rows > 1'
    )
end

---@return table<integer, IterTestPng>
local function pngs_by_id()
    local result = {}

    for _, png in ipairs(pngs()) do
        result[png.id] = png
    end

    return result
end

T['converted'] = new_set({ hooks = { pre_case = with_converted } })

T['converted']['a JPEG shows once converted, stacked'] = function()
    show('photo.jpg')
    wait_converted()

    local sent = pngs_by_id()
    local marks = overlays()
    local old = vim.tbl_filter(function(mark)
        return mark.lnum < 19
    end, marks)
    local new = vim.tbl_filter(function(mark)
        return mark.lnum > 19
    end, marks)

    eq(#conversions(), 2)
    eq(#pngs(), 2)
    eq(lines()[2], 'old')
    eq(lines()[19], 'new')
    eq({ sent[old[1].id].cols, sent[old[1].id].rows }, { 48, 16 })
    eq(sent[old[1].id].bytes, vim.uv.fs_stat(FIXTURES .. '/sample.png').size)
    expect_rows(old, sent[old[1].id], 3)
    expect_rows(new, sent[new[1].id], 20)
end

T['converted']['a JPEG shows once converted, side by side'] = function()
    show('photo.jpg')
    to_split()
    wait_converted()

    local sent = pngs_by_id()
    local old, new = overlays('old'), overlays()

    eq(old[1].id ~= new[1].id, true)
    expect_rows(old, sent[old[1].id], 3)
    expect_rows(new, sent[new[1].id], 3)
end

T['converted']['a GIF converts its first frame'] = function()
    show('anim.gif')
    wait_converted()

    local calls = conversions()

    eq(#calls, 1)
    eq(calls[1]:match(' gif:%S+%.source%.gif%[0%] ') ~= nil, true)
    expect_rows(overlays(), pngs()[1], 3)
end

T['converted']['without a converter a JPEG stays binary'] = function()
    child.lua([[
        local convert = require('iter.graphics.convert')
        convert.PROGRAMS = {}
        convert.reset()
    ]])
    show('photo.jpg')

    eq(lines(), { 'photo.jpg' })
    eq(header():find('binary', 1, true) ~= nil, true)
    eq(conversions(), {})
end

return T
