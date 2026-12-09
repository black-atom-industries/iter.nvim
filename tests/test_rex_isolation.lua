-- Tests never reach the real Rex: `tests/minimal_init.lua` clears Rex's pane
-- variables and puts the failing stub `tests/bin/rex` first on PATH, here
-- and in every child Neovim.

local helpers = dofile('tests/helpers.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local stub = vim.fn.fnamemodify('tests/bin/rex', ':p')

local CHECK = [[{
    rex = vim.fn.exepath('rex'),
    vars = {
        vim.env.REX_BLOCK or '',
        vim.env.REX_SERVER or '',
        vim.env.REX_SESSION or '',
        vim.env.REX_BIN_DIR or '',
        vim.env.ITER_REX_TARGET or '',
    },
    others = vim.tbl_filter(function(dir)
        return vim.fn.executable(dir .. '/rex') == 1
    end, vim.list_slice(vim.split(vim.env.PATH, ':'), 2)),
    tmpdir = vim.env.TMPDIR,
    home = vim.env.ITER_TEST_HOME,
}]]

---@param state { rex: string, vars: string[], others: string[], tmpdir: string, home: string }
local function expect_isolated(state)
    eq(state.rex, stub)
    eq(state.others, {})
    eq(state.vars, { '', '', '', '', '' })
    eq(state.tmpdir, state.home .. '/tmp')
end

local T = new_set({
    hooks = {
        post_case = function()
            child.stop()
        end,
    },
})

T['the test process sees only the stub'] = function()
    expect_isolated(loadstring('return ' .. CHECK)())
end

T['a child Neovim sees only the stub'] = function()
    child.start({ '-u', helpers.minimal_init })

    expect_isolated(child.lua_get(CHECK))
end

T['the stub fails and says why'] = function()
    child.start({ '-u', helpers.minimal_init })

    local result = child.lua_get(
        [[vim.system({ 'rex', '--version' }, { text = true }):wait()]]
    )

    eq(result.code, 1)
    eq(result.stderr, 'the real rex was called from a test\n')
end

return T
