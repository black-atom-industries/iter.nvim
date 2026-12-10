local helpers = dofile('tests/helpers.lua')
local H = dofile('tests/helpers_review.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo

local S = 'require("iter").drawer'

--- Keep the status a drawer in the child, whatever the default style.
local function pin_drawer()
    child.lua(
        [[require('iter').config = require('iter.config').resolve({ status = { style = 'drawer' } })]]
    )
end

--- Record what `vim.ui.open` is asked to open instead of opening it.
local function stub_open()
    child.lua([[
        _G.opened = {}
        vim.ui.open = function(path)
            table.insert(_G.opened, path)
        end
        _G.notes = {}
        vim.notify = function(msg, level)
            table.insert(_G.notes, { msg, level })
        end
    ]])
end

---@return string[]
local function opened()
    return child.lua_get('_G.opened')
end

---@param rel string
---@return string
local function abs(rel)
    return vim.fs.joinpath(repo, rel)
end

---@param side string
---@param path string
local function select_drawer_item(side, path)
    child.lua(
        [[
        local side, path = ...
        local d = require('iter').drawer
        for lnum, row in ipairs(d.rows) do
            if row[side] ~= nil and row[side].path == path then
                vim.api.nvim_win_set_cursor(d.win, { lnum, 0 })
                d:select(lnum, side)
                return
            end
        end
        error('no row for ' .. side .. ' ' .. path)
    ]],
        { side, path }
    )
end

--- Open the status sidebar and wait for it.
local function open_sidebar()
    child.cmd('Iter')
    helpers.wait_until(
        child,
        S .. ' ~= nil and ' .. S .. '.panel ~= nil and ' .. S .. ':is_open()'
    )
end

--- Put the sidebar's cursor on `path` and focus the panel.
---@param path string
local function select_sidebar(path)
    child.lua([[require('iter').drawer:select_path(...)]], { path })
    child.lua(
        [[vim.api.nvim_set_current_win(require('iter').drawer.panel.win)]]
    )
end

local T = new_set({
    hooks = {
        pre_case = function()
            repo = helpers.create_fixture_repo()
            helpers.start_child(child, repo)
            stub_open()
        end,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['drawer'] = new_set()

T['drawer']['O opens the selected file'] = function()
    pin_drawer()
    child.cmd('Iter')
    helpers.wait_until(child, S .. ' ~= nil and ' .. S .. '.win ~= nil')
    select_drawer_item('unstaged', 'modified.txt')
    child.type_keys('O')

    eq(opened(), { abs('modified.txt') })
    eq(child.lua_get(S .. ':is_open()'), true)
end

T['drawer']['O on a deleted file warns and opens nothing'] = function()
    pin_drawer()
    child.cmd('Iter')
    helpers.wait_until(child, S .. ' ~= nil and ' .. S .. '.win ~= nil')
    select_drawer_item('unstaged', 'deleted.txt')
    child.type_keys('O')

    eq(opened(), {})
    eq(child.lua_get('#_G.notes'), 1)
    eq(
        child.lua_get('_G.notes[1][1]'):find('deleted.txt is deleted', 1, true)
            ~= nil,
        true
    )
end

T['sidebar'] = new_set()

T['sidebar']['O in the tree opens the file under the cursor'] = function()
    open_sidebar()
    select_sidebar('modified.txt')
    child.type_keys('O')

    eq(opened(), { abs('modified.txt') })
end

T['sidebar']['O in the tree opens a directory'] = function()
    open_sidebar()
    select_sidebar('untracked_dir/')
    child.type_keys('O')

    eq(opened(), { abs('untracked_dir/') })
end

T['sidebar']['O in the diff opens the file of the diff'] = function()
    open_sidebar()
    child.lua([[require('iter').drawer:select_path(...)]], { 'modified.txt' })
    child.lua([[require('iter').drawer:show_selection(false)]])
    helpers.wait_until(
        child,
        [[(function()
            local s = require('iter').drawer
            local f = s.view.files[1]
            return f ~= nil and f.path == 'modified.txt' and s.view:is_shown()
        end)()]]
    )
    child.lua([[vim.api.nvim_set_current_win(require('iter').drawer.pane)]])
    child.type_keys('O')

    eq(opened(), { abs('modified.txt') })
end

T['review'] = new_set()

T['review']['O in the tree opens the file under the cursor'] = function()
    H.open(child)
    H.select(child, 'unstaged', 'modified.txt')
    H.focus_list(child)
    child.type_keys('O')

    eq(opened(), { abs('modified.txt') })
end

T['review']['O in the tree opens a directory'] = function()
    H.open(child)
    H.select(child, 'unstaged', 'untracked_dir/')
    H.focus_list(child)
    child.type_keys('O')

    eq(opened(), { abs('untracked_dir/') })
end

T['review']['O in the tree on a deleted file warns and opens nothing'] = function()
    H.open(child)
    H.select(child, 'unstaged', 'deleted.txt')
    H.focus_list(child)
    child.type_keys('O')

    eq(opened(), {})
    eq(child.lua_get('#_G.notes'), 1)
    eq(
        child.lua_get('_G.notes[1][1]'):find('deleted.txt is deleted', 1, true)
            ~= nil,
        true
    )
end

T['review']['O in the diff opens the file of the diff'] = function()
    H.open(child)
    H.select(child, 'unstaged', 'modified.txt')
    H.wait_diff(child, 'unstaged modified.txt')
    child.lua([[vim.api.nvim_set_current_win(]] .. H.R .. [[.diff_win)]])
    child.type_keys('O')

    eq(opened(), { abs('modified.txt') })
end

return T
