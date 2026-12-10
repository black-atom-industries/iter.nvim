local helpers = dofile('tests/helpers.lua')
local Images = require('iter.diff.images')
local convert = require('iter.graphics.convert')
local git = require('iter.git')
local graphics = require('iter.graphics')
local model = require('iter.diff.model')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

---@type string?
local repo

---@param name string
---@return string
local function fixture(name)
    local fd = assert(io.open('tests/fixtures/images/' .. name, 'rb'))
    local bytes = fd:read('*a')

    fd:close()

    return bytes
end

local SAMPLE = fixture('sample.png')
local TRANSPARENT = fixture('transparent.png')
local JPEG = fixture('sample.jpg')

--- A binary file of `change` whose reads return `bytes` as `git.file_bytes`
--- would, honouring the sides asked for, and count in `reads`.
---@param change { path: string, orig_path?: string, code?: string }
---@param bytes IterFileBytes
---@return IterFileDiff file
---@return IterFileBytesOptions[] reads
local function binary(change, bytes)
    local reads = {}
    local file = model.build({
        path = change.path,
        orig_path = change.orig_path,
        side = 'unstaged',
        code = change.code or 'M',
    }, {
        raw = {},
        binary = true,
        read_bytes = function(opts)
            table.insert(reads, opts)

            return {
                old = opts.old ~= false and bytes.old or nil,
                new = opts.new ~= false and bytes.new or nil,
            }
        end,
    })

    return file, reads
end

--- The images of `file` once its conversions ended.
---@param file IterFileDiff
---@return IterImageSides?
local function wait_for(file)
    vim.wait(5000, function()
        Images.load(file)
        return next(file.image_sources or {}) == nil
    end, 10)

    return Images.load(file)
end

local T = new_set({
    hooks = {
        pre_case = function()
            convert.PROGRAMS = { 'magick', 'sips' }
            convert.reset()
            vim.fn.delete(convert.dir(), 'rf')
            vim.env.ITER_TEST_CONVERT_FAIL = nil
        end,
        post_case = function()
            helpers.cleanup(repo)
            repo = nil
        end,
    },
})

T['load()'] = new_set()

T['load()']['takes the PNG versions with their pixel size'] = function()
    local file = binary({ path = 'a.png' }, { old = SAMPLE, new = TRANSPARENT })
    local images = assert(Images.load(file))

    eq(images.old.width, 480)
    eq(images.old.height, 320)
    eq(images.new.width, 320)
    eq(images.new.height, 240)
    eq(images.new.data == TRANSPARENT, true)
end

T['load()']['reads once per file'] = function()
    local file, reads = binary({ path = 'a.png' }, { new = SAMPLE })

    Images.load(file)
    Images.load(file)

    eq(#reads, 1)
end

T['load()']['asks for an image signature and the size limit'] = function()
    local file, reads = binary({ path = 'a.png' }, { new = SAMPLE })

    Images.load(file)

    eq(reads[1].max, Images.MAX_BYTES)
    eq(reads[1].accept(SAMPLE:sub(1, 32)), true)
    eq(reads[1].accept(JPEG:sub(1, 32)), true)
    eq(reads[1].accept('plain text, no image'), false)
end

T['load()']['bytes that are no image give nil'] = function()
    local file = binary({ path = 'a.png' }, { new = 'plain text, no image' })

    eq(Images.load(file), nil)
    eq(file.images, false)
end

T['load()']['a JPEG version joins once converted'] = function()
    local file = binary({ path = 'a.jpg' }, { old = SAMPLE, new = JPEG })
    local first = assert(Images.load(file))

    eq(first.old ~= nil, true)
    eq(first.new, nil)
    eq(file.image_sources.new ~= nil, true)
    eq(wait_for(file).new.width, 480)
    eq(file.image_sources, {})
end

T['load()']['without a converter only PNG paths are read'] = function()
    convert.PROGRAMS = {}
    convert.reset()

    local file, reads = binary({ path = 'a.jpg' }, { new = JPEG })

    eq(Images.load(file), nil)
    eq(#reads, 0)
    eq(file.images, false)
end

T['load()']['a failed conversion leaves the version out'] = function()
    vim.env.ITER_TEST_CONVERT_FAIL = 'magick sips'

    local file = binary({ path = 'a.webp' }, { new = fixture('sample.webp') })

    eq(Images.load(file), nil)
    eq(wait_for(file), nil)
    eq(file.images, false)
end

T['format()'] = new_set()

T['format()']['tells each format by its signature'] = function()
    for name, format in pairs({
        ['sample.png'] = 'png',
        ['sample.jpg'] = 'jpeg',
        ['sample.gif'] = 'gif',
        ['sample.webp'] = 'webp',
    }) do
        eq(Images.format(fixture(name):sub(1, 32)), format)
    end
end

T['format()']['tells no SVG'] = function()
    eq(Images.format(fixture('sample.svg'):sub(1, 32)), nil)
end

T['load()']['an SVG path is never read'] = function()
    local file, reads = binary(
        { path = 'a.svg' },
        { new = fixture('sample.svg') }
    )

    eq(Images.load(file), nil)
    eq(#reads, 0)
end

T['load()']['keeps the cache key of a version to convert'] = function()
    local file = binary({ path = 'a.jpg' }, { old = SAMPLE, new = JPEG })

    Images.load(file)

    eq(file.image_sources.new.key, convert.key(JPEG))
    eq(file.image_sources.new.format, 'jpeg')
end

T['load()']['a converted PNG over MAX_BYTES leaves its side out'] = function()
    local saved = Images.MAX_BYTES

    Images.MAX_BYTES = #SAMPLE - 1

    local file = binary({ path = 'a.jpg' }, { new = JPEG })
    local ok, images = pcall(wait_for, file)

    Images.MAX_BYTES = saved

    eq({ ok, images }, { true, nil })
    eq(file.images, false)
end

T['load()']['a conflicted file has no images'] = function()
    local file, reads = binary({ path = 'a.png', code = 'U' }, { new = SAMPLE })

    eq(Images.load(file), nil)
    eq(#reads, 0)
end

T['load()']['a path without an image extension is never read'] = function()
    local file, reads = binary({ path = 'a.bin' }, { new = SAMPLE })

    eq(Images.load(file), nil)
    eq(#reads, 0)
end

T['load()']['reads only the side whose path has an image extension'] = function()
    local file, reads = binary(
        { path = 'b.PNG', orig_path = 'a.bin', code = 'R' },
        { old = SAMPLE, new = SAMPLE }
    )
    local images = assert(Images.load(file))

    eq(reads[1].old, false)
    eq(reads[1].new, true)
    eq(images.old, nil)
    eq(images.new ~= nil, true)
end

T['load()']['a version over MAX_BYTES stays out'] = function()
    repo = helpers.create_repo({ ['keep.txt'] = { 'keep' } })

    local fd = assert(io.open(vim.fs.joinpath(repo, 'a.png'), 'wb'))

    fd:write(SAMPLE)
    fd:close()

    local change = { path = 'a.png', side = 'unstaged', code = '?' }

    ---@param max integer
    local function load(max)
        local saved = Images.MAX_BYTES

        Images.MAX_BYTES = max

        local images = Images.load(
            model.build(change, assert(git.file_diff(repo, change, {})))
        )

        Images.MAX_BYTES = saved

        return images
    end

    eq(load(#SAMPLE) ~= nil, true)
    eq(load(#SAMPLE - 1), nil)
end

local cell_size = graphics.cell_size

T['cells()'] = new_set({
    hooks = {
        pre_case = function()
            ---@diagnostic disable-next-line: duplicate-set-field
            graphics.cell_size = function()
                return { w = 10, h = 20 }
            end
        end,
        post_case = function()
            graphics.cell_size = cell_size
        end,
    },
})

local ROOM = {
    old = { cols = 100, rows = 50 },
    new = { cols = 100, rows = 50 },
}

T['cells()']['fits each side in its room'] = function()
    local file = binary({ path = 'a.png' }, { old = SAMPLE, new = TRANSPARENT })

    eq(
        Images.cells(file, {
            old = { cols = 24, rows = 50 },
            new = { cols = 100, rows = 50 },
        }),
        {
            old = { cols = 24, rows = 8 },
            new = { cols = 32, rows = 12 },
        }
    )
end

T['cells()']['leaves SPARE_ROWS of the window to the header and label'] = function()
    local file = binary({ path = 'a.png' }, { new = SAMPLE })
    local rows = 4 + Images.SPARE_ROWS

    eq(
        Images.cells(file, {
            old = ROOM.old,
            new = { cols = 100, rows = rows },
        }),
        { new = { cols = 12, rows = 4 } }
    )
end

T['cells()']['a file without images has none'] = function()
    local file = binary({ path = 'a.png' }, { new = 'not a png' })

    eq(Images.cells(file, ROOM), nil)
end

return T
