-- `:Iter rex install` and the Rex module it writes. The install runs in a
-- child Neovim whose config lives in the test's temporary HOME, and the
-- module runs there under a fake `rex` global. No real Rex is asked.

local helpers = dofile('tests/helpers.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality
local expect = MiniTest.expect

local child = MiniTest.new_child_neovim()
---@type string
local repo

local VALUES = {
    nvim = '/opt/nvim "x"/bin/nvim',
    rex_bin_dir = '/Applications/Rex Server.app/Contents/MacOS',
    iter = '/Users/me/iter.nvim',
    tmpdir = '/private/var/folders/xy/T/',
    user = 'me',
    data_home = '/Users/me/.local/share',
    appname = 'nvim',
}

local AGENT = 'block:01a1f658-997c-79c0-ae26-1bf77b9ba798'
local POPUP_BLOCK = 'block:01a1f658-aaaa-7000-8000-00000000beef'
local POPUP = 'layer:01a1f658-aaaa-7000-8000-000000000001'

--- Replace `iter.rex.cli` in the child: `rex config check` answers `check`,
--- and calls land in `_G.rex_calls` as `{ args, bin }`.
---@param check? { code: integer, stdout: string, stderr: string }
local function fake_cli(check)
    child.lua(
        [[
        local check = ...
        _G.rex_calls = {}
        package.loaded['iter.rex.cli'] = {
            run = function(args, stdin, bin)
                local init = args[4]
                table.insert(_G.rex_calls, {
                    args = args,
                    bin = bin,
                    -- What the scratch config held while Rex read it.
                    init = init and vim.fn.readfile(init) or nil,
                    module = init and vim.fn.readfile(vim.fs.dirname(init) .. '/iter/review.lua')[1] or nil,
                })
                return check or { code = 0, stdout = 'ok', stderr = '' }
            end,
        }
    ]],
        { check }
    )
end

--- Load the module from `text` in the child under a fake `rex` that records
--- actions, `exec` calls and layer states. `exec` answers from
--- `_G.exec_reply`, `session.view` from `_G.view`.
---@param text string
local function load_module(text)
    child.lua(
        [[
        local text = ...
        _G.actions, _G.execs, _G.states = {}, {}, {}
        _G.exec_reply = { ok = true, code = 0, stdout = '', stderr = '' }
        _G.view = { windows = {} }
        _G.rex = {
            action = function(spec)
                _G.actions[spec.name] = spec
            end,
            exec = function(argv, opts)
                table.insert(_G.execs, { argv = argv, opts = opts })
                return _G.exec_reply
            end,
            session = {
                view = function()
                    return _G.view
                end,
                set_layer_state = function(args)
                    table.insert(_G.states, args)
                    return {}
                end,
            },
        }
        _G.module = assert(loadstring(text))()
    ]],
        { text }
    )
end

--- Run the action `iter_review` in the child for the pane `block`.
---@param block string
---@param args? table
local function run_action(block, args)
    child.lua(
        [[
        local block, args = ...
        _G.actions.iter_review.run({ block_id = block, session_id = 'session:s' }, args or {})
    ]],
        { block, args or {} }
    )
end

---@return table
local function last_exec()
    return child.lua_get([[_G.execs[#_G.execs] ]])
end

--- The value after `flag` in the last `exec`'s argv.
---@param flag string
---@return string?
local function exec_arg(flag)
    local argv = last_exec().argv

    for i, value in ipairs(argv) do
        if value == flag then
            return argv[i + 1]
        end
    end

    return nil
end

local T = new_set({
    hooks = {
        pre_case = function()
            repo = helpers.create_repo({ ['a.lua'] = { 'one' } })
            helpers.start_child(child, repo)
            child.lua([[
                _G.notes = {}
                vim.notify = function(msg, level)
                    table.insert(_G.notes, { msg, level })
                end
            ]])
        end,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
        end,
    },
})

T['path()'] = new_set()

T['path()']['sits beside Rex config file'] = function()
    eq(
        child.lua_get([[require('iter.rex.install').path()]]),
        vim.env.XDG_CONFIG_HOME .. '/rex/iter/review.lua'
    )

    child.lua([[vim.env.REX_CONFIG = '/etc/rex/main.lua']])

    eq(
        child.lua_get([[require('iter.rex.install').path()]]),
        '/etc/rex/iter/review.lua'
    )

    child.lua(
        [[vim.env.REX_CONFIG = nil; vim.env.XDG_CONFIG_HOME = 'relative']]
    )

    eq(
        child.lua_get([[require('iter.rex.install').path()]]),
        vim.env.HOME .. '/.config/rex/iter/review.lua'
    )
end

T['module()'] = new_set()

T['module()']['fills in every path as a Lua string'] = function()
    local text =
        child.lua_get([[require('iter.rex.install').module(...)]], { VALUES })

    -- No placeholder is left.
    eq(text:match("'@%u[%u_]*@'"), nil)
    eq(text:find([[M.nvim = "/opt/nvim \"x\"/bin/nvim"]], 1, true) ~= nil, true)
    eq(
        text:find(
            [[M.rex_bin_dir = "/Applications/Rex Server.app/Contents/MacOS"]],
            1,
            true
        ) ~= nil,
        true
    )
    eq(
        text:match('\nM%.version = (%d+)'),
        tostring(child.lua_get([[require('iter.rex.install').version()]]))
    )

    load_module(text)

    eq(child.lua_get([[_G.module.nvim]]), VALUES.nvim)
    eq(child.lua_get([[_G.module.tmpdir]]), VALUES.tmpdir)
end

T['the module'] = new_set({
    hooks = {
        pre_case = function()
            load_module(
                child.lua_get(
                    [[require('iter.rex.install').module(...)]],
                    { VALUES }
                )
            )
        end,
    },
})

T['the module']['defines iter_review with its arguments and binds no key'] = function()
    child.lua([[_G.module.setup({})]])

    eq(child.lua_get([[vim.tbl_keys(_G.actions)]]), { 'iter_review' })
    eq(child.lua_get([[_G.actions.iter_review.args]]), {
        placement = 'string?',
        reuse = 'boolean?',
        toggle = 'boolean?',
        width = 'number?',
        height = 'number?',
        base = 'string?',
        staged = 'boolean?',
        message = 'string?',
        path = 'string?',
    })
    eq(child.lua_get([[_G.rex.bind]]), vim.NIL)
end

T['the module']['runs the launcher with the paths it was written with'] = function()
    child.lua([[_G.module.setup({})]])
    run_action(AGENT)

    eq(last_exec(), {
        argv = {
            VALUES.nvim,
            '--headless',
            '--clean',
            '-l',
            VALUES.iter .. '/lua/iter/rex/launch.lua',
            '--block',
            AGENT,
            '--session',
            'session:s',
            '--placement',
            'tab',
            '--reuse',
            '1',
            '--module-version',
            tostring(child.lua_get([[_G.module.version]])),
            '--tmpdir',
            VALUES.tmpdir,
            '--user',
            'me',
        },
        opts = {
            timeout = 20,
            env = {
                REX_BIN_DIR = VALUES.rex_bin_dir,
                XDG_DATA_HOME = VALUES.data_home,
                NVIM_APPNAME = VALUES.appname,
            },
        },
    })
end

T['the module']['takes a call over setup over the defaults'] = function()
    child.lua([[_G.module.setup({ placement = 'split', reuse = false })]])

    run_action(AGENT)
    eq({ exec_arg('--placement'), exec_arg('--reuse'), exec_arg('--base') }, {
        'split',
        '0',
        nil,
    })

    run_action(AGENT, { placement = 'popup', reuse = true, base = 'main' })
    eq({ exec_arg('--placement'), exec_arg('--reuse'), exec_arg('--base') }, {
        'popup',
        '1',
        'main',
    })
end

T['the module']['asks for the staged changes per call only'] = function()
    child.lua([[_G.module.setup({ staged = true })]])

    run_action(AGENT)
    eq(exec_arg('--staged'), nil)

    run_action(AGENT, { staged = true })
    eq(exec_arg('--staged'), '1')
end

T['the module']['passes the popup size of setup, and a call over it'] = function()
    child.lua([[_G.module.setup({ width = 0.95, height = 1 })]])

    run_action(AGENT)
    eq({ exec_arg('--width'), exec_arg('--height') }, { '0.95', '1' })

    run_action(AGENT, { width = 0.6 })
    eq({ exec_arg('--width'), exec_arg('--height') }, { '0.6', '1' })
end

T['the module']['shows the launcher error'] = function()
    child.lua([[
        _G.module.setup({})
        _G.exec_reply = { ok = false, code = 1, stdout = '', stderr = 'iter: no program runs in 9ba798\n' }
    ]])

    eq(
        child.lua_get(
            [[select(2, pcall(_G.actions.iter_review.run, { block_id = ... }, {}))]],
            { AGENT }
        ),
        'iter: no program runs in 9ba798'
    )
end

--- A session view: the agent in the first tab, and with `popup_tab` the
--- review popup in that tab (1) or in a second one (2).
---@param popup_tab? integer
local function set_view(popup_tab)
    child.lua(
        [[
        local agent, popup, layer, popup_tab = ...
        _G.view = { windows = {
            { layers = { { kind = 'tiled', layer_id = 'layer:agents', blocks = { { block_id = agent } } } } },
            { layers = { { kind = 'tiled', layer_id = 'layer:edit', blocks = {} } } },
        } }
        if popup_tab then
            table.insert(_G.view.windows[popup_tab].layers,
                { kind = 'floating', layer_id = layer, blocks = { { block_id = popup, label = 'iter' } } })
        end
    ]],
        { AGENT, POPUP_BLOCK, POPUP, popup_tab or false }
    )
end

T['the module']['toggle hides the tab review popup and brings it back'] = function()
    child.lua([[_G.module.setup({ placement = 'popup', toggle = true })]])

    -- No popup in the tab: launch one.
    set_view()
    run_action(AGENT)

    eq(child.lua_get([[#_G.execs]]), 1)

    -- In the popup: hide it.
    set_view(1)
    run_action(POPUP_BLOCK)

    -- Over the agent again: bring it back, with focus.
    run_action(AGENT)

    eq(child.lua_get([[#_G.execs]]), 1)
    eq(child.lua_get([[_G.states]]), {
        { layer_id = POPUP, state = 'minimized' },
        { layer_id = POPUP, state = 'normal', focus = true },
    })

    -- A key with another placement opens its own review.
    run_action(AGENT, { placement = 'split' })

    eq(child.lua_get([[#_G.execs]]), 2)
end

--- A session view with these popups in the agent's tab, each a label; the
--- popup `i` is the layer `layer:<i>` with the block `block:<i>`.
---@param labels string[]
local function set_popups(labels)
    child.lua(
        [[
        local agent, labels = ...
        local layers = { { kind = 'tiled', layer_id = 'layer:agents', blocks = { { block_id = agent } } } }
        for i, label in ipairs(labels) do
            table.insert(layers, { kind = 'floating', layer_id = 'layer:' .. i,
                blocks = { { block_id = 'block:' .. i, label = label } } })
        end
        _G.view = { windows = { { layers = layers } } }
    ]],
        { AGENT, labels }
    )
end

T['the module']['toggle keeps a popup per folder and for the staged changes'] = function()
    child.lua([[_G.module.setup({ placement = 'popup', toggle = true })]])

    local folder = '/repos/web.worktrees/fix'
    local calls = {
        { {}, 'iter' },
        { { staged = true }, 'iter · staged' },
        { { path = folder .. '/' }, 'iter · web.worktrees/fix' },
        {
            { path = folder, staged = true },
            'iter · web.worktrees/fix · staged',
        },
    }

    for i, call in ipairs(calls) do
        local others = {}

        for j, other in ipairs(calls) do
            if j ~= i then
                table.insert(others, other[2])
            end
        end

        child.lua([[_G.execs, _G.states = {}, {}]])

        -- The popups of other reviews stay as they are.
        set_popups(others)
        run_action(AGENT, call[1])

        eq(child.lua_get([[#_G.execs]]), 1)
        eq(exec_arg('--label') or 'iter', call[2])
        eq(child.lua_get([[_G.states]]), {})

        -- Its own comes back.
        set_popups({ call[2], unpack(others) })
        run_action(AGENT, call[1])

        eq(child.lua_get([[#_G.execs]]), 1)
        eq(
            child.lua_get([[_G.states]]),
            { { layer_id = 'layer:1', state = 'normal', focus = true } }
        )
    end
end

T['the module']['a message is kept by a call of its own, then the staged review opens or comes back'] = function()
    child.lua([[_G.module.setup({ placement = 'popup', toggle = true })]])

    local text = "fix: it's\n\n- body"

    set_popups({ 'iter' })
    run_action(AGENT, { message = text })

    eq(child.lua_get([[#_G.execs]]), 2)
    eq(
        { exec_arg('--message'), exec_arg('--staged'), exec_arg('--label') },
        { nil, '1', 'iter · staged' }
    )

    child.lua([[table.remove(_G.execs)]])
    eq({ exec_arg('--message'), exec_arg('--staged') }, { text, '1' })

    child.lua([[_G.execs, _G.states = {}, {}]])
    set_popups({ 'iter · staged' })
    run_action(AGENT, { message = text })

    eq(child.lua_get([[#_G.execs]]), 1)
    eq(exec_arg('--message'), text)
    eq(
        child.lua_get([[_G.states]]),
        { { layer_id = 'layer:1', state = 'normal', focus = true } }
    )
end

T['the module']['toggle hides the popup the key runs in, whatever it shows'] = function()
    child.lua([[_G.module.setup({ placement = 'popup', toggle = true })]])
    set_popups({ 'iter · staged', 'iter' })

    run_action('block:1')
    run_action('block:2')

    eq(child.lua_get([[#_G.execs]]), 0)
    eq(child.lua_get([[_G.states]]), {
        { layer_id = 'layer:1', state = 'minimized' },
        { layer_id = 'layer:2', state = 'minimized' },
    })
end

T['the module']['toggle leaves the popup of another tab alone'] = function()
    child.lua([[_G.module.setup({ placement = 'popup', toggle = true })]])
    set_view(2)

    run_action(AGENT)

    eq(child.lua_get([[#_G.execs]]), 1)
    eq(child.lua_get([[_G.states]]), {})
end

T['run()'] = new_set()

T['run()']['writes the module, checks a scratch copy, and leaves it alone the next time'] = function()
    fake_cli()

    local result =
        child.lua_get([[require('iter.rex.install').run(...)]], { VALUES })
    local path = vim.env.XDG_CONFIG_HOME .. '/rex/iter/review.lua'

    eq(result, {
        path = path,
        outcome = 'created',
        checked = true,
        check = 'ok',
        loads = false,
    })
    eq(
        table.concat(vim.fn.readfile(path), '\n') .. '\n',
        child.lua_get([[require('iter.rex.install').module(...)]], { VALUES })
    )

    local call = child.lua_get([[_G.rex_calls[1] ]])

    eq(call.bin, VALUES.rex_bin_dir .. '/rex')
    eq(
        vim.list_slice(call.args, 1, 3),
        { '--autostart=false', 'config', 'check' }
    )
    expect.no_equality(call.args[4], vim.env.XDG_CONFIG_HOME .. '/rex/init.lua')
    eq(call.init, { "require('iter.review').setup({})" })
    eq(call.module, vim.fn.readfile(path)[1])
    -- The scratch config is gone.
    eq(vim.fn.isdirectory(vim.fs.dirname(call.args[4])), 0)

    eq(
        child.lua_get(
            [[require('iter.rex.install').run(...).outcome]],
            { VALUES }
        ),
        'unchanged'
    )

    vim.fn.writefile({ 'old' }, path)

    eq(
        child.lua_get(
            [[require('iter.rex.install').run(...).outcome]],
            { VALUES }
        ),
        'updated'
    )
    eq(child.lua_get([[require('iter.rex.install').status()]]), 'current')
end

T['run()']['knows when init.lua loads the module'] = function()
    fake_cli()
    helpers.write_file(
        vim.env.XDG_CONFIG_HOME .. '/rex/init.lua',
        { "require('iter.review').setup({ placement = 'popup' })" }
    )

    eq(
        child.lua_get(
            [[require('iter.rex.install').run(...).loads]],
            { VALUES }
        ),
        true
    )

    vim.fn.delete(vim.env.XDG_CONFIG_HOME .. '/rex', 'rf')
end

T[':Iter rex install'] = new_set()

T[':Iter rex install']['says what it wrote and what is left to do'] = function()
    fake_cli()
    child.lua(
        [[vim.env.REX_BIN_DIR = '/Applications/Rex Server.app/Contents/MacOS']]
    )
    child.cmd('Iter rex install')

    local path = vim.env.XDG_CONFIG_HOME .. '/rex/iter/review.lua'

    eq(child.lua_get([[_G.notes]]), {
        {
            table.concat({
                '[iter] Wrote ' .. path,
                'rex config check: the module loads cleanly',
                'Add to '
                    .. vim.env.XDG_CONFIG_HOME
                    .. '/rex/init.lua, then run `rex config reload`:',
                "  require('iter.review').setup({})",
                "  rex.bind('cmd+r', 'iter_review')",
            }, '\n'),
            vim.log.levels.INFO,
        },
    })

    local text = table.concat(vim.fn.readfile(path), '\n')

    eq(
        text:find(
            'M.rex_bin_dir = "/Applications/Rex Server.app/Contents/MacOS"',
            1,
            true
        ) ~= nil,
        true
    )
    eq(
        text:find(
            'M.nvim = ' .. string.format('%q', child.lua_get('vim.v.progpath')),
            1,
            true
        ) ~= nil,
        true
    )

    vim.fn.delete(vim.env.XDG_CONFIG_HOME .. '/rex', 'rf')
end

T[':Iter rex install']['warns with what rex config check found'] = function()
    fake_cli({ code = 1, stdout = '', stderr = 'Error: init.lua:3: boom' })
    child.lua(
        [[vim.env.REX_BIN_DIR = '/Applications/Rex Server.app/Contents/MacOS']]
    )
    child.cmd('Iter rex install')

    local note = child.lua_get([[_G.notes[1] ]])

    eq(note[2], vim.log.levels.WARN)
    eq(
        vim.split(note[1], '\n')[2] .. '\n' .. vim.split(note[1], '\n')[3],
        'rex config check found problems:\nError: init.lua:3: boom'
    )

    vim.fn.delete(vim.env.XDG_CONFIG_HOME .. '/rex', 'rf')
end

T[':Iter rex install']['takes only install, and completes it'] = function()
    ---@param cmd string
    ---@return string
    local function error_of(cmd)
        return child.lua_get(
            [[(select(2, pcall(vim.cmd, ...)):match('%[iter%][^\n]*'))]],
            { cmd }
        )
    end

    eq(error_of('Iter rex'), '[iter] Usage: :Iter rex install')
    eq(error_of('Iter rex update'), '[iter] Usage: :Iter rex install')
    eq(error_of('Iter rex install now'), '[iter] Too many arguments for rex')
    eq(child.lua_get([[_G.notes]]), {})
    eq(child.lua_get([[vim.fn.getcompletion('Iter rex ', 'cmdline')]]), {
        'install',
    })
    eq(
        vim.tbl_contains(
            child.lua_get([[vim.fn.getcompletion('Iter ', 'cmdline')]]),
            'rex'
        ),
        true
    )
end

return T
