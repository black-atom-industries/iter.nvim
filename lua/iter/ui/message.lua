--- The commit message an agent asks the user to approve with the staged
--- changes: an editable buffer in a window above the diff. The text it was
--- given stays beside it, so the review can tell and hand back an edit.

local util = require('iter.util')

local M = {}

---@class IterMessageOptions
---@field on_edit fun() after the message became an edited one, or stopped being one

---@class IterMessage
---@field buf integer
---@field win? integer the window, while it shows
---@field given string the message as the agent wrote it
---@field was_edited boolean `edited()` had a text when last looked at
---@field dismissed boolean the user closed the window; it stays closed until another message comes
---@field fitted? integer the rows the message needed when the window was last fitted
---@field fitted_lines? integer the editor's rows then
---@field group integer
---@field on_edit fun()
local Message = {}
Message.__index = Message

local WINOPTS = {
    number = false,
    relativenumber = false,
    signcolumn = 'no',
    foldcolumn = '0',
    statuscolumn = ' ',
    list = false,
    cursorline = false,
    wrap = true,
    linebreak = true,
    breakindent = true,
    winfixheight = true,
    -- A file opened from here would take the message's place.
    winfixbuf = true,
    winhighlight = 'WinBar:IterDrawerHeader,WinBarNC:IterDrawerHeader',
}

--- `text` without the blank lines and spaces git strips at its end.
---@param text string
---@return string
local function trimmed(text)
    return (text:gsub('\r\n?', '\n'):gsub('%s+$', ''))
end

---@param opts IterMessageOptions
---@return IterMessage
function M.new(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.on_edit', opts.on_edit, 'function')

    local buf = vim.api.nvim_create_buf(false, true)

    vim.bo[buf].bufhidden = 'hide'
    vim.bo[buf].filetype = 'gitcommit'

    local self = setmetatable({
        buf = buf,
        given = '',
        was_edited = false,
        dismissed = false,
        group = vim.api.nvim_create_augroup(
            'iter.message.' .. buf,
            { clear = true }
        ),
        on_edit = opts.on_edit,
    }, Message)

    vim.api.nvim_create_autocmd(
        { 'TextChanged', 'TextChangedI', 'TextChangedP' },
        {
            group = self.group,
            buffer = buf,
            callback = function()
                self:changed()
            end,
        }
    )
    -- Configs that draw a winbar of their own clear it in windows without a
    -- file.
    vim.api.nvim_create_autocmd('OptionSet', {
        group = self.group,
        pattern = 'winbar',
        callback = function()
            vim.schedule(function()
                self:label()
            end)
        end,
    })

    return self
end

---@return boolean
function Message:is_open()
    return util.is_valid_win(self.win)
end

--- The message when the user changed it, nil while it is the agent's or
--- empty.
---@return string?
function Message:edited()
    local text = trimmed(
        table.concat(vim.api.nvim_buf_get_lines(self.buf, 0, -1, false), '\n')
    )

    return text ~= '' and text ~= self.given and text or nil
end

--- Name the window, and say when the message is an edited one.
function Message:label()
    local winbar = '%#IterDrawerTitle# Commit message%*%='
        .. (self.was_edited and '%#IterDrawerCount#edited %*' or '')

    if self:is_open() and vim.wo[self.win].winbar ~= winbar then
        vim.api.nvim_set_option_value(
            'winbar',
            winbar,
            { scope = 'local', win = self.win }
        )
    end
end

--- After the text changed: the window's height, its label, and `on_edit`.
function Message:changed()
    self:fit()

    local edited = self:edited() ~= nil

    if edited ~= self.was_edited then
        self.was_edited = edited
        self:label()
        self.on_edit()
    end
end

--- Show `text`, the agent's message, in place of the one before and what
--- the user made of it. The same message again changes nothing.
---@param text string
function Message:set(text)
    vim.validate('text', text, 'string')

    text = trimmed(text)

    if text == self.given then
        return
    end

    self.given = text
    self.dismissed = false

    -- Without undo, which would bring the message before back.
    local undolevels = vim.bo[self.buf].undolevels

    vim.bo[self.buf].undolevels = -1
    vim.api.nvim_buf_set_lines(
        self.buf,
        0,
        -1,
        false,
        vim.split(text, '\n', { plain = true })
    )
    vim.bo[self.buf].undolevels = undolevels
    self:changed()
end

--- Fit the window to the message, up to a third of the rows it shares with
--- the diff below; a longer one scrolls. A height the user sets stays until
--- the message needs another number of rows or the editor's height changes.
function Message:fit()
    if not self:is_open() then
        return
    end

    local rows = vim.api.nvim_win_text_height(self.win, {}).all

    if rows == self.fitted and vim.o.lines == self.fitted_lines then
        return
    end

    self.fitted, self.fitted_lines = rows, vim.o.lines
    -- The winbar takes a row of the window.
    vim.api.nvim_win_set_height(
        self.win,
        math.min(rows + 1, math.max(3, math.floor(vim.o.lines / 3)))
    )
end

--- Open the window above `below`, without the focus.
---@param below integer the diff's window
function Message:open(below)
    vim.validate('below', below, 'number')

    if self:is_open() then
        return
    end

    local win = vim.api.nvim_open_win(self.buf, false, {
        split = 'above',
        win = below,
    })

    self.win = win
    self.fitted = nil

    for name, value in pairs(WINOPTS) do
        vim.api.nvim_set_option_value(
            name,
            value,
            { scope = 'local', win = win }
        )
    end

    -- A new window copies the jumplist of the window it opens from.
    vim.api.nvim_win_call(win, function()
        vim.cmd.clearjumps()
    end)
    vim.api.nvim_create_autocmd('WinClosed', {
        group = self.group,
        pattern = tostring(win),
        once = true,
        callback = function()
            if self.win == win then
                self.win = nil
                self.dismissed = true
            end
        end,
    })

    self:label()
    self:fit()
end

--- Close the window and keep the message with the user's changes.
function Message:hide()
    local win = self.win

    self.win = nil

    if util.is_valid_win(win) then
        vim.api.nvim_win_close(win --[[@as integer]], true)
    end
end

--- Close the window and drop the message.
function Message:close()
    self:hide()
    pcall(vim.api.nvim_del_augroup_by_id, self.group)

    if vim.api.nvim_buf_is_valid(self.buf) then
        vim.api.nvim_buf_delete(self.buf, { force = true })
    end
end

return M
