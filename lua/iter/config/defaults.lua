local M = {}

-- ---------------------------------------------------------------------------
-- Options
-- ---------------------------------------------------------------------------

M.options = {
    debug = false,
    status = {
        style = 'sidebar',
    },
    drawer = {
        height = 0.3,
        zindex = 40,
        breakpoint = 80,
        commits = 3,
    },
    diff = {
        expand_step = 20,
        syntax_max_lines = 20000,
        word_diff = true,
        layout = 'unified',
        split_breakpoint = 120,
        wrap = false,
        args = {},
    },
    export = {
        intro = 'Check each one against the code before you act on it. Fix the ones that hold, '
            .. 'and answer questions or notes you disagree with before changing code for them.',
        approval = 'No changes requested. The approval covers the whole change.',
        clear = 'ask',
    },
    review = {
        tree_width = 'auto',
        tree_min_width = 34,
        tree_max_width = 60,
        tree_counts = true,
    },
    panel = {
        padding_left = 1,
        padding_right = 2,
    },
    annotate = {
        side = 'right',
        width = 40,
        review_breakpoint = 160,
    },
    refresh = {
        poll_ms = 2000,
    },
    confirm = {
        discard = true,
        ignore = true,
    },
    icons = {
        annotation = '󰆉',
    },
}

-- ---------------------------------------------------------------------------
-- Keys
-- ---------------------------------------------------------------------------

-- Every view and action a user may set in `keys`. A value is an lhs, a list of
-- lhs, or false to leave the action unmapped.
---@type table<IterView, table<string, IterKeyValue>>
M.keys = {
    drawer = {
        open = '<CR>',
        open_external = 'O',
        stage = 's',
        unstage = 'u',
        toggle_stage = '<Space>',
        discard = 'd',
        ignore = 'I',
        review = 'r',
        mode = '=',
        layout = 'gl',
        wrap = 'gw',
        counts = 'gc',
        close = 'q',
        help = '?',
        scroll_down = '<C-d>',
        scroll_up = '<C-u>',
        column_left = 'h',
        column_right = 'l',
        collapse = 'h',
        expand = 'l',
        toggle_fold = 'zo',
        collapse_all = 'zm',
        expand_all = 'zr',
    },
    tree = {
        open = '<CR>',
        goto_file = 'gf',
        open_external = 'O',
        stage = 's',
        unstage = 'u',
        toggle_stage = '<Space>',
        discard = 'd',
        ignore = 'I',
        reviewed = 'r',
        unreviewed = 'R',
        base = 'b',
        mode = '=',
        layout = 'gl',
        wrap = 'gw',
        counts = 'gc',
        staged = 'gs',
        annotate_file = 'A',
        yank = 'y',
        yank_all = 'Y',
        hand_back = 'H',
        collapse = 'h',
        expand = 'l',
        toggle_fold = 'zo',
        collapse_all = 'zm',
        expand_all = 'zr',
        close = 'q',
        help = '?',
        scroll_down = '<C-d>',
        scroll_up = '<C-u>',
    },
    diff = {
        next_hunk = ']c',
        prev_hunk = '[c',
        next_annotation = ']a',
        prev_annotation = '[a',
        next_file = ']f',
        prev_file = '[f',
        stage = 's',
        unstage = 'u',
        toggle_stage = '<Space>',
        annotate = 'a',
        annotate_file = 'A',
        edit = 'e',
        delete = 'd',
        expand = '<CR>',
        goto_file = 'gf',
        open_external = 'O',
        reviewed = 'r',
        unreviewed = 'R',
        mode = '=',
        layout = 'gl',
        wrap = 'gw',
        yank = 'y',
        yank_all = 'Y',
        hand_back = false,
        focus_drawer = '<C-j>',
        close = 'q',
        help = '?',
    },
    annotate = {
        jump = '<CR>',
        yank = 'y',
        yank_all = 'Y',
        hand_back = 'H',
        delete = 'd',
        edit = 'e',
        focus_drawer = '<C-j>',
        close = 'q',
        help = '?',
    },
    annotation = {
        save = '<C-s>',
        toggle = '<C-t>',
        cancel = '<C-c>',
        close = 'q',
    },
    help = {
        close = { 'q', '?', '<Esc>' },
    },
    commits = {
        open = '<CR>',
        review = 'r',
        layout = 'gl',
        wrap = 'gw',
        counts = 'gc',
        collapse = 'h',
        expand = 'l',
        toggle_fold = 'zo',
        collapse_all = 'zm',
        expand_all = 'zr',
        close = 'q',
        help = '?',
        scroll_down = '<C-d>',
        scroll_up = '<C-u>',
    },
    picker = {
        pick = '<CR>',
        close = { 'q', '<Esc>' },
    },
}

return M
