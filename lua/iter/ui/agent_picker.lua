--- The float `H` opens in Rex without a target: copy to the clipboard, or
--- one of the agents of the current Rex session. Each agent is one row,
--- its columns aligned: `agent · name`, folder, state, and
--- `session › tab · block`.

local float = require('iter.ui.float')
local keymap = require('iter.keymap')
local render = require('iter.ui.render')
local util = require('iter.util')

local M = {}

local COPY = 'Copy to clipboard'

-- The narrowest a folder gets when the rows don't fit the editor.
local FOLDER_MIN = 8

-- The block picked last, or COPY, for the Neovim session.
---@type string?
local last_pick

---@class IterAgentPickerOpts
---@field agents IterRexAgent[] in the picker's order
---@field root string the repository under review, which folders are shown against
---@field title string the float's title
---@field keys table<string, string[]> resolved keys of the picker view
---@field zindex integer
---@field on_pick fun(agent: IterRexAgent?) after the float closed: the agent, or nil to copy

---@class IterAgentPicker
---@field win integer
---@field buf integer
---@field group integer
local Picker = {}
Picker.__index = Picker

--- `path` against `root`: `.` for the root, `./sub` inside it, `~/…` under
--- the home folder, else whole.
---@param path? string
---@param root string
---@return string
local function folder(path, root)
    if path == nil then
        return '?'
    end

    local rel = vim.fs.relpath(root, path)

    if rel ~= nil then
        return rel == '.' and '.' or './' .. rel
    end

    local home = vim.env.HOME
    local under = home ~= nil and vim.fs.relpath(home, path) or nil

    return under ~= nil and '~/' .. under or path
end

--- `text`, or `…` and as much of its end as fits in `width` cells.
---@param text string
---@param width integer
---@return string
local function keep_end(text, width)
    if vim.fn.strdisplaywidth(text) <= width then
        return text
    end

    local chars = vim.fn.strchars(text)
    local start = 0

    while
        start < chars
        and vim.fn.strdisplaywidth(vim.fn.strcharpart(text, start))
            > width - 1
    do
        start = start + 1
    end

    return '…' .. vim.fn.strcharpart(text, start)
end

---@param text string
---@param width integer
---@return string
local function pad(text, width)
    return text .. string.rep(' ', width - vim.fn.strdisplaywidth(text))
end

--- The picker's rows: the copy row, then one row per agent with its
--- columns aligned. When the rows are wider than `room` cells, the folders
--- give way first, from the left.
---@param agents IterRexAgent[]
---@param root string
---@param room integer
---@return IterRenderLine[]
function M.lines(agents, root, room)
    vim.validate('agents', agents, 'table')
    vim.validate('root', root, 'string')
    vim.validate('room', room, 'number')

    local cells = vim.tbl_map(function(agent)
        return { agent.label, folder(agent.cwd, root), agent.state, agent.place }
    end, agents)
    local widths = { 0, 0, 0, 0 }

    for _, row in ipairs(cells) do
        for column, cell in ipairs(row) do
            widths[column] =
                math.max(widths[column], vim.fn.strdisplaywidth(cell))
        end
    end

    -- A space at each edge and two between columns.
    local wide = widths[1] + widths[2] + widths[3] + widths[4] + 8

    if wide > room then
        widths[2] = math.max(FOLDER_MIN, widths[2] - (wide - room))

        for _, row in ipairs(cells) do
            row[2] = keep_end(row[2], widths[2])
        end
    end

    local lines = { render.line(' ' .. COPY .. ' ') }

    for _, row in ipairs(cells) do
        table.insert(
            lines,
            render.chunks_line({
                { ' ' .. pad(row[1], widths[1]) .. '  ' },
                { pad(row[2], widths[2]) .. '  ', 'IterDrawerHint' },
                { pad(row[3], widths[3]) .. '  ' },
                { row[4] .. ' ', 'IterDrawerHint' },
            })
        )
    end

    return lines
end

--- The float's config: `width` by `height` in the middle of the editor.
---@param width integer
---@param height integer
---@param zindex integer
---@return vim.api.keyset.win_config
local function centered(width, height, zindex)
    width = math.min(width, vim.o.columns - 2)
    height = math.min(height, vim.o.lines - 4)

    return {
        relative = 'editor',
        row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
        col = math.max(0, math.floor((vim.o.columns - width) / 2) - 1),
        width = math.max(1, width),
        height = math.max(1, height),
        zindex = zindex,
    }
end

--- The footer: the keys that pick and close.
---@param keys table<string, string[]>
---@return [string, string][]
local function footer(keys)
    local chunks = {}

    for _, spec in ipairs({ { 'pick', 'send' }, { 'close', 'close' } }) do
        local lhs = keys[spec[1]] or {}

        if #lhs > 0 then
            table.insert(chunks, { ' ' .. lhs[1], 'IterDrawerKey' })
            table.insert(chunks, { ' ' .. spec[2] .. ' ', 'IterDrawerHint' })
        end
    end

    return chunks
end

--- Open the picker over the editor, focused, with the cursor on the agent
--- picked last, else on the first agent.
---@param opts IterAgentPickerOpts
---@return IterAgentPicker
function M.open(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.agents', opts.agents, 'table')
    vim.validate('opts.root', opts.root, 'string')
    vim.validate('opts.title', opts.title, 'string')
    vim.validate('opts.keys', opts.keys, 'table')
    vim.validate('opts.zindex', opts.zindex, 'number')
    vim.validate('opts.on_pick', opts.on_pick, 'function')

    local lines = M.lines(opts.agents, opts.root, vim.o.columns - 2)
    local width = vim.fn.strdisplaywidth(' ' .. opts.title .. ' ')

    for _, line in ipairs(lines) do
        width = math.max(width, vim.fn.strdisplaywidth(line.text))
    end

    local buf = vim.api.nvim_create_buf(false, true)

    vim.api.nvim_buf_set_lines(buf, 0, -1, false, render.text_lines(lines))
    render.apply(buf, lines)
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype = 'iterpicker'

    local function fit()
        return centered(width, #lines, opts.zindex)
    end

    local win = vim.api.nvim_open_win(
        buf,
        true,
        vim.tbl_extend('force', fit(), {
            style = 'minimal',
            border = 'rounded',
            title = ' ' .. opts.title .. ' ',
            title_pos = 'center',
            footer = footer(opts.keys),
            footer_pos = 'center',
        })
    )

    vim.wo[win][0].cursorline = true
    float.follow_resize(win, fit)

    local row = #opts.agents > 0 and 2 or 1

    for i, agent in ipairs(opts.agents) do
        if agent.block == last_pick then
            row = i + 1
        end
    end

    if last_pick == COPY then
        row = 1
    end

    vim.api.nvim_win_set_cursor(win, { row, 0 })

    local self = setmetatable({ win = win, buf = buf }, Picker)

    keymap.attach(buf, 'picker', opts.keys, {
        pick = function()
            local index = vim.api.nvim_win_get_cursor(win)[1]
            local agent = opts.agents[index - 1]

            last_pick = agent ~= nil and agent.block or COPY
            self:close()
            opts.on_pick(agent)
        end,
        close = function()
            self:close()
        end,
    })

    self.group = vim.api.nvim_create_augroup(
        'iter.agent_picker.' .. buf,
        { clear = true }
    )
    vim.api.nvim_create_autocmd('WinLeave', {
        group = self.group,
        buffer = buf,
        callback = function()
            vim.schedule(function()
                self:close()
            end)
        end,
    })

    return self
end

---@return boolean
function Picker:is_open()
    return util.is_valid_win(self.win)
end

function Picker:close()
    pcall(vim.api.nvim_del_augroup_by_id, self.group)

    if self:is_open() then
        vim.api.nvim_win_close(self.win, true)
    end
end

return M
