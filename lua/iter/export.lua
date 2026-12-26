--- The review as Markdown for an agent, marked as iter's: a heading, an
--- intro, then a numbered list of the annotations with the code they sit on.
--- `yank` copies it and clears as `export.clear` says.
--- `hand_back` gives that feedback, or without annotations an approval.

local changes = require('iter.changes')
local list = require('iter.annotations.list')
local store = require('iter.store')
local util = require('iter.util')

local M = {}

---@param text string
---@return string
local function strip_cr(text)
    return (text:gsub('\r$', ''))
end

--- `lines` with every non-empty line indented by `indent`.
---@param lines string[]
---@param indent string
---@return string[]
local function indented(lines, indent)
    return vim.tbl_map(function(line)
        return line == '' and '' or indent .. line
    end, lines)
end

--- A fence of backticks longer than any run in `lines`.
---@param lines string[]
---@return string
local function fence_for(lines)
    local longest = 2

    for _, line in ipairs(lines) do
        for run in line:gmatch('`+') do
            longest = math.max(longest, #run)
        end
    end

    return string.rep('`', longest + 1)
end

---@param item IterAnnotationItem
---@return string
local function heading(item)
    local annotation = item.annotation
    local a = annotation.anchor

    if annotation.scope == 'review' then
        return 'Review'
    elseif annotation.scope == 'file' then
        return '`' .. a.path .. '` (file)'
    end

    local first, last = a.start_line, a.end_line

    if item.start ~= nil then
        first, last = item.start, item.start + (last - first)
    end

    local loc = first == last and tostring(first) or (first .. '-' .. last)
    local marks = {}

    if a.quote ~= nil then
        loc = first .. ':' .. item.col
    end

    if a.side == 'old' then
        local sha = require('iter.annotations.anchor').short_base(a)

        table.insert(marks, sha ~= nil and 'old side, ' .. sha or 'old side')
    end

    if item.outdated then
        table.insert(marks, 'outdated')
    end

    return '`'
        .. a.path
        .. ':'
        .. loc
        .. '`'
        .. (#marks > 0 and ' (' .. table.concat(marks, ', ') .. ')' or '')
end

--- What the review compared: the changes since a base, else the working
--- changes, or only the `only` ones.
---@param opts { since?: IterChangesBase, only?: 'staged' }
---@return string
local function reviewed_what(opts)
    if opts.since ~= nil then
        return 'the changes ' .. changes.base_text(opts.since)
    end

    return 'the ' .. (opts.only or 'working') .. ' changes'
end

--- `n` and `word`, with an `s` unless `n` is 1.
---@param n integer
---@param word string
---@return string
local function count_of(n, word)
    return string.format('%d %s%s', n, word, n == 1 and '' or 's')
end

--- The part of a hand back that gives the user's own commit message.
---@param message string
---@param use string what the agent does with it
---@return string[]
local function edited_message(message, use)
    local lines = vim.split(message, '\n', { plain = true })
    local fence = fence_for(lines)

    return vim.iter({
        '',
        'The user edited the commit message. ' .. use .. ':',
        '',
        fence .. 'gitcommit',
        lines,
        fence,
    })
        :flatten()
        :totable()
end

--- The export text, Markdown that says it comes from iter: a heading, a
--- paragraph naming what was reviewed and how many annotations it holds
--- followed by `intro`, then one numbered item per annotation. Files follow
--- `order`, then name, with the review annotations last.
---@param annotations IterAnnotation[]
---@param opts { intro: string, order?: string[], lines_of: IterLinesOf, since?: IterChangesBase, only?: 'staged', message?: string }
---@return string
function M.text(annotations, opts)
    vim.validate('annotations', annotations, 'table')
    vim.validate('opts', opts, 'table')

    local out = {
        '## iter.nvim review: changes requested',
        '',
        string.format(
            'The user reviewed %s in iter.nvim and left %s. %s',
            reviewed_what(opts),
            count_of(#annotations, 'annotation'),
            opts.intro
        ),
        '',
    }
    local n = 0

    for _, group in ipairs(list.groups(annotations, opts.order, opts.lines_of)) do
        for _, item in ipairs(group.items) do
            n = n + 1

            local indent = string.rep(' ', #tostring(n) + 2)
            local annotation = item.annotation

            table.insert(out, n .. '. ' .. heading(item))

            if list.has_text(annotation) then
                local anchor = annotation.anchor
                local quote = anchor.quote
                local text = quote ~= nil and vim.split(quote, '\n')
                    or anchor.lines
                local code = vim.tbl_map(strip_cr, text --[[@as string[] ]])
                local fence = fence_for(code)
                local filetype =
                    vim.filetype.match({ filename = annotation.anchor.path })

                table.insert(out, indent .. fence .. (filetype or ''))
                vim.list_extend(out, indented(code, indent))
                table.insert(out, indent .. fence)
            end

            local body = annotation.body:gsub('\r\n?', '\n'):gsub('%s+$', '')

            vim.list_extend(out, indented(vim.split(body, '\n'), indent))
        end
    end

    if opts.message ~= nil then
        vim.list_extend(
            out,
            edited_message(opts.message, 'Start the next one from this')
        )
    end

    return table.concat(out, '\n')
end

---@class IterApprovalOptions
---@field approval string the text after the sentence naming what was approved
---@field since? IterChangesBase what the review compared with, against a base
---@field only? 'staged' the review listed only the staged changes
---@field message? string the commit message as the user edited it
---@field reviewed? IterReviewedSummary the review's reviewed marks

--- The approval, Markdown that says it comes from iter: a heading, a
--- paragraph naming what was approved followed by `opts.approval`, and when
--- files are left a note on the reviewed marks that asks for nothing. A
--- file changed since it was marked counts as not reviewed.
---@param opts IterApprovalOptions
---@return string
function M.approval(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.approval', opts.approval, 'string')

    local out = {
        '## iter.nvim review: approved',
        '',
        string.format(
            'The user reviewed %s in iter.nvim and approved them. %s',
            reviewed_what(opts),
            opts.approval
        ),
    }

    if opts.message ~= nil then
        vim.list_extend(
            out,
            edited_message(opts.message, 'Commit with exactly this one')
        )
    end

    local summary = opts.reviewed
    local left = summary ~= nil and summary.total - summary.reviewed or 0

    if left > 0 then
        ---@cast summary IterReviewedSummary
        vim.list_extend(out, {
            '',
            string.format(
                'Reviewed marks: %d of %s. The user sets these marks to track '
                    .. 'their own progress, so an unmarked file needs no action.',
                summary.reviewed,
                count_of(summary.total, 'file')
            ),
        })
    end

    return table.concat(out, '\n')
end

---@class IterHandBackOptions
---@field annotations IterAnnotation[] the annotations to hand back
---@field intro string
---@field approval string
---@field order? string[]
---@field lines_of IterLinesOf
---@field since? IterChangesBase
---@field only? 'staged'
---@field message? string the commit message as the user edited it
---@field reviewed? IterReviewedSummary

---@alias IterHandBackKind 'feedback'|'approval'|'none'

---@class IterHandBack
---@field kind IterHandBackKind
---@field text string empty for `none`
---@field count integer the annotations of feedback; for an approval the files not marked reviewed
---@field annotations IterAnnotation[] the annotations feedback holds; none for an approval

--- What `H` hands back with `count` annotations: feedback, else an
--- approval, else nothing when the review has no files either. An
--- approval of nothing approves nothing.
---@param count integer
---@param reviewed? IterReviewedSummary the review's reviewed marks, one per file
---@return IterHandBackKind
function M.hand_back_kind(count, reviewed)
    vim.validate('count', count, 'number')

    if count > 0 then
        return 'feedback'
    end

    return reviewed ~= nil and reviewed.total == 0 and 'none' or 'approval'
end

--- What `H` hands back: the export of `opts.annotations` as feedback,
--- without annotations the approval, and nothing when the review has no
--- files either.
---@param opts IterHandBackOptions
---@return IterHandBack
function M.hand_back(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.annotations', opts.annotations, 'table')

    local kind = M.hand_back_kind(#opts.annotations, opts.reviewed)

    if kind == 'none' then
        return { kind = 'none', text = '', count = 0, annotations = {} }
    end

    if kind == 'feedback' then
        return {
            kind = 'feedback',
            text = M.text(opts.annotations, {
                intro = opts.intro,
                order = opts.order,
                lines_of = opts.lines_of,
                since = opts.since,
                only = opts.only,
                message = opts.message,
            }),
            count = #opts.annotations,
            annotations = opts.annotations,
        }
    end

    local summary = opts.reviewed

    return {
        kind = 'approval',
        text = M.approval({
            approval = opts.approval,
            since = opts.since,
            only = opts.only,
            message = opts.message,
            reviewed = summary,
        }),
        count = summary ~= nil and summary.total - summary.reviewed or 0,
        annotations = {},
    }
end

--- Put `text` in `"` and in `+` when a clipboard provider exists.
---@param text string
function M.copy(text)
    vim.validate('text', text, 'string')

    vim.fn.setreg('"', text, 'l')
    pcall(vim.fn.setreg, '+', text, 'l')
end

--- Ask `question` on the command line; only `y` answers yes.
---@param question string
---@return boolean
local function ask(question)
    vim.api.nvim_echo({ { question .. ' [y/N]' } }, false, {})
    vim.cmd.redraw()

    local ok, key = pcall(vim.fn.getcharstr)

    vim.cmd.echo('""')
    vim.cmd.redraw()

    return ok and (key == 'y' or key == 'Y')
end

--- Remove `annotations` and only those when `mode` says so: `always`
--- removes them, `ask` asks `question` once, `never` keeps them.
---@param root string
---@param annotations IterAnnotation[]
---@param mode IterClearOption
---@param question string
---@param on_clear? fun()
---@return boolean cleared
local function settle(root, annotations, mode, question, on_clear)
    if mode == 'never' or (mode == 'ask' and not ask(question)) then
        return false
    end

    local ids = vim.tbl_map(function(annotation)
        return annotation.id
    end, annotations)
    local _, remove_err = store.remove_annotations(root, ids)

    if remove_err ~= nil then
        util.error('Cannot clear the annotations: ' .. remove_err)
        return false
    end

    if on_clear ~= nil then
        on_clear()
    end

    return true
end

--- Copy `text`, which holds `annotations`, and clear them as `mode` says,
--- saying what happened.
---@param root string
---@param text string
---@param annotations IterAnnotation[]
---@param mode IterClearOption
---@param on_clear? fun()
local function copy_annotations(root, text, annotations, mode, on_clear)
    M.copy(text)

    local n = #annotations
    local copied = 'Copied ' .. count_of(n, 'annotation')

    if mode == 'ask' then
        settle(
            root,
            annotations,
            mode,
            copied .. '. ' .. (n == 1 and 'Clear it?' or 'Clear them?'),
            on_clear
        )
        return
    end

    local cleared = settle(root, annotations, mode, '', on_clear)

    vim.api.nvim_echo({
        {
            cleared and 'Copied and cleared ' .. count_of(n, 'annotation')
                or copied,
        },
    }, false, {})
end

--- Remove `annotations`, which were just sent to an agent, as `mode` says:
--- ask once, always or never. Only those are removed.
---@param root string
---@param annotations IterAnnotation[]
---@param mode IterClearOption
---@param on_clear? fun() after they are removed
---@return boolean cleared
function M.clear_sent(root, annotations, mode, on_clear)
    vim.validate('root', root, 'string')
    vim.validate('annotations', annotations, 'table')
    vim.validate('mode', mode, 'string')

    local n = #annotations

    return settle(
        root,
        annotations,
        mode,
        n == 1 and 'Clear the sent annotation?'
            or string.format('Clear the %d sent annotations?', n),
        on_clear
    )
end

---@class IterYankOptions
---@field root string
---@field config IterConfig
---@field order? string[] file paths in drawer order
---@field ids? string[] copy only these annotations; all when omitted
---@field on_clear? fun() after the exported annotations are removed
---@field since? IterChangesBase what the review compared with, against a base
---@field only? 'staged' the review listed only the staged changes

--- Copy the stored annotations of `opts.root`, or those of `opts.ids`, and ask
--- once whether to remove them. Only the annotations that were copied are
--- removed.
---@param opts IterYankOptions
function M.yank(opts)
    vim.validate('opts', opts, 'table')

    local annotations = store.cached(opts.root, true).annotations

    if opts.ids ~= nil then
        local wanted = {}

        for _, id in ipairs(opts.ids) do
            wanted[id] = true
        end

        annotations = vim.tbl_filter(function(annotation)
            return wanted[annotation.id] == true
        end, annotations)
    end

    if #annotations == 0 then
        util.warn('No annotations to copy')
        return
    end

    local export = opts.config.options.export

    copy_annotations(
        opts.root,
        M.text(annotations, {
            intro = export.intro,
            order = opts.order,
            lines_of = list.reader(opts.root),
            since = opts.since,
            only = opts.only,
        }),
        annotations,
        export.clear,
        opts.on_clear
    )
end

---@class IterCopyHandBackOptions
---@field root string
---@field config IterConfig
---@field order? string[] file paths in tree order
---@field since? IterChangesBase what the review compared with, against a base
---@field only? 'staged' the review listed only the staged changes
---@field message? string the commit message as the user edited it
---@field reviewed? IterReviewedSummary the review's reviewed marks
---@field on_clear? fun() after the copied annotations are removed

--- Say that `H` has nothing to hand back: no files and no annotations.
function M.nothing_to_hand_back()
    util.warn('Nothing to hand back: no changes and no annotations')
end

--- What `hand_back` gives for the stored annotations of `opts.root`.
---@param opts IterCopyHandBackOptions
---@return IterHandBack
function M.stored_hand_back(opts)
    vim.validate('opts', opts, 'table')

    local export = opts.config.options.export

    return M.hand_back({
        annotations = store.cached(opts.root, true).annotations,
        intro = export.intro,
        approval = export.approval,
        order = opts.order,
        lines_of = list.reader(opts.root),
        since = opts.since,
        only = opts.only,
        message = opts.message,
        reviewed = opts.reviewed,
    })
end

--- Copy what `hand_back` gives for the stored annotations of `opts.root`:
--- feedback, then ask once whether to remove the annotations it holds, or
--- the approval. With nothing to hand back it copies nothing and says so.
---@param opts IterCopyHandBackOptions
---@return IterHandBack
function M.copy_hand_back(opts)
    local result = M.stored_hand_back(opts)

    if result.kind == 'none' then
        M.nothing_to_hand_back()
        return result
    end

    if result.kind == 'feedback' then
        copy_annotations(
            opts.root,
            result.text,
            result.annotations,
            opts.config.options.export.clear,
            opts.on_clear
        )
    else
        M.copy(result.text)
        vim.api.nvim_echo({ { 'Copied the approval' } }, false, {})
    end

    return result
end

return M
