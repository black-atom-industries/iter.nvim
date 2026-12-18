-- The error cases pass wrongly typed options on purpose.
---@diagnostic disable: assign-type-mismatch, param-type-mismatch

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality
local expect_error = MiniTest.expect.error

local config = require('iter.config')
local keymap = require('iter.keymap')

local T = new_set()

T['resolve()'] = new_set()

T['resolve()']['returns the defaults without options'] = function()
    local resolved = config.resolve()

    eq(resolved.options.status, { style = 'sidebar' })
    eq(resolved.options.drawer, {
        height = 0.3,
        zindex = 40,
        breakpoint = 80,
        commits = 3,
    })
    eq(resolved.options.diff, {
        expand_step = 20,
        syntax_max_lines = 20000,
        word_diff = true,
        layout = 'unified',
        split_breakpoint = 120,
        wrap = false,
        args = {},
    })
    eq(resolved.options.export, {
        intro = 'Check each one against the code before you act on it. Fix the ones that hold, '
            .. 'and answer questions or notes you disagree with before changing code for them.',
        approval = 'No changes requested. The approval covers the whole change.',
        clear = 'ask',
    })
    eq(
        resolved.options.annotate,
        { side = 'right', width = 40, review_breakpoint = 160 }
    )
    eq(resolved.options.refresh.poll_ms, 2000)
    eq(resolved.options.confirm.discard, true)
    eq(resolved.options.icons, { annotation = '󰆉' })
    eq(resolved.debug, false)
    eq(resolved.keys.drawer.stage, { 's' })
    eq(resolved.keys.drawer.toggle_stage, { '<Space>' })
    eq(resolved.keys.tree.toggle_stage, { '<Space>' })
    eq(resolved.keys.diff.toggle_stage, { '<Space>' })
    eq(resolved.keys.drawer.collapse, { 'h' })
    eq(resolved.keys.drawer.expand, { 'l' })
    eq(resolved.keys.diff.next_hunk, { ']c' })
    eq(resolved.keys.diff.yank, { 'y' })
    eq(resolved.keys.diff.yank_all, { 'Y' })
    eq(resolved.keys.diff.delete, { 'd' })
    eq(resolved.options.review, {
        tree_width = 'auto',
        tree_min_width = 34,
        tree_max_width = 60,
        tree_counts = true,
    })
    eq(resolved.keys.tree.yank, { 'y' })
    eq(resolved.keys.tree.yank_all, { 'Y' })
    eq(resolved.keys.tree.hand_back, { 'H' })
    eq(resolved.keys.diff.hand_back, {})
    eq(resolved.keys.drawer.hand_back, nil)
    eq(resolved.keys.tree.collapse, { 'h' })
    eq(resolved.keys.tree.expand, { 'l' })

    for _, view in ipairs({ 'drawer', 'tree', 'commits' }) do
        eq(resolved.keys[view].toggle_fold, { 'zo' })
        eq(resolved.keys[view].collapse_all, { 'zm' })
        eq(resolved.keys[view].expand_all, { 'zr' })
    end

    eq(resolved.keys.tree.goto_file, { 'gf' })
    eq(resolved.keys.tree.staged, { 'gs' })
    eq(resolved.keys.drawer.staged, nil)
    eq(resolved.keys.tree.edit, nil)
    eq(resolved.keys.tree.column_left, nil)
    eq(resolved.keys.annotate, {
        jump = { '<CR>' },
        yank = { 'y' },
        yank_all = { 'Y' },
        hand_back = { 'H' },
        delete = { 'd' },
        edit = { 'e' },
        focus_drawer = { '<C-j>' },
        close = { 'q' },
        help = { '?' },
    })
    eq(resolved.keys.help.close, { 'q', '?', '<Esc>' })
end

T['resolve()']['merges partial options with the defaults'] = function()
    local resolved = config.resolve({
        drawer = { height = 0.5 },
        confirm = { discard = false },
        debug = true,
    })

    eq(resolved.options.drawer, {
        height = 0.5,
        zindex = 40,
        breakpoint = 80,
        commits = 3,
    })
    eq(resolved.options.confirm.discard, false)
    eq(resolved.debug, true)
end

T['resolve()']['accepts the allowed diff.args'] = function()
    local args = {
        '--diff-algorithm=patience',
        '--diff-algorithm=myers',
        '--patience',
        '--histogram',
        '--minimal',
        '--indent-heuristic',
        '--no-indent-heuristic',
        '--inter-hunk-context=0',
        '--inter-hunk-context=8',
        '-U1',
        '-U12',
        '--unified=5',
    }

    eq(config.resolve({ diff = { args = args } }).options.diff.args, args)
    eq(config.resolve({ diff = { args = {} } }).options.diff.args, {})
end

T['resolve()']['remaps a key to a string or a list'] = function()
    local resolved = config.resolve({
        keys = { drawer = { stage = 'S', unstage = { 'U', 'gu' } } },
    })

    eq(resolved.keys.drawer.stage, { 'S' })
    eq(resolved.keys.drawer.unstage, { 'U', 'gu' })
    eq(resolved.keys.drawer.discard, { 'd' })
end

T['resolve()']['replaces a default key list as a whole'] = function()
    local resolved = config.resolve({ keys = { help = { close = { 'x' } } } })

    eq(resolved.keys.help.close, { 'x' })
end

T['resolve()']['disables a key with false'] = function()
    local resolved = config.resolve({ keys = { drawer = { discard = false } } })

    eq(resolved.keys.drawer.discard, {})
    eq(resolved.keys.drawer.stage, { 's' })
end

T['resolve()']['does not mutate the defaults'] = function()
    config.resolve({ keys = { drawer = { stage = 'S' } } })

    eq(config.resolve().keys.drawer.stage, { 's' })
end

T['setup()'] = new_set()

T['setup()']['reaches a view that holds the config from before'] = function()
    local iter = require('iter')
    local held = iter.config

    iter.setup({ export = { clear = 'always' } })
    eq(held.options.export.clear, 'always')

    iter.setup({})
    eq(held.options.export.clear, 'ask')
end

T['resolve() errors'] = new_set()

T['resolve() errors']['on options that are not a table'] = function()
    expect_error(function()
        config.resolve('nope')
    end, 'opts: expected table')
end

T['resolve() errors']['on an unknown option'] = function()
    expect_error(function()
        config.resolve({ float = { height = 0.5 } })
    end, 'opts%.float is not an option')

    expect_error(function()
        config.resolve({ drawer = { width = 10 } })
    end, 'opts%.drawer%.width is not an option')
end

T['resolve() errors']['on a wrong option type'] = function()
    expect_error(function()
        config.resolve({ drawer = { height = 'tall' } })
    end, 'opts%.drawer%.height: expected number')

    expect_error(function()
        config.resolve({ drawer = { zindex = 1.5 } })
    end, 'opts%.drawer%.zindex: expected integer')

    expect_error(function()
        config.resolve({ diff = { word_diff = 'yes' } })
    end, 'opts%.diff%.word_diff: expected boolean')

    expect_error(function()
        config.resolve({ export = { intro = 1 } })
    end, 'opts%.export%.intro: expected string')

    expect_error(function()
        config.resolve({ icons = { annotation = 1 } })
    end, 'opts%.icons%.annotation: expected string')

    expect_error(function()
        config.resolve({ drawer = 1 })
    end, 'opts%.drawer: expected table')
end

T['resolve() errors']['on a diff layout other than unified, split or auto'] = function()
    expect_error(function()
        config.resolve({ diff = { layout = 'stacked' } })
    end, "opts%.diff%.layout must be 'unified', 'split' or 'auto'")
end

T['resolve() errors']['on an export clear other than ask, always or never'] = function()
    expect_error(function()
        config.resolve({ export = { clear = 'sometimes' } })
    end, "opts%.export%.clear must be 'ask', 'always' or 'never'")
end

T['resolve() errors']['on an annotate side other than left or right'] = function()
    expect_error(function()
        config.resolve({ annotate = { side = 'top' } })
    end, "opts%.annotate%.side must be 'left' or 'right'")
end

T['resolve() errors']['on a negative or fractional annotate.review_breakpoint'] = function()
    expect_error(function()
        config.resolve({ annotate = { review_breakpoint = -1 } })
    end, 'opts%.annotate%.review_breakpoint must be 0 or more')

    expect_error(function()
        config.resolve({ annotate = { review_breakpoint = 160.5 } })
    end, 'opts%.annotate%.review_breakpoint: expected integer')
end

T['resolve() errors']['on a negative or fractional panel padding'] = function()
    for _, name in ipairs({ 'padding_left', 'padding_right' }) do
        expect_error(function()
            config.resolve({ panel = { [name] = -1 } })
        end, 'opts%.panel%.' .. name .. ' must be 0 or more')

        expect_error(function()
            config.resolve({ panel = { [name] = 1.5 } })
        end, 'opts%.panel%.' .. name .. ': expected integer')
    end
end

T['resolve()']['pads the panel by 1 cell left and 2 right, and takes 0 or more'] = function()
    eq(
        config.resolve({}).options.panel,
        { padding_left = 1, padding_right = 2 }
    )
    eq(
        config.resolve({ panel = { padding_left = 0, padding_right = 4 } }).options.panel,
        { padding_left = 0, padding_right = 4 }
    )
end

T['resolve()']['takes either status style'] = function()
    eq(
        config.resolve({ status = { style = 'sidebar' } }).options.status.style,
        'sidebar'
    )
    eq(
        config.resolve({ status = { style = 'drawer' } }).options.status.style,
        'drawer'
    )
end

T['resolve() errors']['on an unknown status.style'] = function()
    expect_error(function()
        config.resolve({ status = { style = 'float' } })
    end, "opts%.status%.style must be 'sidebar' or 'drawer'")
    expect_error(function()
        config.resolve({ status = { style = 1 } })
    end, 'opts%.status%.style: expected string')
end

T['resolve() errors']['on a review.tree_width below 10 or fractional'] = function()
    expect_error(function()
        config.resolve({ review = { tree_width = 9 } })
    end, 'opts%.review%.tree_width must be 10 or more')

    expect_error(function()
        config.resolve({ review = { tree_width = 30.5 } })
    end, "opts%.review%.tree_width: expected integer or 'auto'")

    expect_error(function()
        config.resolve({ review = { tree_width = 'wide' } })
    end, "opts%.review%.tree_width: expected integer or 'auto'")
end

T['resolve() errors']['on a review.tree_min_width below 10'] = function()
    expect_error(function()
        config.resolve({ review = { tree_min_width = 9 } })
    end, 'opts%.review%.tree_min_width must be 10 or more')
end

T['resolve() errors']['on a review.tree_max_width below 10'] = function()
    expect_error(function()
        config.resolve({ review = { tree_max_width = 9 } })
    end, 'opts%.review%.tree_max_width must be 10 or more')
end

T['resolve() errors']['on a review.tree_counts that is no boolean'] = function()
    expect_error(function()
        config.resolve({ review = { tree_counts = 'yes' } })
    end, 'opts%.review%.tree_counts')
end

T['resolve()']['takes a fixed review.tree_width'] = function()
    local resolved = config.resolve({ review = { tree_width = 40 } })

    eq(resolved.options.review.tree_width, 40)
end

T['resolve() errors']['on drawer.wide_breakpoint, which is not an option'] = function()
    expect_error(function()
        config.resolve({ drawer = { wide_breakpoint = 160 } })
    end, 'opts%.drawer%.wide_breakpoint is not an option')
end

T['resolve() errors']['on the keys view review_drawer, which is not a view'] = function()
    expect_error(function()
        config.resolve({ keys = { review_drawer = { open = 'o' } } })
    end, 'opts%.keys%.review_drawer is not a view')
end

T['resolve() errors']['on an annotate width below 10 or fractional'] = function()
    expect_error(function()
        config.resolve({ annotate = { width = 9 } })
    end, 'opts%.annotate%.width must be 10 or more')

    expect_error(function()
        config.resolve({ annotate = { width = 20.5 } })
    end, 'opts%.annotate%.width: expected integer')
end

T['resolve()']['accepts an annotate side, width and keys'] = function()
    local resolved = config.resolve({
        annotate = { side = 'left', width = 30 },
        keys = { annotate = { delete = 'x', help = false } },
    })

    eq(
        resolved.options.annotate,
        { side = 'left', width = 30, review_breakpoint = 160 }
    )
    eq(resolved.keys.annotate.delete, { 'x' })
    eq(resolved.keys.annotate.help, {})
end

T['resolve() errors']['on a drawer height outside (0, 1]'] = function()
    expect_error(function()
        config.resolve({ drawer = { height = 0 } })
    end, 'opts%.drawer%.height must be a number between 0 and 1')

    expect_error(function()
        config.resolve({ drawer = { height = 1.5 } })
    end, 'opts%.drawer%.height must be a number between 0 and 1')
end

T['resolve() errors']['on a negative or fractional commit count'] = function()
    expect_error(function()
        config.resolve({ drawer = { commits = -1 } })
    end, 'opts%.drawer%.commits must be 0 or more')

    expect_error(function()
        config.resolve({ drawer = { commits = 1.5 } })
    end, 'opts%.drawer%.commits: expected integer')
end

T['resolve() errors']['on diff.args that break git apply'] = function()
    local rejected = {
        '-w',
        '--ignore-all-space',
        '--ignore-space-change',
        '--word-diff',
        '--color',
        '--color-words',
        '--no-prefix',
        '--src-prefix=x/',
        '-R',
        '--text',
        '-U0',
        '--unified=0',
        '-U',
        '-U-1',
        '-U 3',
        '--diff-algorithm=bogus',
        '--inter-hunk-context=-1',
        '--stat',
        '',
    }

    for _, arg in ipairs(rejected) do
        expect_error(
            function()
                config.resolve({ diff = { args = { '--histogram', arg } } })
            end,
            'opts%.diff%.args%[2%] = .- is not allowed %(use: %-%-diff%-algorithm'
        )
    end

    expect_error(function()
        config.resolve({ diff = { args = { 5 } } })
    end, 'opts%.diff%.args%[1%] = 5 is not allowed')

    expect_error(function()
        config.resolve({ diff = { args = '-U3' } })
    end, 'opts%.diff%.args: expected table')

    expect_error(function()
        config.resolve({ diff = { args = { a = '-U3' } } })
    end, 'opts%.diff%.args must be a list of strings')
end

T['resolve() errors']['on an unknown view'] = function()
    expect_error(function()
        config.resolve({ keys = { status = { stage = 'S' } } })
    end, 'opts%.keys%.status is not a view')
end

T['resolve() errors']['on an unknown action'] = function()
    expect_error(function()
        config.resolve({ keys = { drawer = { commit = 'c' } } })
    end, 'opts%.keys%.drawer%.commit is not an action of drawer')
end

T['resolve() errors']['on an invalid key value'] = function()
    local message = 'opts%.keys%.drawer%.stage must be a key, a list of keys,'
        .. ' or false'

    for _, value in ipairs({ true, '', {}, { 's', 1 }, 3 }) do
        expect_error(function()
            config.resolve({ keys = { drawer = { stage = value } } })
        end, message)
    end
end

T['resolve() errors']['on keys that are not tables'] = function()
    expect_error(function()
        config.resolve({ keys = 'x' })
    end, 'opts%.keys: expected table')

    expect_error(function()
        config.resolve({ keys = { drawer = 'x' } })
    end, 'opts%.keys%.drawer: expected table')
end

T['keymap'] = new_set({
    hooks = {
        pre_case = function()
            _G.buf = vim.api.nvim_create_buf(false, true)
        end,
        post_case = function()
            vim.api.nvim_buf_delete(_G.buf, { force = true })
            _G.buf = nil
        end,
    },
})

---@param buf integer
---@param lhs string
---@return table
local function buf_map(buf, lhs)
    for _, map in ipairs(vim.api.nvim_buf_get_keymap(buf, 'n')) do
        if map.lhs == lhs then
            return map
        end
    end

    return {}
end

T['keymap']['attach() binds the resolved keys of handled actions'] = function()
    local keys = config.resolve({
        keys = { drawer = { stage = { 'S', 'gs' }, discard = false } },
    }).keys.drawer
    local calls = {}

    keymap.attach(_G.buf, 'drawer', keys, {
        stage = function()
            table.insert(calls, 'stage')
        end,
        discard = function()
            table.insert(calls, 'discard')
        end,
    })

    eq(buf_map(_G.buf, 'S').desc, 'Stage or unstage the file')
    eq(buf_map(_G.buf, 'gs').desc, 'Stage or unstage the file')
    eq(buf_map(_G.buf, 's'), {})
    eq(buf_map(_G.buf, 'd'), {})
    eq(buf_map(_G.buf, 'u'), {})

    buf_map(_G.buf, 'S').callback()
    eq(calls, { 'stage' })
end

T['keymap']['list() returns handled, bound actions in order'] = function()
    local keys = config.resolve({
        keys = { drawer = { stage = 'S', discard = false } },
    }).keys.drawer
    local noop = function() end

    eq(
        keymap.list(
            'drawer',
            keys,
            { close = noop, discard = noop, stage = noop }
        ),
        {
            {
                action = 'stage',
                lhs = { 'S' },
                desc = 'Stage or unstage the file',
                modes = { 'n' },
            },
            {
                action = 'close',
                lhs = { 'q' },
                desc = 'Close',
                modes = { 'n' },
            },
        }
    )
end

T['keymap']['list() offers goto_file in the tree after open'] = function()
    local keys = config.resolve().keys.tree
    local noop = function() end

    eq(keymap.list('tree', keys, { goto_file = noop, open = noop }), {
        {
            action = 'open',
            lhs = { '<CR>' },
            desc = 'Open the diff, or open or close the directory',
            modes = { 'n' },
        },
        {
            action = 'goto_file',
            lhs = { 'gf' },
            desc = 'Go to the first change in the file',
            modes = { 'n' },
        },
    })
end

T['keymap']['list() offers staged in the tree after counts'] = function()
    local keys = config.resolve().keys.tree
    local noop = function() end

    eq(keymap.list('tree', keys, { staged = noop, counts = noop }), {
        {
            action = 'counts',
            lhs = { 'gc' },
            desc = 'Toggle the line counts in the tree',
            modes = { 'n' },
        },
        {
            action = 'staged',
            lhs = { 'gs' },
            desc = 'Toggle all working changes or only the staged ones',
            modes = { 'n' },
        },
    })
end

T['keymap']['attach() maps a multi-mode action in each mode'] = function()
    local keys = config.resolve().keys.annotation

    keymap.attach(_G.buf, 'annotation', keys, { save = function() end })

    for _, mode in ipairs({ 'n', 'i' }) do
        local descs = vim.tbl_map(function(map)
            return map.desc
        end, vim.api.nvim_buf_get_keymap(_G.buf, mode))

        eq(descs, { 'Save the annotation and close the float' })
    end

    eq(vim.api.nvim_buf_get_keymap(_G.buf, 'x'), {})
end

T['keymap']['describes every default action'] = function()
    local keys = config.resolve().keys

    for view, actions in pairs(keys) do
        local handlers, mapped = {}, {}

        -- list() leaves out an action without a key.
        for action, lhs in pairs(actions) do
            handlers[action] = function() end
            mapped[action] = #lhs > 0 and lhs or { 'x' }
        end

        eq(#keymap.list(view, mapped, handlers), vim.tbl_count(actions))
    end
end

T['keymap']['actions() match the configurable keys of every view'] = function()
    local defaults = require('iter.config.defaults')

    for view, keys in pairs(defaults.keys) do
        local expected = vim.tbl_keys(keys)
        local actual = keymap.actions(view)
        table.sort(expected)
        table.sort(actual)
        eq({ view, actual }, { view, expected })
    end

    local views = vim.tbl_keys(defaults.keys)
    table.sort(views)
    eq(views, {
        'annotate',
        'annotation',
        'commits',
        'diff',
        'drawer',
        'help',
        'picker',
        'tree',
    })
end

T['health'] = new_set()

--- The reports `:checkhealth iter` gives, each as its level and message.
---@return string[]
local function health_reports()
    local health = vim.health
    local reports = {}
    local function report(level)
        return function(msg)
            table.insert(reports, level .. ' ' .. msg)
        end
    end
    vim.health = {
        start = function(name)
            table.insert(reports, '# ' .. name)
        end,
        ok = report('ok'),
        info = report('info'),
        warn = report('warn'),
        error = report('error'),
    }

    local ok, err = pcall(require('iter.health').check)
    vim.health = health

    eq({ ok, err }, { true, nil })

    return reports
end

T['health']['checks Neovim 0.12, git, the converter and Rex, nothing else'] = function()
    local path = require('iter.rex.install').path()

    eq(health_reports(), {
        '# iter.nvim report',
        'ok Neovim 0.12 or newer',
        'ok `git` is executable',
        'info Image previews convert JPEG, WebP and GIF files through `magick`',
        '# Rex',
        'info Not running in a Rex pane; `H` copies the hand back',
        'info No Rex module at '
            .. path
            .. '; `:Iter rex install` writes it, for `iter_review`',
    })
end

T['health']['tells a current Rex module from an outdated one'] = function()
    local install = require('iter.rex.install')
    local rex_dir = vim.fn.tempname()

    vim.env.REX_CONFIG = rex_dir .. '/init.lua'

    local path = install.path()
    local version = install.version()

    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    vim.fn.writefile({ '', 'M.version = ' .. version }, path)

    local current = health_reports()[7]

    vim.fn.writefile({ '', 'M.version = 0' }, path)

    local outdated = health_reports()[7]

    vim.env.REX_CONFIG = nil
    vim.fn.delete(rex_dir, 'rf')

    eq(current, 'ok The Rex module at ' .. path .. ' is current')
    eq(
        outdated,
        string.format(
            'warn The Rex module at %s is outdated (version 0, iter writes %d)',
            path,
            version
        )
    )
end

T['health']['says when no converter is found'] = function()
    local convert = require('iter.graphics.convert')

    convert.PROGRAMS = {}
    convert.reset()

    local line = health_reports()[4]

    convert.PROGRAMS = { 'magick', 'sips' }
    convert.reset()

    eq(
        line,
        'info No `magick` or `sips` found; image previews show PNG files only'
    )
end

return T
