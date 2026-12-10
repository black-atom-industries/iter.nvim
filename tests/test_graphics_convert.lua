local convert = require('iter.graphics.convert')
local png = require('iter.graphics.png')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local LOG = vim.fs.joinpath(vim.env.ITER_TEST_HOME, 'converter.log')
local JPEG = '\255\216\255\224 a jpeg of its own'
local TIMEOUT = convert.TIMEOUT
local finished = 0

convert.subscribe(function()
    finished = finished + 1
end)

---@param name string
---@return string
local function fixture(name)
    local fd = assert(io.open('tests/fixtures/images/' .. name, 'rb'))
    local bytes = fd:read('*a')

    fd:close()

    return bytes
end

--- The converter calls the fakes in tests/bin logged.
---@return string[]
local function calls()
    return vim.fn.filereadable(LOG) == 1 and vim.fn.readfile(LOG) or {}
end

--- Convert `bytes` and wait for the conversion to end.
---@param bytes string
---@return string? png
local function converted(bytes)
    local before = finished
    local _, waiting = convert.png(bytes, 'jpeg')

    eq(waiting, true)
    vim.wait(5000, function()
        local _, still = convert.png(bytes, 'jpeg')
        return finished > before or not still
    end, 10)

    return (convert.png(bytes, 'jpeg'))
end

local T = new_set({
    hooks = {
        pre_case = function()
            convert.PROGRAMS = { 'magick', 'sips' }
            convert.TIMEOUT = TIMEOUT
            convert.reset()
            vim.fn.delete(convert.dir(), 'rf')
            vim.fn.delete(LOG)
            vim.env.ITER_TEST_CONVERT_FAIL = nil
            vim.env.ITER_TEST_CONVERT_HANG = nil
        end,
    },
})

T['converters()'] = new_set()

T['converters()']['takes magick before sips'] = function()
    eq(convert.converters(), { 'magick', 'sips' })
    eq(convert.converter(), 'magick')
end

T['converters()']['takes sips without magick'] = function()
    convert.PROGRAMS = { 'missing-converter', 'sips' }
    convert.reset()

    eq(convert.converters(), { 'sips' })
    eq(convert.converter(), 'sips')
end

T['converters()']['are none without one'] = function()
    convert.PROGRAMS = { 'missing-converter' }
    convert.reset()

    eq(convert.converters(), {})
    eq(convert.converter(), nil)
end

T['converters()']['are looked for once per session'] = function()
    eq(convert.converter(), 'magick')

    convert.PROGRAMS = {}

    eq(convert.converter(), 'magick')
end

T['png()'] = new_set()

T['png()']['converts the first frame through magick, by the coder of its format'] = function()
    local result = converted(JPEG)
    local log = calls()
    local pid = vim.fn.getpid()

    eq(result, fixture('sample.png'))
    eq(#log, 1)
    eq(
        log[1]:match(
            '^magick %-limit area 128MP %-limit disk 1GiB jpeg:%S+%.'
                .. pid
                .. '%.source%.jpeg%[0%] png:%S+%.'
                .. pid
                .. '%.part%.png$'
        ) ~= nil,
        true
    )
end

T['png()']['converts through sips'] = function()
    convert.PROGRAMS = { 'sips' }
    convert.reset()

    eq(converted(JPEG), fixture('sample.png'))
    eq(
        calls()[1]:match(
            '^sips %-s format png %S+%.source%.jpeg %-%-out %S+%.part%.png$'
        ) ~= nil,
        true
    )
end

T['png()']['gives sips its go when magick fails'] = function()
    vim.env.ITER_TEST_CONVERT_FAIL = 'magick'

    eq(converted(JPEG), fixture('sample.png'))
    eq(
        vim.tbl_map(function(call)
            return call:match('^%S+')
        end, calls()),
        { 'magick', 'sips' }
    )
end

T['png()']['takes a timeout as a failure'] = function()
    convert.TIMEOUT = 200
    vim.env.ITER_TEST_CONVERT_HANG = 'magick'

    eq(converted(JPEG), fixture('sample.png'))
    eq(#calls(), 2)
end

T['png()']['takes a converted version from the cache'] = function()
    converted(JPEG)
    convert.reset()

    local result, waiting = convert.png(JPEG, 'jpeg', convert.key(JPEG))

    eq(result, fixture('sample.png'))
    eq(waiting, false)
    eq(#calls(), 1)
end

T['png()']['keeps only the PNG file in the cache'] = function()
    converted(JPEG)

    eq(vim.fn.readdir(convert.dir()), { convert.key(JPEG) .. '.png' })
end

T['png()']['a version every converter fails on stays failed, quietly'] = function()
    vim.env.ITER_TEST_CONVERT_FAIL = 'magick sips'

    local before = finished

    eq(converted(JPEG), nil)
    eq(finished, before)
    eq({ convert.png(JPEG, 'jpeg') }, { nil, false })
    eq(#calls(), 2)
    eq(vim.fn.readdir(convert.dir()), {})
end

T['png()']['a cache directory it cannot make fails the version'] = function()
    local parent = vim.fs.dirname(convert.dir())

    vim.fn.delete(parent, 'rf')
    vim.fn.writefile({}, parent)

    local ok, result = pcall(function()
        return { convert.png(JPEG, 'jpeg') }
    end)

    vim.fn.delete(parent)

    eq({ ok, result }, { true, { nil, false } })
    eq(calls(), {})
end

T['png()']['without a converter nothing converts'] = function()
    convert.PROGRAMS = {}
    convert.reset()

    eq({ convert.png(JPEG, 'jpeg') }, { nil, false })
    eq(calls(), {})
end

T['png()']['a PNG file over max fails the version unread'] = function()
    local before = finished
    local size = #fixture('sample.png')

    convert.png(JPEG, 'jpeg', nil, size - 1)
    vim.wait(5000, function()
        return not select(2, convert.png(JPEG, 'jpeg', nil, size - 1))
    end, 10)

    eq(finished, before)
    eq(#calls(), 2)
    eq(vim.fn.readdir(convert.dir()), {})
end

T['png()']['a cached PNG file over max stays unread'] = function()
    converted(JPEG)

    eq({ convert.png(JPEG, 'jpeg', nil, 10) }, { nil, false })
    eq(#calls(), 1)
end

T['png()']['a converted file is a PNG file'] = function()
    eq(png.size(converted(JPEG) or ''), { width = 480, height = 320 })
end

return T
