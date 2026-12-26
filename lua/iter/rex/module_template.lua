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
--                      for a tab or a split, review in a Neovim already open
--                      in the pane's session and repository when one takes
--                      it; default true
--   toggle = true | false
--                      with popups, like any toggled popup: the key hides the
--                      tab's review popup when it has focus, else brings it
--                      back; default false
--   width, height = 0.9, 0.85
--                      the size of a new popup, as fractions of the window
-- For each key or `rex do` call only:
--   base = 'main'      what the review compares with
--   staged = true      only the staged changes; not together with base
--   message = 'fix: …'  the commit message to approve with the staged changes,
--                      shown above the diff, where the user can edit it;
--                      implies staged
--   path = '/a/repo'   the folder to review in place of the pane's; the hand
--                      back still goes to the pane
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
M.version = 7

-- Rex runs actions with a bare environment, so `:Iter rex install` fills in
-- absolute paths, the temp folder, the user name and where iter's store is.
M.nvim = '@NVIM@'
M.rex_bin_dir = '@REX_BIN_DIR@'
M.iter = '@ITER@'
M.tmpdir = '@TMPDIR@'
M.user = '@USER@'
M.data_home = '@DATA_HOME@'
M.appname = '@APPNAME@'

M.defaults = { placement = 'tab', reuse = true, toggle = false }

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

    for _, name in ipairs({
        'width',
        'height',
        'base',
        'path',
        'label',
        'message',
    }) do
        if options[name] ~= nil then
            argv[#argv + 1] = '--' .. name
            argv[#argv + 1] = tostring(options[name])
        end
    end

    if options.staged then
        argv[#argv + 1] = '--staged'
        argv[#argv + 1] = '1'
    end

    local r, err = rex.exec(argv, {
        timeout = 20,
        env = {
            REX_BIN_DIR = M.rex_bin_dir,
            XDG_DATA_HOME = M.data_home,
            NVIM_APPNAME = M.appname,
        },
    })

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
end

-- The label of a review's pane, by which toggle finds the popup again: one
-- for each folder a call names and for its staged changes.
local function label(options)
    local parts = { 'iter' }

    if options.path ~= nil then
        local path = options.path:gsub('/+$', '')
        parts[#parts + 1] = path:match('[^/]+/[^/]+$') or path
    end

    if options.staged then
        parts[#parts + 1] = 'staged'
    end

    return table.concat(parts, ' · ')
end

-- The review popup `block` runs in, else the one labelled `name` in its tab:
-- its layer and its block.
local function tab_popup(view, block, name)
    for _, window in ipairs(view.windows or {}) do
        local popup, here

        for _, layer in ipairs(window.layers or {}) do
            for _, b in ipairs(layer.blocks or {}) do
                here = here or b.block_id == block

                if layer.kind == 'floating' then
                    local found = { layer = layer.layer_id, block = b.block_id }
                    local text = b.label or ''

                    if
                        b.block_id == block
                        and (
                            text == 'iter'
                            or text:find('iter · ', 1, true) == 1
                        )
                    then
                        return found
                    elseif text == name then
                        popup = found
                    end
                end
            end
        end

        if here then
            return popup
        end
    end
end

local function set_state(layer, state, focus)
    local ok, result, err = pcall(
        rex.session.set_layer_state,
        { layer_id = layer, state = state, focus = focus }
    )

    if not ok then
        error(
            'iter: cannot ' .. state .. ' the review: ' .. tostring(result),
            0
        )
    end

    if result == nil then
        error('iter: cannot ' .. state .. ' the review: ' .. tostring(err), 0)
    end
end

-- As a toggled popup: hide the tab's review popup when the key ran in it,
-- else bring the one labelled `name` back with focus. False when the tab has
-- none.
function M.toggle(ctx, name)
    local view = rex.session.view({})
    local popup = view and tab_popup(view, ctx.block_id, name)

    if popup == nil then
        return false
    end

    if popup.block == ctx.block_id then
        set_state(popup.layer, 'minimized')
    else
        set_state(popup.layer, 'normal', true)
    end

    return true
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
        width = option('width'),
        height = option('height'),
        base = args.base,
        staged = args.staged or args.message ~= nil,
        path = args.path,
    }
    local name = label(options)

    if name ~= 'iter' then
        options.label = name
    end

    -- Kept first, by a call of its own, so a popup that comes back shows it.
    if args.message ~= nil then
        options.message = args.message
        launch(ctx, options)
        options.message = nil
    end

    if
        options.toggle
        and options.placement == 'popup'
        and ctx.block_id ~= nil
        and M.toggle(ctx, name)
    then
        return
    end

    launch(ctx, options)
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
            width = 'number?',
            height = 'number?',
            base = 'string?',
            staged = 'boolean?',
            message = 'string?',
            path = 'string?',
        },
        run = function(ctx, args)
            M.run(opts, ctx, args)
        end,
    })
end

return M
