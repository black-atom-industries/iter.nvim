--- The launcher iter's Rex module runs for `iter_review`, as
---
---   nvim --headless --clean -l <iter>/lua/iter/rex/launch.lua --block <id>
---     --session <id> [--placement tab|split|popup] [--reuse 0|1] [--base REF]
---     [--staged 0|1] [--path DIR] [--label NAME] [--width N] [--height N]
---     [--module-version N] [--tmpdir DIR]
---     [--user NAME] [--message TEXT]
---
--- It reviews the repository of `--path`, else of the block's foreground
--- program, and aims the review at that block when an agent runs there; a shell or an editor gets
--- a review without a target. For a tab or a split, a Neovim already open in
--- the session and repository takes the review when it answers `ok` (ADR 13);
--- a popup is a Neovim of its own. Otherwise a new Neovim opens in a tab, a
--- split or a popup, the way plannotator-tui's `place.rs` opens its review.
--- With `--message` it opens nothing: it keeps the commit message for the
--- review of the staged changes, in iter's store, where a review that is
--- open or hidden finds it too.
--- Every outside call goes through `iter.rex.cli`.

local M = {}

---@class IterRexLaunchResult
---@field code integer 0 when a review opened or a Neovim took it
---@field stdout string
---@field stderr string why nothing opened

---@class IterRexLaunchOptions
---@field block string
---@field session string
---@field placement 'tab'|'split'|'popup'
---@field reuse boolean
---@field width number the popup's width as a fraction of the window
---@field height number the popup's height as a fraction of the window
---@field base? string
---@field staged boolean only the staged changes
---@field path? string the folder to review in place of the block's
---@field message? string the commit message to keep, in place of opening a review
---@field label string the new pane's label, by which the module finds a popup
---@field module? string
---@field tmpdir? string
---@field user? string

local TERMINAL = 'com.superlogical.terminal'

-- How long a Neovim gets to answer; one that doesn't answer in time
-- doesn't count.
local PROBE_MS = 2000

-- The popup's size as fractions of the window, as in plannotator-tui.
local POPUP_SIZE = { width = 0.9, height = 0.85 }

local PLACEMENTS = { tab = true, split = true, popup = true }

local FLAGS = {
    ['--block'] = 'block',
    ['--session'] = 'session',
    ['--placement'] = 'placement',
    ['--reuse'] = 'reuse',
    ['--width'] = 'width',
    ['--height'] = 'height',
    ['--base'] = 'base',
    ['--staged'] = 'staged',
    ['--path'] = 'path',
    ['--label'] = 'label',
    ['--message'] = 'message',
    ['--module-version'] = 'module',
    ['--tmpdir'] = 'tmpdir',
    ['--user'] = 'user',
}

---@param value any
---@return string?
local function str(value)
    return type(value) == 'string' and value ~= '' and value or nil
end

---@param id string
---@return string
local function short_id(id)
    return #id > 6 and id:sub(-6) or id
end

---@param message string
---@return IterRexLaunchResult
local function fail(message)
    return { code = 1, stdout = '', stderr = 'iter: ' .. message .. '\n' }
end

---@param argv string[]
---@return IterRexLaunchOptions?
---@return string? error
local function parse(argv)
    local values = {}
    local i = 1

    while i <= #argv do
        local key = FLAGS[argv[i]]

        if key == nil then
            return nil, 'unknown argument ' .. argv[i]
        end

        if argv[i + 1] == nil then
            return nil, argv[i] .. ' needs a value'
        end

        values[key] = argv[i + 1]
        i = i + 2
    end

    if str(values.block) == nil then
        return nil, '--block is required'
    end

    local placement = str(values.placement) or 'tab'

    if not PLACEMENTS[placement] then
        return nil,
            'unknown placement ' .. placement .. ', use tab, split or popup'
    end

    if values.reuse ~= nil and values.reuse ~= '0' and values.reuse ~= '1' then
        return nil, '--reuse takes 0 or 1'
    end

    if
        values.staged ~= nil
        and values.staged ~= '0'
        and values.staged ~= '1'
    then
        return nil, '--staged takes 0 or 1'
    end

    if values.staged == '1' and values.base ~= nil then
        return nil, '--staged and --base exclude each other'
    end

    if values.message ~= nil and vim.trim(values.message) == '' then
        return nil, '--message takes a commit message'
    end

    if values.message ~= nil and values.staged ~= '1' then
        return nil, '--message needs --staged 1'
    end

    local path = str(values.path) and vim.fs.normalize(values.path) or nil

    if
        path ~= nil
        and not (vim.startswith(path, '/') and vim.fn.isdirectory(path) == 1)
    then
        return nil, '--path takes an absolute folder: ' .. values.path
    end

    local size = {}

    for name, default in pairs(POPUP_SIZE) do
        local value = values[name] == nil and default or tonumber(values[name])

        if value == nil or not (value > 0 and value <= 1) then
            return nil,
                string.format(
                    '%s takes a number above 0 and up to 1: %s',
                    name,
                    values[name]
                )
        end

        size[name] = value
    end

    -- The base goes into a new pane's command, which a login shell starts,
    -- so it holds only the characters of a ref.
    if values.base ~= nil and not values.base:match('^[%w%._/@{}%^~:+-]+$') then
        return nil, '--base takes a branch or another ref: ' .. values.base
    end

    return {
        block = values.block,
        -- A block's id names its session wherever Rex takes one.
        session = str(values.session) or values.block,
        placement = placement,
        reuse = values.reuse ~= '0' and placement ~= 'popup',
        width = size.width,
        height = size.height,
        base = str(values.base),
        staged = values.staged == '1',
        path = path,
        label = str(values.label) or 'iter',
        message = values.message,
        module = str(values.module),
        tmpdir = str(values.tmpdir) or str(vim.env.TMPDIR),
        user = str(values.user) or str(vim.env.USER),
    }
end

---@param result IterRexResult
---@return table?
local function decode(result)
    if result.code ~= 0 then
        return nil
    end

    local ok, value = pcall(
        vim.json.decode,
        result.stdout,
        { luanil = { object = true, array = true } }
    )

    return ok and type(value) == 'table' and value or nil
end

---@param result IterRexResult
---@return string
local function rex_error(result)
    local message = vim.trim(result.stderr):gsub('^Error: ', '')

    return message ~= '' and message or 'rex exited with ' .. result.code
end

--- The repository root of `dir`, as git reports it.
---@param dir string
---@return string?
---@return string? error
local function git_root(dir)
    local out = require('iter.git').run(
        { 'rev-parse', '--show-toplevel' },
        { cwd = dir, ignore_error = true }
    )

    if out.exit_code ~= 0 then
        return nil, vim.trim(out.stderr)
    end

    return vim.trim(out.output)
end

--- `rex` scoped to the session.
---@param opts IterRexLaunchOptions
---@param args string[]
---@param stdin? string
---@return IterRexResult
local function rex(opts, args, stdin)
    return require('iter.rex.cli').run(
        vim.list_extend(vim.list_extend({}, args), { '-s', opts.session }),
        stdin
    )
end

---@param opts IterRexLaunchOptions
---@param block string
---@return string[]
local function process_call(opts, block)
    return {
        'do',
        TERMINAL .. '.process',
        '-b',
        block,
        '--json',
        '-s',
        opts.session,
    }
end

--- A server API call, its arguments sent on stdin.
---@param opts IterRexLaunchOptions
---@param method string
---@param args table
---@return table?
---@return string? error
local function api(opts, method, args)
    local result =
        rex(opts, { 'api', 'call', method, '-' }, vim.json.encode(args))

    if result.code ~= 0 then
        return nil, rex_error(result)
    end

    return decode(result) or {}
end

--- Whether a `process` reply's foreground program is Neovim.
---@param fg table
---@return boolean
local function runs_nvim(fg)
    for _, key in ipairs({ 'name', 'argv0', 'invoked_path' }) do
        local name = str(fg[key])

        if name ~= nil and name:match('[^/]+$') == 'nvim' then
            return true
        end
    end

    return false
end

---@class IterRexOpenNeovim
---@field block string
---@field socket string
---@field here boolean in the agent's tab
---@field rank integer Rex's order of the block in the session

--- The Neovims in the session's blocks, other than `opts.block`, with a
--- socket to reach them by: the agent's tab first, then Rex's order.
---@param opts IterRexLaunchOptions
---@return IterRexOpenNeovim[]
local function neovims(opts)
    local cli = require('iter.rex.cli')
    local view = decode(rex(opts, { 'window', 'ls', '--json' }))

    if view == nil or opts.tmpdir == nil or opts.user == nil then
        return {}
    end

    local blocks = {}

    for _, window in ipairs(view.windows or {}) do
        local ids = {}

        for _, layer in ipairs(window.layers or {}) do
            for _, block in ipairs(layer.blocks or {}) do
                local id = str(block.block_id)
                local creator = str(block.creator_name)

                if id ~= nil and (creator == nil or creator == TERMINAL) then
                    table.insert(ids, id)
                end
            end
        end

        local here = vim.tbl_contains(ids, opts.block)

        for _, id in ipairs(ids) do
            if id ~= opts.block then
                table.insert(blocks, { block = id, here = here })
            end
        end
    end

    local replies = cli.run_all(vim.tbl_map(function(entry)
        return process_call(opts, entry.block)
    end, blocks))
    local found = {}

    for i, entry in ipairs(blocks) do
        local process = decode(replies[i])
        local fg = process and process.foreground

        if
            type(fg) == 'table'
            and type(fg.pid) == 'number'
            and runs_nvim(fg)
        then
            -- The socket belongs to the server process, `nvim --embed`, a
            -- child of the one in the foreground.
            local pids = vim.list_extend({ fg.pid }, cli.children(fg.pid))

            for _, pid in ipairs(pids) do
                local socket = cli.sockets(opts.tmpdir, opts.user, pid)[1]

                if socket ~= nil then
                    table.insert(found, {
                        block = entry.block,
                        socket = socket,
                        here = entry.here,
                        rank = i,
                    })
                    break
                end
            end
        end
    end

    table.sort(found, function(a, b)
        if a.here ~= b.here then
            return a.here
        end

        return a.rank < b.rank
    end)

    return found
end

--- The expression that asks a Neovim to open the review: `ok` or `busy`.
---@param fields table
---@return string
local function open_expr(fields)
    local json = vim.json.encode(fields):gsub("'", "''")

    return "luaeval('require[[iter.rex]].open(_A)', json_decode('"
        .. json
        .. "'))"
end

--- Hand the review to a Neovim open in the session and repository `root`:
--- the block that took it, nil when none did.
---@param opts IterRexLaunchOptions
---@param root string
---@param pid? integer the agent's process; nil when the block runs no agent
---@return string?
local function reuse(opts, root, pid)
    local cli = require('iter.rex.cli')
    local found = neovims(opts)

    if #found == 0 then
        return nil
    end

    local cwds = cli.remote_all(
        vim.v.progpath,
        vim.tbl_map(function(entry)
            return { socket = entry.socket, expr = 'getcwd()' }
        end, found),
        PROBE_MS
    )
    local fields = {
        block = pid ~= nil and opts.block or nil,
        pid = pid,
        module = opts.module,
        base = opts.base,
        staged = opts.staged or nil,
    }

    -- One at a time, so only one Neovim opens the review.
    for i, entry in ipairs(found) do
        local cwd = cwds[i].code == 0 and vim.trim(cwds[i].stdout) or ''

        if cwd ~= '' and git_root(cwd) == root then
            local answer = cli.remote_all(
                vim.v.progpath,
                { { socket = entry.socket, expr = open_expr(fields) } },
                PROBE_MS
            )[1]

            if answer.code == 0 and vim.trim(answer.stdout) == 'ok' then
                rex(opts, { 'focus', entry.block })

                return entry.block
            end
        end
    end

    return nil
end

--- The command of a new Neovim for the review, aimed at the block when
--- `pid`, the agent's process, is given.
---@param opts IterRexLaunchOptions
---@param pid? integer
---@return string[]
local function command(opts, pid)
    local argv = { '/usr/bin/env' }

    if pid ~= nil then
        table.insert(argv, 'ITER_REX_TARGET=' .. opts.block)
        table.insert(argv, 'ITER_REX_PID=' .. pid)
    end

    table.insert(argv, 'ITER_REX_OWNED=1')

    if opts.module ~= nil then
        table.insert(argv, 'ITER_REX_MODULE=' .. opts.module)
    end

    table.insert(argv, vim.v.progpath)

    if opts.base ~= nil then
        -- `:Iter` takes `|` as part of its arguments, so a ref runs nothing
        -- else.
        table.insert(argv, '+Iter review ' .. opts.base)
    else
        table.insert(
            argv,
            opts.staged and 'iter://review#staged' or 'iter://review'
        )
    end

    return argv
end

--- Open a new Neovim for the review beside, over or apart from the block.
--- The command runs through the login shell's environment, Rex's default:
--- `shell = 'none'` would start Neovim with Rex's bare PATH, under a
--- process Rex reports as `login`, so reuse would never find it. The pane
--- closes when Neovim exits.
---@param opts IterRexLaunchOptions
---@param cwd string
---@param root string
---@param pid? integer the agent's process; nil when the block runs no agent
---@return IterRexLaunchResult
local function open_pane(opts, cwd, root, pid)
    local layout = {
        block = {
            flavor = TERMINAL .. '.shell',
            label = opts.label,
            options = { command = command(opts, pid), cwd = cwd },
        },
    }

    if opts.placement == 'split' then
        local _, err = api(opts, 'session.new_split', {
            anchor_id = opts.block,
            direction = 'horizontal',
            side = 'after',
            focus = true,
            layout = layout,
        })

        return err and fail(err) or { code = 0, stdout = '', stderr = '' }
    end

    if opts.placement == 'popup' then
        local described, err =
            api(opts, 'session.describe_block', { block_id = opts.block })
        local window = described
            and type(described.block) == 'table'
            and str(described.block.window_id)

        if not window then
            return fail(err or (short_id(opts.block) .. ' is in no window'))
        end

        local opened, open_err = api(opts, 'session.new_layer', {
            window_id = window,
            -- Centred: `[x, y, w, h]`, as fractions of the window.
            bounds = {
                (1 - opts.width) / 2,
                (1 - opts.height) / 2,
                opts.width,
                opts.height,
            },
            focus = true,
            layout = layout,
        })

        if opened == nil then
            return fail(open_err or 'Rex opened no popup')
        end

        return { code = 0, stdout = '', stderr = '' }
    end

    -- A tab opens behind, then its block takes the focus, as plannotator-tui
    -- does: Rex for Mac kept showing the old tab otherwise.
    local opened, err = api(opts, 'session.new_window', {
        window_label = 'iter · ' .. vim.fs.basename(root),
        focus = false,
        layout = layout,
    })

    if opened == nil then
        return fail(err or 'Rex opened no tab')
    end

    local first = type(opened.block_ids) == 'table' and str(opened.block_ids[1])

    if first then
        api(opts, 'session.focus_block', { block_id = first })
    end

    return { code = 0, stdout = '', stderr = '' }
end

--- Open a review for the agent in `--block`, from the launcher's arguments.
--- Prints nothing and never exits; the script wrapper at the end does.
---@param argv string[]
---@return IterRexLaunchResult
function M.run(argv)
    vim.validate('argv', argv, 'table')

    -- An outdated module can pass arguments this launcher no longer takes.
    local at = vim.fn.index(argv, '--module-version')
    local sent = at >= 0 and argv[at + 2] or nil
    local current = tostring(require('iter.rex.install').version())

    if sent ~= nil and sent ~= current then
        return fail(
            'the Rex module is outdated (version '
                .. sent
                .. ', iter writes '
                .. current
                .. '): run :Iter rex install, then rex config reload'
        )
    end

    local opts, err = parse(argv)

    if opts == nil then
        return fail(err or 'bad arguments')
    end

    local replies = require('iter.rex.cli').run_all({
        process_call(opts, opts.block),
        {
            'do',
            TERMINAL .. '.program_status',
            '-b',
            opts.block,
            '--json',
            '-s',
            opts.session,
        },
    })
    local process = decode(replies[1])
    local fg = process and process.foreground

    if type(fg) ~= 'table' or type(fg.pid) ~= 'number' then
        return fail('no program runs in ' .. short_id(opts.block))
    end

    local cwd = opts.path or str(fg.cwd)

    if cwd == nil then
        return fail('Rex reports no folder for ' .. short_id(opts.block))
    end

    local root, root_err = git_root(cwd)

    if root == nil then
        return fail(
            cwd
                .. ' is not in a git repository'
                .. (root_err ~= '' and ' (' .. root_err .. ')' or '')
        )
    end

    if opts.message ~= nil then
        local _, store_err =
            require('iter.store').set_message(root, opts.message, opts.block)

        return store_err ~= nil
                and fail('cannot keep the commit message: ' .. store_err)
            or { code = 0, stdout = '', stderr = '' }
    end

    -- A pane that runs no agent, such as a shell, gets a review without a
    -- target, where `H` offers the picker.
    local agent = require('iter.rex').agent_in(process, decode(replies[2]))
    local pid = agent ~= nil and fg.pid or nil

    if opts.reuse and reuse(opts, root, pid) ~= nil then
        return { code = 0, stdout = '', stderr = '' }
    end

    return open_pane(opts, cwd, root, pid)
end

-- Run as a script by `nvim -l`: under `--clean` iter isn't on the
-- runtimepath, so its root, three folders above this file, goes first.
local source = debug.getinfo(1, 'S').source:sub(2)
local script = _G.arg ~= nil and _G.arg[0] or nil

if
    script ~= nil
    and vim.fn.fnamemodify(script, ':p') == vim.fn.fnamemodify(source, ':p')
then
    local root = vim.fn.fnamemodify(source, ':p:h:h:h:h')

    vim.opt.runtimepath:prepend(root)

    local result = M.run(vim.list_slice(_G.arg, 1))

    io.stdout:write(result.stdout)
    io.stderr:write(result.stderr)
    os.exit(result.code)
end

return M
