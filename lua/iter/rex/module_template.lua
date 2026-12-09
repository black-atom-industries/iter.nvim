-- iter.nvim's Rex module. The action `iter_review` reviews the changes in the
-- repository of the pane it runs from, in Neovim, aimed at that pane: `H` in
-- the review hands the feedback or the approval back to the agent there.
--
-- Written by `:Iter rex install`; run that again after updating iter.nvim.
-- Load it from your Rex init.lua, bind a key, then run `rex config reload`:
--
--   require('iter.review').setup({ placement = 'popup', toggle = true })
--   rex.bind('cmd+r', 'iter_review')
--
-- Options, for setup and for each key or `rex do` call:
--   placement = 'tab' | 'split' | 'popup'
--                      where a new Neovim opens; default 'tab'
--   reuse = true | false
--                      review in a Neovim already open in the pane's session
--                      and repository when one takes it; default true
--   toggle = true | false
--                      with popups, the key hides the focused review popup
--                      and brings it back over its pane, its review opened
--                      again for the pane; default false
-- For each key or `rex do` call only:
--   base = 'main'      what the review compares with
--
--   rex.bind('cmd+shift+r', 'iter_review', { placement = 'split', reuse = false })
--
-- An agent asks for a review from its own shell, for its own pane:
--
--   rex do iter_review -b "$REX_BLOCK"

---@diagnostic disable-next-line: undefined-global
local rex = rex

local M = {}

-- Goes up whenever this file changes, so iter can tell an outdated module.
M.version = 2

-- Rex runs actions with a bare environment, so `:Iter rex install` fills in
-- absolute paths, the temp folder and the user name.
M.nvim = '@NVIM@'
M.rex_bin_dir = '@REX_BIN_DIR@'
M.iter = '@ITER@'
M.tmpdir = '@TMPDIR@'
M.user = '@USER@'

M.defaults = { placement = 'tab', reuse = true, toggle = false }

-- The review popups toggle opened, by the pane they review: each popup's
-- floating layer id, as the launcher printed it.
M.popups = {}

local function launch(ctx, options)
    if ctx.block_id == nil then
        error('iter: no pane to review', 0)
    end

    local argv = {
        M.nvim,
        '--headless',
        '--clean',
        '-l',
        M.iter .. '/lua/iter/rex/launch.lua',
        '--block',
        ctx.block_id,
        '--session',
        ctx.session_id or ctx.block_id,
        '--placement',
        options.placement,
        '--reuse',
        options.reuse and '1' or '0',
        '--module-version',
        tostring(M.version),
        '--tmpdir',
        M.tmpdir,
        '--user',
        M.user,
    }

    if options.base ~= nil then
        argv[#argv + 1] = '--base'
        argv[#argv + 1] = options.base
    end

    if options.layer ~= nil then
        argv[#argv + 1] = '--layer'
        argv[#argv + 1] = options.layer
    end

    local r, err =
        rex.exec(argv, { timeout = 20, env = { REX_BIN_DIR = M.rex_bin_dir } })

    if r == nil then
        error('iter: cannot run ' .. M.nvim .. ': ' .. tostring(err), 0)
    end

    if not r.ok then
        local message = (r.stderr or ''):gsub('^%s+', ''):gsub('%s+$', '')

        if message == '' then
            message = 'iter: the launcher exited with ' .. tostring(r.code)
        end

        error(message, 0)
    end

    return (r.stdout or ''):match('^(layer:%S+)%s*$')
end

-- The floating layers of a session view, by id.
local function floating(view)
    local layers = {}

    for _, window in ipairs(view.windows or {}) do
        for _, layer in ipairs(window.layers or {}) do
            if layer.kind == 'floating' then
                layers[layer.layer_id] = layer
            end
        end
    end

    return layers
end

local function holds(layer, block)
    for _, b in ipairs(layer and layer.blocks or {}) do
        if b.block_id == block then
            return true
        end
    end

    return false
end

local function set_state(layer, state, focus)
    local ok, result, err = pcall(
        rex.session.set_layer_state,
        { layer_id = layer, state = state, focus = focus }
    )

    if not ok then
        return false, tostring(result)
    end

    if result == nil then
        return false, tostring(err)
    end

    return true
end

-- Before a launch: hide the remembered popup that has focus, or bring back,
-- with focus, the one opened over the focused pane. True when it hid one;
-- else false, and the layer it brought back, whose Neovim the launch then
-- asks first, so its review opens again aimed at the pane. A placement
-- other than a popup brings nothing back.
function M.toggle(ctx, placement)
    local view = rex.session.view({})

    if view == nil then
        return false
    end

    local layers = floating(view)

    for block, layer in pairs(M.popups) do
        if layers[layer] == nil then
            M.popups[block] = nil
        end
    end

    for _, layer in pairs(M.popups) do
        if holds(layers[layer], ctx.block_id) then
            local ok, message = set_state(layer, 'minimized')

            if not ok then
                error('iter: cannot hide the review: ' .. message, 0)
            end

            return true
        end
    end

    if placement ~= 'popup' then
        return false
    end

    local layer = M.popups[ctx.block_id]

    if layer ~= nil and set_state(layer, 'normal', true) then
        return false, layer
    end

    return false
end

-- Run the action: a key's or call's `args` win over setup's `opts`, which win
-- over the defaults.
function M.run(opts, ctx, args)
    args = args or {}

    local function option(name)
        if args[name] ~= nil then
            return args[name]
        end

        if opts[name] ~= nil then
            return opts[name]
        end

        return M.defaults[name]
    end

    local options = {
        placement = option('placement'),
        reuse = option('reuse'),
        toggle = option('toggle'),
        base = args.base,
    }

    if not options.toggle or ctx.block_id == nil then
        launch(ctx, options)
        return
    end

    local hidden, back = M.toggle(ctx, options.placement)

    if hidden then
        return
    end

    options.layer = back

    local layer = launch(ctx, options)

    if layer ~= nil then
        M.popups[ctx.block_id] = layer
    end
end

function M.setup(opts)
    opts = opts or {}

    rex.action({
        name = 'iter_review',
        title = 'iter: Review Changes',
        description = "Review the changes in the pane's repository in Neovim, "
            .. 'and hand the review back to the agent in the pane.',
        category = 'iter',
        keywords = 'iter neovim review feedback approve agent',
        args = {
            placement = 'string?',
            reuse = 'boolean?',
            toggle = 'boolean?',
            base = 'string?',
        },
        run = function(ctx, args)
            M.run(opts, ctx, args)
        end,
    })
end

return M
