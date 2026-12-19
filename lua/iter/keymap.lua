---@class IterKeymapEntry
---@field action string
---@field lhs string[]
---@field desc string
---@field modes string[]

local M = {}

local HAND_BACK = 'Hand back the feedback, or the approval without annotations'

-- Per view, every action in help order with its description and, optionally,
-- the modes it maps in (normal mode when omitted).
---@type table<IterView, { [1]: string, [2]: string, [3]: string[]? }[]>
local ACTIONS = {
    drawer = {
        { 'open', 'Open the file and close the status' },
        { 'open_external', 'Open the file with the system application' },
        { 'stage', 'Stage or unstage the file' },
        { 'unstage', 'Unstage the file' },
        { 'toggle_stage', 'Stage or unstage the file or directory' },
        { 'discard', 'Discard changes in the file' },
        { 'ignore', 'Add the untracked file to .gitignore' },
        { 'review', 'Open the review tab' },
        { 'mode', 'Toggle one file or all files' },
        { 'layout', 'Switch between side by side and unified' },
        { 'wrap', 'Toggle wrapping long lines' },
        { 'counts', 'Toggle the line counts in the tree' },
        { 'close', 'Close' },
        { 'help', 'Show the keys' },
        { 'scroll_down', 'Scroll the diff down' },
        { 'scroll_up', 'Scroll the diff up' },
        { 'column_left', 'Select the column to the left' },
        { 'column_right', 'Select the column to the right' },
        { 'collapse', "Close the directory, or the file's directory" },
        { 'expand', 'Open the directory' },
        {
            'toggle_fold',
            "Toggle the directory, or close the file's directory",
        },
        { 'collapse_all', 'Close every directory' },
        { 'expand_all', 'Open every directory' },
    },
    tree = {
        { 'open', 'Open the diff, or open or close the directory' },
        { 'goto_file', 'Go to the first change in the file' },
        { 'open_external', 'Open the file with the system application' },
        { 'stage', 'Stage or unstage the file or directory' },
        { 'unstage', 'Unstage the file or directory' },
        { 'toggle_stage', 'Stage or unstage the file or directory' },
        { 'discard', 'Discard changes in the file' },
        { 'ignore', 'Add the untracked file to .gitignore' },
        {
            'reviewed',
            'Mark the file, directory or selected rows reviewed, go to the next file',
            { 'n', 'x' },
        },
        { 'unreviewed', 'Remove the reviewed mark' },
        { 'base', 'Pick what the review compares with' },
        { 'mode', 'Toggle one file or all files' },
        { 'layout', 'Switch between side by side and unified' },
        { 'wrap', 'Toggle wrapping long lines' },
        { 'counts', 'Toggle the line counts in the tree' },
        { 'staged', 'Toggle all working changes or only the staged ones' },
        { 'annotate_file', 'Annotate the file' },
        { 'yank', "Copy the file's annotations" },
        { 'yank_all', 'Copy all annotations' },
        { 'hand_back', HAND_BACK },
        { 'collapse', "Close the directory, or the file's directory" },
        { 'expand', 'Open the directory' },
        {
            'toggle_fold',
            "Toggle the directory, or close the file's directory",
        },
        { 'collapse_all', 'Close every directory' },
        { 'expand_all', 'Open every directory' },
        { 'close', 'Close' },
        { 'help', 'Show the keys' },
        { 'scroll_down', 'Scroll the diff down' },
        { 'scroll_up', 'Scroll the diff up' },
    },
    diff = {
        { 'next_hunk', 'Next change' },
        { 'prev_hunk', 'Previous change' },
        { 'next_annotation', 'Next annotation' },
        { 'prev_annotation', 'Previous annotation' },
        { 'next_file', 'Next file' },
        { 'prev_file', 'Previous file' },
        { 'stage', 'Stage the hunk or the selected lines', { 'n', 'x' } },
        { 'unstage', 'Unstage the hunk or the selected lines', { 'n', 'x' } },
        {
            'toggle_stage',
            'Stage or unstage the hunk or the selected lines',
            { 'n', 'x' },
        },
        { 'annotate', 'Annotate the line or range', { 'n', 'x' } },
        { 'annotate_file', 'Annotate the file' },
        { 'edit', 'Edit the annotation' },
        { 'delete', 'Delete the annotation' },
        { 'expand', 'Expand the collapsed file or hidden context' },
        { 'goto_file', 'Go to the line in the file' },
        { 'open_external', 'Open the file with the system application' },
        { 'reviewed', 'Mark reviewed and go to the next file' },
        { 'unreviewed', 'Remove the reviewed mark' },
        { 'mode', 'Toggle one file or all files' },
        { 'layout', 'Switch between side by side and unified' },
        { 'wrap', 'Toggle wrapping long lines' },
        { 'yank', 'Copy the annotation or file' },
        { 'yank_all', 'Copy all annotations' },
        { 'hand_back', HAND_BACK },
        { 'focus_drawer', 'Focus the drawer or the file tree' },
        { 'close', 'Close' },
        { 'help', 'Show the keys' },
    },
    annotate = {
        { 'jump', 'Jump to the annotation' },
        { 'yank', 'Copy the annotation or file' },
        { 'yank_all', 'Copy all annotations' },
        { 'hand_back', HAND_BACK },
        { 'delete', 'Delete the annotation' },
        { 'edit', 'Edit the annotation' },
        { 'focus_drawer', 'Focus the file tree' },
        { 'close', 'Close' },
        { 'help', 'Show the keys' },
    },
    annotation = {
        { 'save', 'Save the annotation and close the float', { 'n', 'i' } },
        { 'toggle', 'Toggle the draft', { 'n', 'i' } },
        { 'cancel', 'Cancel', { 'n', 'i' } },
        { 'close', 'Close' },
    },
    help = {
        { 'close', 'Close' },
    },
    commits = {
        {
            'open',
            "Open the commit's files, the selection's, or go to the diff",
            { 'n', 'x' },
        },
        {
            'review',
            'Review from the commit, or the oldest selected one',
            { 'n', 'x' },
        },
        { 'layout', 'Switch between side by side and unified' },
        { 'wrap', 'Toggle wrapping long lines' },
        { 'counts', 'Toggle the line counts in the tree' },
        { 'collapse', "Close the directory, or the file's directory" },
        { 'expand', 'Open the directory' },
        {
            'toggle_fold',
            "Toggle the directory, or close the file's directory",
        },
        { 'collapse_all', 'Close every directory' },
        { 'expand_all', 'Open every directory' },
        { 'close', 'Back to the commits, or close' },
        { 'help', 'Show the keys' },
        { 'scroll_down', 'Scroll the summary or the diff down' },
        { 'scroll_up', 'Scroll the summary or the diff up' },
    },
    picker = {
        { 'pick', 'Pick the item' },
        { 'close', 'Close without picking' },
    },
}

--- Every action of `view`, in help order.
---@param view IterView
---@return string[]
function M.actions(view)
    return vim.tbl_map(function(spec)
        return spec[1]
    end, ACTIONS[view])
end

--- The actions of `view` that have a handler and at least one key, in help
--- order.
---@param view IterView
---@param keys table<string, string[]> resolved keys of the view
---@param handlers table<string, fun()>
---@return IterKeymapEntry[]
function M.list(view, keys, handlers)
    local entries = {}

    for _, spec in ipairs(ACTIONS[view]) do
        local action, desc = spec[1], spec[2]
        local lhs = keys[action] or {}

        if handlers[action] ~= nil and #lhs > 0 then
            table.insert(entries, {
                action = action,
                lhs = lhs,
                desc = desc,
                modes = spec[3] or { 'n' },
            })
        end
    end

    return entries
end

--- Map the keys of every handled action of `view` on `buf`.
---@param buf integer
---@param view IterView
---@param keys table<string, string[]> resolved keys of the view
---@param handlers table<string, fun()>
function M.attach(buf, view, keys, handlers)
    for _, entry in ipairs(M.list(view, keys, handlers)) do
        for _, lhs in ipairs(entry.lhs) do
            vim.keymap.set(entry.modes, lhs, handlers[entry.action], {
                buffer = buf,
                desc = entry.desc,
                silent = true,
                nowait = true,
            })
        end
    end
end

return M
