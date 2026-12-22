--- All `Iter*` groups, derived from the colorscheme and rederived on every
--- `ColorScheme`. Groups the colorscheme defines itself are left alone.

local M = {}

-- Share of the diff colour in a row background; the rest is Normal.
local BLEND = 0.6

-- Share of the sign colour in a change row under the cursor; the rest is the
-- row's background.
local CURSOR_BLEND = 0.1

-- Share of the title colour in the file header background; the rest is Normal.
local HEADER_BLEND = 0.2

-- Share of the function colour in annotated text; the rest is Normal.
local TEXT_BLEND = 0.15

-- Share of the Visual background in annotated text without a function
-- colour; the rest is Normal.
local TEXT_VISUAL_BLEND = 0.35

-- Share of the text colour in each fade group, in order along the end of a name
-- cut short; the rest is the background behind it.
local FADE_SHARES = { 0.8, 0.6, 0.4, 0.2 }

-- Distance from Normal, 0 to 1, below which a diff background can't be seen.
local MIN_DIFF_DISTANCE = 0.04

-- Share of the sign colour in a diff background that replaces an invisible
-- one; the rest is Normal.
local INVISIBLE_DIFF_BLEND = 0.3

---@param color integer
---@param base integer
---@param alpha number
---@return integer
local function blend(color, base, alpha)
    local result = 0

    for _, shift in ipairs({ 16, 8, 0 }) do
        local a = bit.band(bit.rshift(color, shift), 0xFF)
        local b = bit.band(bit.rshift(base, shift), 0xFF)
        local mixed = math.floor(a * alpha + b * (1 - alpha))
        result = bit.bor(result, bit.lshift(mixed, shift))
    end

    return result
end

--- `bg`, or a mix of `fg` and `base` when `bg` can't be told from `base`.
---@param bg integer
---@param fg integer
---@param base integer?
---@return integer
local function visible_diff_bg(bg, fg, base)
    if base == nil then
        return bg
    end

    local sum = 0

    for _, shift in ipairs({ 16, 8, 0 }) do
        local a = bit.band(bit.rshift(bg, shift), 0xFF)
        local b = bit.band(bit.rshift(base, shift), 0xFF)
        sum = sum + ((a - b) / 255) ^ 2
    end

    if math.sqrt(sum / 3) >= MIN_DIFF_DISTANCE then
        return bg
    end

    return blend(fg, base, INVISIBLE_DIFF_BLEND)
end

--- The first `key` colour found in `names`, links resolved.
---@param names string[]
---@param key 'fg'|'bg'
---@return integer?
local function color(names, key)
    for _, name in ipairs(names) do
        local hl = vim.api.nvim_get_hl(0, { name = name, link = false })

        if hl[key] ~= nil then
            return hl[key]
        end
    end

    return nil
end

-- Drawer groups: the first foreground found in `sources`, else `fallback`.
---@type table<string, { sources: string[], fallback: integer }>
local FOREGROUNDS = {
    IterStage = { sources = { 'Added', 'String' }, fallback = 0x98C379 },
    IterUnstage = { sources = { 'Removed', 'Error' }, fallback = 0xE06C75 },
    IterUntracked = {
        sources = { 'DiagnosticInfo', 'Directory', 'Identifier' },
        fallback = 0x61AFEF,
    },
    IterConflict = {
        sources = { 'DiagnosticError', 'ErrorMsg', 'Error' },
        fallback = 0xE06C75,
    },
    IterCodeAdded = { sources = { 'Added', 'String' }, fallback = 0x98C379 },
    IterCodeChanged = {
        sources = { 'Changed', 'Identifier' },
        fallback = 0x61AFEF,
    },
    IterCodeRemoved = { sources = { 'Removed', 'Error' }, fallback = 0xE06C75 },
    IterHead = { sources = { 'Identifier', 'Keyword' }, fallback = 0x61AFEF },
    IterUnpushed = { sources = { 'Constant', 'Number' }, fallback = 0xD19A66 },
    IterBehind = { sources = { 'Removed', 'Error' }, fallback = 0xE06C75 },
    IterReviewed = { sources = { 'Added', 'String' }, fallback = 0x98C379 },
    IterReviewedChanged = {
        sources = { 'DiagnosticWarn', 'WarningMsg', 'Constant' },
        fallback = 0xE5C07B,
    },
}

-- The logo row and the hand back button: the background from the first
-- foreground found in `sources`, else `fallback`.
---@type table<string, { sources: string[], fallback: integer }>
local BANDS = {
    IterLogo = {
        sources = { 'DiagnosticWarn', 'WarningMsg' },
        fallback = 0xD19A66,
    },
    IterHandBackFeedback = {
        sources = { 'DiagnosticWarn', 'WarningMsg' },
        fallback = 0xD19A66,
    },
    IterHandBackApprove = {
        sources = { 'Added', 'String' },
        fallback = 0x98C379,
    },
    -- Dimmed: `H` has nothing to hand back.
    IterHandBackNone = {
        sources = { 'Comment', 'NonText' },
        fallback = 0x7F848E,
    },
}

-- Group of a change's status letter; every other letter is a change in place.
local CODE_GROUPS = {
    ['?'] = 'IterUntracked',
    U = 'IterConflict',
    A = 'IterCodeAdded',
    D = 'IterCodeRemoved',
}

--- The group of the status letter `code` in the trees and the diff header.
---@param code string
---@return string
function M.code_group(code)
    return CODE_GROUPS[code] or 'IterCodeChanged'
end

-- Definition each group had right after iter last set it, by group name.
---@type table<string, table>
local owned = {}

-- Neovim drops the `default` flag from the groups when `Normal` is redefined,
-- so definitions are compared without it.
local function definition(name)
    local hl = vim.api.nvim_get_hl(0, { name = name, link = true })
    hl.default = nil

    return hl
end

--- Set a derived group unless the colorscheme defined it. An undefined group
--- gets the derived value as a `default`. A group still holding exactly what
--- iter set last time (a colorscheme without `:hi clear`) is re-derived, and
--- any other definition belongs to the colorscheme and stays.
---@param name string
---@param spec vim.api.keyset.highlight
local function set_derived(name, spec)
    local current = definition(name)

    if next(current) == nil then
        vim.api.nvim_set_hl(
            0,
            name,
            vim.tbl_extend('force', spec, { default = true })
        )
    elseif vim.deep_equal(current, owned[name]) then
        vim.api.nvim_set_hl(0, name, spec)
    else
        owned[name] = nil
        return
    end

    owned[name] = definition(name)
end

--- Define the `Iter*` groups the colorscheme left undefined.
function M.apply()
    local dark = vim.o.background ~= 'light'
    local base = color({ 'Normal' }, 'bg')
    local add_bg = color({ 'DiffAdd' }, 'bg') or (dark and 0x1a3a1a or 0xd0ffd0)
    local del_bg = color({ 'DiffDelete' }, 'bg')
        or (dark and 0x3a1a1a or 0xffd0d0)
    local add_fg = color({ 'diffAdded', 'Added', 'DiffAdd' }, 'fg')
        or (dark and 0x80d080 or 0x206020)
    local del_fg = color({ 'diffRemoved', 'Removed', 'DiffDelete' }, 'fg')
        or (dark and 0xd08080 or 0x802020)
    add_bg = visible_diff_bg(add_bg, add_fg, base)
    del_bg = visible_diff_bg(del_bg, del_fg, base)
    local title = color({ 'Title' }, 'fg') or (dark and 0xe0a060 or 0x905020)
    local header_bg =
        blend(title, base or (dark and 0x000000 or 0xffffff), HEADER_BLEND)

    local text_base = base or (dark and 0x000000 or 0xffffff)
    local function_fg = color({ '@function', 'Function' }, 'fg')
    local visual = color({ 'Visual' }, 'bg') or (dark and 0x3a3a4a or 0xd0d8e8)
    local text_bg = function_fg ~= nil
            and blend(function_fg, text_base, TEXT_BLEND)
        or blend(visual, text_base, TEXT_VISUAL_BLEND)

    -- Rows soften the diff colour towards Normal and words take it whole.
    -- Without a Normal background (transparent) rows take the diff colour
    -- whole and words mix in some of the sign colour instead.
    local add_row, del_row, add_text, del_text

    if base ~= nil then
        add_row, del_row =
            blend(add_bg, base, BLEND), blend(del_bg, base, BLEND)
        add_text, del_text = add_bg, del_bg
    else
        add_row, del_row = add_bg, del_bg
        add_text = blend(add_fg, add_bg, 1 - BLEND)
        del_text = blend(del_fg, del_bg, 1 - BLEND)
    end

    local groups = {
        IterDiffAdd = { bg = add_row },
        IterDiffDelete = { bg = del_row },
        IterDiffAddText = { bg = add_text },
        IterDiffDeleteText = { bg = del_text },
        IterDiffAddNr = { fg = add_fg, bg = add_row },
        IterDiffDeleteNr = { fg = del_fg, bg = del_row },
        IterDiffNr = { link = 'LineNr' },
        IterDiffHeader = {
            fg = color({ 'Normal' }, 'fg'),
            bg = header_bg,
            bold = true,
        },
        IterDiffHeaderRule = { fg = title },
        IterDiffHunk = { link = 'Comment' },
        IterDiffGap = { link = 'Comment' },
        IterDiffFiller = { link = 'NonText' },
        IterDiffAnnotation = { link = 'NormalFloat' },
        IterDiffAnnotationOutdated = { link = 'Comment' },
        IterDiffAnnotationFocus = { link = 'Visual' },
        IterAnnotationSign = { link = 'Special' },
        IterAnnotationText = { bg = text_bg },
        IterSidebar = { link = 'NormalFloat' },
        -- A float without a background shows the windows beneath it.
        IterDrawer = { link = base ~= nil and 'Normal' or 'NormalFloat' },
        IterDrawerTitle = { link = 'Title' },
        IterDrawerHeader = { bg = header_bg },
        IterDrawerSelected = { link = 'Visual' },
        IterDrawerKey = { link = 'Special' },
        IterDrawerHint = { link = 'Comment' },
        IterDrawerCount = { link = 'Special' },
        IterCommitSha = { link = 'Constant' },
        IterCommitDate = { link = 'Special' },
        IterCommitAuthor = { link = 'Identifier' },
    }

    for name, spec in pairs(FOREGROUNDS) do
        groups[name] = { fg = color(spec.sources, 'fg') or spec.fallback }
    end

    -- Bands of a colour with the text in the editor's background.
    for name, spec in pairs(BANDS) do
        groups[name] = {
            fg = text_base,
            bg = color(spec.sources, 'fg') or spec.fallback,
            bold = true,
        }
    end

    for name, spec in pairs(groups) do
        set_derived(name, spec)
    end

    -- From the row's group, which the colorscheme may define.
    set_derived('IterDiffAddCursor', {
        bg = blend(
            add_fg,
            color({ 'IterDiffAdd' }, 'bg') or add_row,
            CURSOR_BLEND
        ),
    })
    set_derived('IterDiffDeleteCursor', {
        bg = blend(
            del_fg,
            color({ 'IterDiffDelete' }, 'bg') or del_row,
            CURSOR_BLEND
        ),
    })

    -- From the row groups, which the colorscheme may define. The thin line
    -- takes the tint of changed words: at its thickness, the row tint barely
    -- shows.
    for name, row in pairs({ Add = add_row, Delete = del_row }) do
        set_derived('IterDiff' .. name .. 'Line', {
            sp = color(
                { 'IterDiff' .. name .. 'Text', 'IterDiff' .. name },
                'bg'
            ) or row,
        })
    end

    -- From the tree's group, which the colorscheme may define.
    local tree_groups = { 'IterSidebar', 'NormalFloat', 'Normal' }
    local tree_fg = color(tree_groups, 'fg')
        or color({ 'Normal' }, 'fg')
        or (dark and 0xe0e0e0 or 0x202020)
    local tree_bg = color(tree_groups, 'bg') or text_base

    for step, share in ipairs(FADE_SHARES) do
        set_derived(
            'IterTreeFade' .. step,
            { fg = blend(tree_fg, tree_bg, share) }
        )
    end

    -- From the header's group, which the colorscheme may define.
    local header_fg = color({ 'IterDiffHeader', 'Normal' }, 'fg')
        or (dark and 0xe0e0e0 or 0x202020)
    local header_band = color({ 'IterDiffHeader' }, 'bg') or header_bg

    for step, share in ipairs(FADE_SHARES) do
        set_derived(
            'IterDiffHeaderFade' .. step,
            { fg = blend(header_fg, header_band, share), bold = true }
        )
    end
end

local augroup

--- Define the groups and keep them following the colorscheme. Safe to call
--- more than once.
function M.setup()
    M.apply()

    if augroup ~= nil then
        return
    end

    augroup = vim.api.nvim_create_augroup('iter.highlight', { clear = true })
    vim.api.nvim_create_autocmd('ColorScheme', {
        group = augroup,
        callback = M.apply,
    })
end

return M
