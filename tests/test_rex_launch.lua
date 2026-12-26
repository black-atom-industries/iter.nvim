-- The launcher of iter's Rex module, `iter.rex.launch`, run in a child
-- Neovim against the fake of tests/helpers_rex_launch.lua.

local helpers = dofile('tests/helpers.lua')
local L = dofile('tests/helpers_rex_launch.lua')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()
---@type string
local repo
---@type string
local elsewhere
---@type table
local world

local OK = { code = 0, stdout = '', stderr = '' }

local SOCKET_WEB = L.TMPDIR .. 'nvim.me/a1/nvim.81001.0'
local SOCKET_API = L.TMPDIR .. 'nvim.me/b2/nvim.82001.0'

--- Install the fake with `world`, after a case changed it.
local function install()
    L.install(child, world)
end

---@return string
local function progpath()
    return child.lua_get('vim.v.progpath')
end

--- The command a new pane runs for the agent, ending in `last`.
---@param last string
---@return string[]
local function pane_command(last)
    return {
        '/usr/bin/env',
        'ITER_REX_TARGET=' .. L.AGENT,
        'ITER_REX_PID=' .. L.AGENT_PID,
        'ITER_REX_OWNED=1',
        'ITER_REX_MODULE=' .. L.MODULE,
        progpath(),
        last,
    }
end

---@param last? string
---@return table
local function layout(last)
    return {
        block = {
            flavor = 'com.superlogical.terminal.shell',
            label = 'iter',
            options = {
                command = pane_command(last or 'iter://review'),
                cwd = repo,
            },
        },
    }
end

---@return string[]
local function opened_in()
    return child.lua_get(
        [[vim.tbl_map(function(open) return open.socket end, _G.rex_opens)]]
    )
end

local T = new_set({
    hooks = {
        pre_case = function()
            repo = helpers.create_repo({ ['a.lua'] = { 'one' } })
            elsewhere = helpers.create_repo({ ['b.lua'] = { 'two' } })
            vim.fn.mkdir(repo .. '/src', 'p')
            helpers.start_child(child, repo)
            world = L.world(repo, elsewhere)
            install()
        end,
        post_case = function()
            child.stop()
            helpers.cleanup(repo)
            helpers.cleanup(elsewhere)
        end,
    },
})

T['arguments'] = new_set()

T['arguments']['are checked before Rex is asked'] = function()
    eq(L.launch(child, {}), {
        code = 1,
        stdout = '',
        stderr = 'iter: --block is required\n',
    })
    eq(
        L.launch(child, L.argv({ '--placement', 'float' })).stderr,
        'iter: unknown placement float, use tab, split or popup\n'
    )
    eq(
        L.launch(child, L.argv({ '--reuse', 'yes' })).stderr,
        'iter: --reuse takes 0 or 1\n'
    )
    eq(
        L.launch(child, L.argv({ '--staged', 'yes' })).stderr,
        'iter: --staged takes 0 or 1\n'
    )
    eq(
        L.launch(child, L.argv({ '--staged', '1', '--base', 'main' })).stderr,
        'iter: --staged and --base exclude each other\n'
    )
    eq(
        L.launch(child, L.argv({ '--colour' })).stderr,
        'iter: unknown argument --colour\n'
    )
    eq(
        L.launch(child, L.argv({ '--base' })).stderr,
        'iter: --base needs a value\n'
    )

    for _, size in ipairs({ '0', '-0.5', '1.2', '90%', 'nan' }) do
        eq(
            L.launch(child, L.argv({ '--width', size })).stderr,
            'iter: width takes a number above 0 and up to 1: ' .. size .. '\n'
        )
    end

    for _, base in ipairs({ 'main;rm -rf ~', "it's", 'a b', 'x|!ls', '$(id)' }) do
        eq(L.launch(child, L.argv({ '--base', base })), {
            code = 1,
            stdout = '',
            stderr = 'iter: --base takes a branch or another ref: '
                .. base
                .. '\n',
        })
    end
    eq(L.calls(child, 'rex'), {})
end

T['arguments']['run as a script under --clean, it finds iter and exits with the result'] = function()
    local launcher = vim.fs.joinpath(vim.fn.getcwd(), 'lua/iter/rex/launch.lua')
    local result = vim.system({
        vim.v.progpath,
        '--headless',
        '--clean',
        '-l',
        launcher,
        '--placement',
        'tab',
    }, { text = true }):wait()

    eq(
        { result.code, result.stdout, result.stderr },
        { 1, '', 'iter: --block is required\n' }
    )

    -- Past the arguments the launcher asks Rex, here the failing stub.
    result = vim.system({
        vim.v.progpath,
        '--headless',
        '--clean',
        '-l',
        launcher,
        '--block',
        L.AGENT,
    }, { text = true }):wait()

    eq(
        { result.code, result.stdout, result.stderr },
        { 1, '', 'iter: no program runs in 9ba798\n' }
    )
end

T['arguments']['a block outside a repository opens nothing'] = function()
    local outside = vim.fn.resolve(vim.fn.tempname())

    vim.fn.mkdir(outside, 'p')
    world.process[L.AGENT].foreground.cwd = outside
    install()

    local result = L.launch(child, L.argv())

    vim.fn.delete(outside, 'rf')

    eq(result.code, 1)
    eq(
        vim.startswith(
            result.stderr,
            'iter: ' .. outside .. ' is not in a git repository'
        ),
        true
    )
    eq(L.api_calls(child), {})
end

T['arguments']['a path is an absolute folder in a repository'] = function()
    eq(
        L.launch(child, L.argv({ '--path', 'src' })).stderr,
        'iter: --path takes an absolute folder: src\n'
    )
    eq(
        L.launch(child, L.argv({ '--path', repo .. '/nope' })).stderr,
        'iter: --path takes an absolute folder: ' .. repo .. '/nope\n'
    )
end

T['arguments']['a block without a program opens nothing'] = function()
    world.process[L.AGENT] = nil
    install()

    eq(L.launch(child, L.argv()), {
        code = 1,
        stdout = '',
        stderr = 'iter: no program runs in 9ba798\n',
    })
end

T['a new Neovim'] = new_set()

T['a new Neovim']['opens in a tab of its own, behind, then takes the focus'] = function()
    eq(L.launch(child, L.argv({ '--placement', 'tab', '--reuse', '0' })), OK)

    eq(L.api_calls(child), {
        {
            method = 'session.new_window',
            args = {
                window_label = 'iter · ' .. vim.fs.basename(repo),
                focus = false,
                layout = layout(),
            },
        },
        { method = 'session.focus_block', args = { block_id = 'block:new' } },
    })
    eq(
        L.calls(child, 'rex')[1],
        table.concat({
            'do',
            'com.superlogical.terminal.process',
            '-b',
            L.AGENT,
            '--json',
            '-s',
            L.SESSION,
        }, ' ')
    )
end

T['a new Neovim']['starts in the agent folder, also below the root'] = function()
    world.process[L.AGENT].foreground.cwd = repo .. '/src'
    install()

    eq(L.launch(child, L.argv({ '--reuse', '0' })), OK)

    local call = L.api_calls(child)[1]

    eq(call.args.layout.block.options.cwd, repo .. '/src')
    eq(call.args.window_label, 'iter · ' .. vim.fs.basename(repo))
end

T['a new Neovim']['opens beside the agent in a split'] = function()
    eq(L.launch(child, L.argv({ '--placement', 'split', '--reuse', '0' })), OK)

    eq(L.api_calls(child), {
        {
            method = 'session.new_split',
            args = {
                anchor_id = L.AGENT,
                direction = 'horizontal',
                side = 'after',
                focus = true,
                layout = layout(),
            },
        },
    })
end

T['a new Neovim']['opens in a popup over the agent'] = function()
    eq(L.launch(child, L.argv({ '--placement', 'popup', '--reuse', '0' })), OK)

    eq(L.api_calls(child), {
        {
            method = 'session.describe_block',
            args = { block_id = L.AGENT },
        },
        {
            method = 'session.new_layer',
            args = {
                window_id = L.TAB_API,
                bounds = { (1 - 0.9) / 2, (1 - 0.85) / 2, 0.9, 0.85 },
                focus = true,
                layout = layout(),
            },
        },
    })
end

T['a new Neovim']['opens in a centred popup of the given size'] = function()
    ---@param args string[]
    ---@return number[]
    local function bounds(args)
        local before = #L.api_calls(child)

        eq(
            L.launch(child, L.argv({ '--placement', 'popup', unpack(args) })),
            OK
        )

        return L.api_calls(child)[before + 2].args.bounds
    end

    eq(bounds({ '--width', '0.5', '--height', '0.75' }), {
        0.25,
        0.125,
        0.5,
        0.75,
    })
    eq(bounds({ '--width', '1', '--height', '1' }), { 0, 0, 1, 1 })
    eq(bounds({ '--height', '0.5' }), { (1 - 0.9) / 2, 0.25, 0.9, 0.5 })
end

T['a new Neovim']['reviews against a base'] = function()
    eq(L.launch(child, L.argv({ '--reuse', '0', '--base', 'main' })), OK)

    eq(L.api_calls(child)[1].args.layout, layout('+Iter review main'))
end

T['a new Neovim']['says why when Rex refuses the pane'] = function()
    world.fail['session.new_split'] = 'the window is full'
    install()

    eq(L.launch(child, L.argv({ '--placement', 'split', '--reuse', '0' })), {
        code = 1,
        stdout = '',
        stderr = 'iter: the window is full\n',
    })
end

T['arguments']['an outdated module says to install again'] = function()
    local argv = L.argv()

    argv[6] = '1'

    eq(L.launch(child, argv), {
        code = 1,
        stdout = '',
        stderr = 'iter: the Rex module is outdated (version 1, iter writes '
            .. L.MODULE
            .. '): run :Iter rex install, then rex config reload\n',
    })
end

T['reuse'] = new_set()

T['reuse']['a Neovim in the repository takes the review and the focus'] = function()
    world.remote[SOCKET_WEB].cwd = repo .. '/src'
    install()

    eq(L.launch(child, L.argv({ '--base', 'origin/main@{1}~2' })), OK)

    eq(opened_in(), { SOCKET_WEB })
    eq(child.lua_get('_G.rex_opens[1].fields'), {
        block = L.AGENT,
        pid = L.AGENT_PID,
        module = L.MODULE,
        base = 'origin/main@{1}~2',
    })
    eq(L.api_calls(child), {})
    eq(
        L.calls(child, 'rex')[#L.calls(child, 'rex')],
        'focus ' .. L.NVIM_WEB .. ' -s ' .. L.SESSION
    )
end

T['reuse']['takes the repository of the path, aimed at the agent'] = function()
    eq(L.launch(child, L.argv({ '--path', elsewhere })), OK)

    eq(opened_in(), { SOCKET_API })
    eq(child.lua_get('_G.rex_opens[1].fields'), {
        block = L.AGENT,
        pid = L.AGENT_PID,
        module = L.MODULE,
    })
end

T['reuse']['a new popup opens in the path under its label, aimed at the agent'] = function()
    local argv = { '--placement', 'popup', '--label', 'iter · web' }

    vim.list_extend(argv, { '--path', elsewhere })
    eq(L.launch(child, L.argv(argv)), OK)

    local block = L.api_calls(child)[2].args.layout.block

    eq(block.label, 'iter · web')
    eq(
        block.options,
        { command = pane_command('iter://review'), cwd = elsewhere }
    )
end

T['reuse']['asks the Neovim for the staged changes'] = function()
    world.remote[SOCKET_WEB].cwd = repo
    install()

    eq(L.launch(child, L.argv({ '--staged', '1' })), OK)

    eq(child.lua_get('_G.rex_opens[1].fields.staged'), true)
end

T['reuse']['a new Neovim opens the staged changes'] = function()
    eq(L.launch(child, L.argv({ '--staged', '1', '--reuse', '0' })), OK)

    eq(L.api_calls(child)[1].args.layout, layout('iter://review#staged'))
end

T['reuse']['probes only Neovims, all at once, through their server process'] = function()
    eq(L.launch(child, L.argv()), OK)

    eq(L.calls(child, 'children'), { '81000', '82000' })
    eq(L.calls(child, 'sockets'), {
        L.TMPDIR .. ' me 81000',
        L.TMPDIR .. ' me 81001',
        L.TMPDIR .. ' me 82000',
        L.TMPDIR .. ' me 82001',
    })
    -- The agent's tab first.
    eq(L.calls(child, 'remote'), {
        SOCKET_API .. ' getcwd() 2000',
        SOCKET_WEB .. ' getcwd() 2000',
    })
    -- Both Neovims are elsewhere: a new tab opens.
    eq(opened_in(), {})
    eq(L.api_calls(child)[1].method, 'session.new_window')
end

T['reuse']['the Neovim in the agent tab wins over the first in Rex order'] = function()
    world.remote[SOCKET_WEB].cwd = repo
    world.remote[SOCKET_API].cwd = repo
    install()

    eq(L.launch(child, L.argv()), OK)

    eq(opened_in(), { SOCKET_API })
end

T['reuse']['a Neovim that is busy, fails or does not answer does not count'] = function()
    for _, answer in ipairs({ 'busy', 'error', 'timeout' }) do
        world.remote[SOCKET_WEB].cwd = repo
        world.remote[SOCKET_API].cwd = repo
        world.remote[SOCKET_API].open = answer
        install()

        eq(L.launch(child, L.argv()), OK)
        eq({ answer, opened_in() }, { answer, { SOCKET_API, SOCKET_WEB } })
        eq(L.api_calls(child), {})
    end

    world.remote[SOCKET_WEB].open = 'busy'
    install()

    eq(L.launch(child, L.argv()), OK)
    eq(opened_in(), { SOCKET_API, SOCKET_WEB })
    eq(L.api_calls(child)[1].method, 'session.new_window')
end

T['reuse']['is skipped with reuse off'] = function()
    world.remote[SOCKET_WEB].cwd = repo
    install()

    eq(L.launch(child, L.argv({ '--reuse', '0' })), OK)

    eq(L.calls(child, 'rex'), {
        'do com.superlogical.terminal.process -b '
            .. L.AGENT
            .. ' --json -s '
            .. L.SESSION,
        'do com.superlogical.terminal.program_status -b '
            .. L.AGENT
            .. ' --json -s '
            .. L.SESSION,
        'api call session.new_window - -s ' .. L.SESSION,
        'api call session.focus_block - -s ' .. L.SESSION,
    })
    eq(L.calls(child, 'remote'), {})
end

T['reuse']['a popup reuses no other Neovim'] = function()
    world.remote[SOCKET_API].cwd = repo
    install()

    eq(L.launch(child, L.argv({ '--placement', 'popup' })), OK)
    eq(L.calls(child, 'remote'), {})
    eq(L.api_calls(child)[2].method, 'session.new_layer')
end

T['message'] = new_set()

T['message']['is kept in the store for the next commit, and nothing opens'] = function()
    local text = "fix: it's $(done)\n\n- body"

    world.process[L.AGENT].foreground.cwd = repo .. '/src'
    install()

    eq(L.launch(child, L.argv({ '--staged', '1', '--message', text })), OK)
    eq(L.api_calls(child), {})
    eq(opened_in(), {})
    eq(child.lua_get([[require('iter.store').load(...).message]], { repo }), {
        text = text,
        head = vim.trim(helpers.git(repo, { 'rev-parse', 'HEAD' })),
        block = L.AGENT,
    })
end

T['message']['needs a text and the staged changes'] = function()
    eq(
        L.launch(child, L.argv({ '--staged', '1', '--message', ' \n' })).stderr,
        'iter: --message takes a commit message\n'
    )
    eq(
        L.launch(child, L.argv({ '--message', 'fix: a' })).stderr,
        'iter: --message needs --staged 1\n'
    )
    eq(
        child.lua_get([[require('iter.store').load(...).message]], { repo }),
        vim.NIL
    )
end

T['no agent'] = new_set()

T['no agent']['a shell gets a new pane without a target'] = function()
    world.process[L.AGENT] = {
        foreground = { pid = 700, name = 'zsh', argv0 = '-zsh', cwd = repo },
    }
    install()

    eq(L.launch(child, L.argv({ '--reuse', '0' })), OK)

    eq(L.api_calls(child)[1].args.layout.block.options.command, {
        '/usr/bin/env',
        'ITER_REX_OWNED=1',
        'ITER_REX_MODULE=' .. L.MODULE,
        progpath(),
        'iter://review',
    })
end

T['no agent']['an agent named only by its status report still gets the target'] = function()
    world.process[L.AGENT] = {
        foreground = {
            pid = 700,
            name = 'node',
            argv0 = 'node',
            script = '/x/cli.js',
            cwd = repo,
        },
    }
    world.status = {
        [L.AGENT] = {
            records = { { state = 'idle', app = 'pi', owner = { pid = 700 } } },
        },
    }
    install()

    eq(L.launch(child, L.argv({ '--reuse', '0' })), OK)

    eq(
        L.api_calls(child)[1].args.layout.block.options.command[2],
        'ITER_REX_TARGET=' .. L.AGENT
    )
end

T['no agent']['a reused Neovim gets no block to aim at'] = function()
    world.process[L.AGENT] = {
        foreground = { pid = 700, name = 'zsh', argv0 = '-zsh', cwd = repo },
    }
    world.remote[SOCKET_API].cwd = repo
    install()

    eq(L.launch(child, L.argv()), OK)

    eq(opened_in(), { SOCKET_API })
    eq(child.lua_get('_G.rex_opens[1].fields'), { module = L.MODULE })
end

return T
