local M = {}

---@param win integer?
---@return boolean
function M.is_valid_win(win)
    return type(win) == 'number' and win > 0 and vim.api.nvim_win_is_valid(win)
end

--- A valid window that is not a float.
---@param win integer?
---@return boolean
function M.is_normal_win(win)
    return M.is_valid_win(win)
        and vim.api.nvim_win_get_config(win --[[@as integer]]).relative
            == ''
end

--- A key that changes whenever the file at `path` is written: mtime, ctime,
--- inode and size. A write through a rename changes the inode even within
--- one mtime tick.
---@param path string
---@return string? stat nil when the file is missing
function M.stat_key(path)
    local stat = vim.uv.fs_stat(path)

    if stat == nil then
        return nil
    end

    return string.format(
        '%d.%d:%d.%d:%d:%d',
        stat.mtime.sec,
        stat.mtime.nsec,
        stat.ctime.sec,
        stat.ctime.nsec,
        stat.ino,
        stat.size
    )
end

--- Name `buf` `name`. Another buffer of that name that is unloaded or not
--- one of iter's own is wiped first; one of iter's own keeps it, and `buf`
--- its own name. A rename leaves no buffer of the old name behind, though
--- `nvim_buf_set_name` makes one.
---@param buf integer
---@param name string
function M.name_buf(buf, name)
    local old = vim.api.nvim_buf_get_name(buf)

    if old == name then
        return
    end

    local other = -1

    for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if b ~= buf and vim.api.nvim_buf_get_name(b) == name then
            other = b
        end
    end

    if other > 0 and other ~= buf then
        if
            vim.api.nvim_buf_is_loaded(other)
            and require('iter.uri').owned(other)
        then
            return
        end

        vim.api.nvim_buf_delete(other, { force = true })
    end

    local last = vim.fn.bufnr('$')

    vim.api.nvim_buf_set_name(buf, name)

    for alt = last + 1, vim.fn.bufnr('$') do
        if
            vim.api.nvim_buf_is_valid(alt)
            and vim.api.nvim_buf_get_name(alt) == old
        then
            vim.api.nvim_buf_delete(alt, { force = true })
        end
    end
end

--- A notice to the user, also written to the iter log.
---@param message string
---@param level integer
function M.notify(message, level)
    local log = require('iter.log')

    if level == vim.log.levels.ERROR then
        log.error(message)
    elseif level == vim.log.levels.WARN then
        log.warn(message)
    else
        log.info(message)
    end

    vim.notify('[iter] ' .. message, level, { title = 'iter' })
end

--- Fire the `User` autocmd `pattern` with `data`.
---@param pattern string
---@param data table
function M.emit(pattern, data)
    vim.api.nvim_exec_autocmds(
        'User',
        { pattern = pattern, data = data, modeline = false }
    )
end

--- Tell the user about something they can act on: an action that doesn't
--- apply where it was asked, or a state iter worked around.
---@param message string
function M.warn(message)
    M.notify(message, vim.log.levels.WARN)
end

--- Tell the user that what they asked for failed: a git command, a read
--- or a write. `fallback` stands in for an empty `message`.
---@param message string?
---@param fallback? string
function M.error(message, fallback)
    if message == nil or message == '' then
        message = fallback or ''
    end

    M.notify(message, vim.log.levels.ERROR)
end

--- With 'nohidden' a modified buffer can't leave its window (E37). False,
--- with a warning, when `buf` is such a buffer and `path` is not its file.
---@param buf? integer
---@param path? string file the window would switch to
---@return boolean
function M.can_leave(buf, path)
    if
        not vim.o.hidden
        and buf ~= nil
        and vim.api.nvim_buf_is_valid(buf)
        and vim.bo[buf].modified
        and vim.api.nvim_buf_get_name(buf) ~= path
    then
        M.warn('The pane has unsaved changes')
        return false
    end

    return true
end

--- Edit `path`, an absolute file path, in the current window, at `line`
--- when given. When the window already shows `path` only the cursor moves,
--- so a modified buffer stays as it is.
---@param path string
---@param line? integer
---@param name? string what the error names, the basename by default
---@param col? integer 0-based byte column, clamped to the line
---@return boolean ok
function M.edit_at(path, line, name, col)
    local current = vim.api.nvim_buf_get_name(0)
    local shown = current ~= ''
        and vim.fn.resolve(current) == vim.fn.resolve(path)
    local ok, err = true, nil

    if not shown then
        ok, err = pcall(vim.cmd.edit, vim.fn.fnameescape(path))
    end

    if not ok then
        M.error(
            tostring(err),
            'Cannot open ' .. (name or vim.fs.basename(path))
        )
        return false
    end

    if line ~= nil then
        line = math.max(1, math.min(line, vim.api.nvim_buf_line_count(0)))
        local text = vim.api.nvim_buf_get_lines(0, line - 1, line, false)[1]

        vim.api.nvim_win_set_cursor(
            0,
            { line, math.min(col or 0, math.max(0, #text - 1)) }
        )
    end

    return true
end

--- Open `rel`, a path of the repository at `root`, with the system's default
--- application. A deleted path warns.
---@param root string
---@param rel string
function M.open_external(root, rel)
    local path = vim.fs.joinpath(root, rel)

    if vim.uv.fs_stat(path) == nil then
        M.warn(rel .. ' is deleted')
        return
    end

    vim.ui.open(path)
end

return M
