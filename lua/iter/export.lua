--- The review as text for an agent: an intro, then a numbered list of the
--- annotations with the code they sit on. `yank` copies it and offers to clear.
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
        return a.path .. ' (file)'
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

    return a.path
        .. ':'
        .. loc
        .. (#marks > 0 and ' (' .. table.concat(marks, ', ') .. ')' or '')
end

--- The export text: `intro`, a blank line, against a base a line naming it
--- and a blank line, then one numbered item per annotation. Files follow
--- `order`, then name, with the review annotations last.
---@param annotations IterAnnotation[]
---@param opts { intro: string, order?: string[], lines_of: IterLinesOf, since?: IterChangesBase }
---@return string
function M.text(annotations, opts)
    vim.validate('annotations', annotations, 'table')
    vim.validate('opts', opts, 'table')

    local out = { opts.intro, '' }

    if opts.since ~= nil then
        vim.list_extend(
            out,
            { 'Reviewed ' .. changes.base_text(opts.since), '' }
        )
    end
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

    return table.concat(out, '\n')
end

---@class IterApprovalOptions
---@field approval string the first line
---@field since? IterChangesBase what the review compared with, against a base
---@field reviewed? IterReviewedSummary the review's reviewed marks

--- The approval: `opts.approval`, then a line naming what was reviewed and,
--- when files are left, how many are not marked reviewed. A file changed
--- since it was marked counts as not reviewed.
---@param opts IterApprovalOptions
---@return string
function M.approval(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.approval', opts.approval, 'string')

    local what = opts.since ~= nil and changes.base_text(opts.since)
        or 'the working changes'
    local line = 'Reviewed ' .. what .. '.'
    local summary = opts.reviewed
    local left = summary ~= nil and summary.total - summary.reviewed or 0

    if left > 0 then
        ---@cast summary IterReviewedSummary
        line = line
            .. string.format(
                ' %d of %d %s %s not marked reviewed.',
                left,
                summary.total,
                summary.total == 1 and 'file' or 'files',
                left == 1 and 'is' or 'are'
            )
    end

    return opts.approval .. '\n' .. line
end

---@class IterHandBackOptions
---@field annotations IterAnnotation[] the annotations to hand back
---@field intro string
---@field approval string
---@field order? string[]
---@field lines_of IterLinesOf
---@field since? IterChangesBase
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

--- Ask once whether to remove `annotations` and remove only those.
---@param root string
---@param annotations IterAnnotation[]
---@param question string
---@param on_clear? fun()
local function offer_clear(root, annotations, question, on_clear)
    if not ask(question) then
        return
    end

    local ids = vim.tbl_map(function(annotation)
        return annotation.id
    end, annotations)
    local _, remove_err = store.remove_annotations(root, ids)

    if remove_err ~= nil then
        util.error('Cannot clear the annotations: ' .. remove_err)
        return
    end

    if on_clear ~= nil then
        on_clear()
    end
end

--- The question after copying `n` annotations.
---@param n integer
---@return string
local function copied_question(n)
    return string.format(
        'Copied %d annotation%s. %s',
        n,
        n == 1 and '' or 's',
        n == 1 and 'Clear it?' or 'Clear them?'
    )
end

--- Ask once whether to remove `annotations`, which were just sent to an
--- agent, and remove only those.
---@param root string
---@param annotations IterAnnotation[]
---@param on_clear? fun() after they are removed
function M.clear_sent(root, annotations, on_clear)
    vim.validate('root', root, 'string')
    vim.validate('annotations', annotations, 'table')

    local n = #annotations

    offer_clear(
        root,
        annotations,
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

    M.copy(M.text(annotations, {
        intro = opts.config.options.export.intro,
        order = opts.order,
        lines_of = list.reader(opts.root),
        since = opts.since,
    }))
    offer_clear(
        opts.root,
        annotations,
        copied_question(#annotations),
        opts.on_clear
    )
end

---@class IterCopyHandBackOptions
---@field root string
---@field config IterConfig
---@field order? string[] file paths in tree order
---@field since? IterChangesBase what the review compared with, against a base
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

    M.copy(result.text)

    if result.kind == 'feedback' then
        offer_clear(
            opts.root,
            result.annotations,
            copied_question(#result.annotations),
            opts.on_clear
        )
    else
        vim.api.nvim_echo({ { 'Copied the approval' } }, false, {})
    end

    return result
end

return M
