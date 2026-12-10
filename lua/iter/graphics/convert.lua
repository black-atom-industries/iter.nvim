--- Image files the terminal can't take as they are, turned into PNG files by
--- the programs of `M.PROGRAMS` that are executable, in that order (ADR 14).
--- A conversion runs in the background, once per version: its PNG lands in
--- the cache directory under the hash of the source bytes, and a version that
--- every program fails on stays failed for the session. `subscribe` hears
--- every finished one.

local log = require('iter.log')
local png = require('iter.graphics.png')

local M = {}

--- The converters, in the order they are tried.
M.PROGRAMS = { 'magick', 'sips' }

--- Milliseconds a converter gets before it counts as failed.
M.TIMEOUT = 30000

---@type string[]?
local found
---@type table<string, true>
local converting = {}
---@type table<string, true>
local failed = {}
---@type fun()[]
local listeners = {}

--- The converters of this session that are executable, looked for once.
---@return string[]
function M.converters()
    if found == nil then
        found = vim.tbl_filter(function(program)
            return vim.fn.executable(program) == 1
        end, M.PROGRAMS)
    end

    return found
end

--- The first converter of this session; nil when none is executable.
---@return string?
function M.converter()
    return M.converters()[1]
end

--- Look for the converters again and forget failed conversions.
function M.reset()
    found = nil
    failed = {}
end

--- Where the converted PNG files live.
---@return string
function M.dir()
    return vim.fs.joinpath(vim.fn.stdpath('cache'), 'iter', 'images')
end

--- The key of image `bytes` in the cache.
---@param bytes string
---@return string
function M.key(bytes)
    return vim.fn.sha256(bytes)
end

--- Hear every conversion that finishes with a PNG file.
---@param listener fun()
function M.subscribe(listener)
    table.insert(listeners, listener)
end

--- The bytes of `path`, only its first `count` when given; nil when it is
--- missing or has more than `max` bytes, which then stay unread.
---@param path string
---@param max? integer
---@param count? integer
---@return string?
local function read(path, max, count)
    local stat = vim.uv.fs_stat(path)

    if stat == nil or (max ~= nil and stat.size > max) then
        return nil
    end

    local fd = io.open(path, 'rb')

    if fd == nil then
        return nil
    end

    local bytes = fd:read(count or '*a')

    fd:close()

    return bytes
end

---@param program string
---@param format string
---@param source string
---@param target string
---@return string[]
local function command(program, format, source, target)
    if program == 'sips' then
        return { 'sips', '-s', 'format', 'png', source, '--out', target }
    end

    -- The file comes from the reviewed repo: the limits bound what it can
    -- cost, and the coder prefix keeps magick from choosing a coder by the
    -- content. `[0]` is the first frame of an animation.
    return {
        program,
        '-limit',
        'area',
        '128MP',
        '-limit',
        'disk',
        '1GiB',
        format .. ':' .. source .. '[0]',
        'png:' .. target,
    }
end

---@param key string
---@param ok boolean
---@param reason? string
local function finish(key, ok, reason)
    converting[key] = nil

    if not ok then
        failed[key] = true
        log.warn(
            'image conversion failed for ' .. key .. ': ' .. (reason or '')
        )
        return
    end

    for _, listener in ipairs(listeners) do
        listener()
    end
end

---@class IterConversion
---@field key string
---@field format string
---@field source string
---@field part string
---@field target string
---@field max? integer

--- Run the converters from the `index`th on, until one makes a PNG file of
--- at most `job.max` bytes.
---@param job IterConversion
---@param index integer
local function attempt(job, index)
    local program = M.converters()[index]

    ---@param reason string
    local function next_one(reason)
        os.remove(job.part)

        if M.converters()[index + 1] ~= nil then
            log.warn(program .. ' failed on ' .. job.key .. ': ' .. reason)
            attempt(job, index + 1)
        else
            os.remove(job.source)
            finish(job.key, false, reason)
        end
    end

    local ok, err = pcall(
        vim.system,
        command(program, job.format, job.source, job.part),
        { text = true, timeout = M.TIMEOUT },
        vim.schedule_wrap(function(out)
            local head = out.code == 0 and read(job.part, job.max, 24)

            if not head or png.size(head) == nil then
                local reason = vim.trim(out.stderr or '')

                next_one(reason ~= '' and reason or ('exit ' .. out.code))
                return
            end

            os.remove(job.source)

            local renamed, reason = os.rename(job.part, job.target)

            if renamed == nil then
                os.remove(job.part)
            end

            finish(job.key, renamed ~= nil, reason)
        end)
    )

    if not ok then
        next_one(tostring(err))
    end
end

--- The PNG file of image `bytes` in `format` (`jpeg`, `gif` or `webp`), from
--- the cache; nil while it converts, with `waiting` true, once converting
--- failed, for a PNG file of more than `max` bytes, and without a converter.
--- The first call for a version starts its conversion.
---@param bytes string
---@param format string
---@param key? string `M.key(bytes)`
---@param max? integer
---@return string? png
---@return boolean waiting
function M.png(bytes, format, key, max)
    key = key or M.key(bytes)

    local dir = M.dir()
    local target = vim.fs.joinpath(dir, key .. '.png')
    local stat = vim.uv.fs_stat(target)
    local cached = stat ~= nil and read(target, max)

    if cached then
        return cached, false
    elseif stat ~= nil or failed[key] then
        return nil, false
    elseif converting[key] then
        return nil, true
    elseif M.converter() == nil then
        return nil, false
    end

    -- Another Neovim may convert the same bytes at the same time.
    local temp = vim.fs.joinpath(dir, key .. '.' .. vim.fn.getpid())
    local source = temp .. '.source.' .. format
    local made, mkdir_err = pcall(vim.fn.mkdir, dir, 'p')
    local fd, open_err

    if made then
        fd, open_err = io.open(source, 'wb')
    end

    if not fd then
        finish(
            key,
            false,
            'cannot write ' .. source .. ': ' .. tostring(open_err or mkdir_err)
        )
        return nil, false
    end

    fd:write(bytes)
    fd:close()

    converting[key] = true
    attempt({
        key = key,
        format = format,
        source = source,
        part = temp .. '.part.png',
        target = target,
        max = max,
    }, 1)

    return nil, converting[key] ~= nil
end

return M
