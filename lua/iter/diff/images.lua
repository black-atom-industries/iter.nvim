--- The images of one view's binary files: which versions are images, as PNG
--- files or converted to them, how many cells each takes, and their
--- placeholders as overlays on the image rows, so they scroll and clip with
--- the buffer. Each image shown holds an image id; its bytes go to the
--- terminal again only when they change, and other cells only place it anew.

local convert = require('iter.graphics.convert')
local graphics = require('iter.graphics')
local png = require('iter.graphics.png')
local protocol = require('iter.graphics.protocol')

local NS = vim.api.nvim_create_namespace('iter.diff.images')

---@class IterDiffImageSent
---@field id integer
---@field image IterDiffImage
---@field cols integer
---@field rows integer
---@field lines string[] placeholder text per cell row

---@class IterDiffImages
---@field sent table<string, IterDiffImageSent> by `section key \0 side`
local Images = {}
Images.__index = Images

--- Versions larger than this stay `binary`, as the bytes go to the terminal
--- whole on the main thread.
Images.MAX_BYTES = 16 * 1024 * 1024

--- Rows of the window an image leaves to the header and its label.
Images.SPARE_ROWS = 2

--- The image format of each extension, in lower case, whose versions can be
--- images. A version is read only when its path has one, and is an image only
--- when its bytes are one too. Every format but PNG needs a converter. SVG
--- stays out: a converter would render what the reviewed repo puts in it,
--- local files and remote URLs included.
Images.EXTENSIONS = {
    png = 'png',
    jpg = 'jpeg',
    jpeg = 'jpeg',
    gif = 'gif',
    webp = 'webp',
}

--- The image format `head`, the start of a version, has by its signature;
--- nil for none.
---@param head string
---@return 'png'|'jpeg'|'gif'|'webp'?
function Images.format(head)
    if png.is_png(head) then
        return 'png'
    elseif head:sub(1, 3) == '\255\216\255' then
        return 'jpeg'
    elseif head:sub(1, 4) == 'GIF8' then
        return 'gif'
    elseif head:sub(1, 4) == 'RIFF' and head:sub(9, 12) == 'WEBP' then
        return 'webp'
    end

    return nil
end

--- Whether the versions of `path` can be images.
---@param path string
---@return boolean
local function image_path(path)
    local extension = (path:match('%.([^./]+)$') or ''):lower()
    local format = Images.EXTENSIONS[extension]

    return format == 'png' or (format ~= nil and convert.converter() ~= nil)
end

--- The image of version `source`, a PNG file or one converted to it; nil when
--- it is none or larger than `MAX_BYTES`, and while it converts, with
--- `waiting` true.
---@param source IterImageSource
---@return IterDiffImage? image
---@return boolean waiting
local function version_image(source)
    ---@type string?
    local bytes = source.data
    local waiting = false

    if source.format ~= 'png' then
        bytes, waiting = convert.png(
            source.data,
            source.format,
            source.key,
            Images.MAX_BYTES
        )
    end

    local size = bytes and png.size(bytes)

    if bytes == nil or size == nil then
        return nil, waiting
    end

    return { data = bytes, width = size.width, height = size.height }, false
end

--- The versions of `file` that are images, read once per file; nil for a file
--- without one. A version that converts joins once its PNG file is there.
---@param file IterFileDiff
---@return IterImageSides?
function Images.load(file)
    if file.code == 'U' then
        return nil
    end

    if file.images == nil and file.binary and file.read_bytes ~= nil then
        local old = image_path(file.orig_path or file.path)
        local new = image_path(file.path)
        local bytes = (old or new)
                and file.read_bytes({
                    max = Images.MAX_BYTES,
                    old = old,
                    new = new,
                    accept = function(head)
                        return Images.format(head) ~= nil
                    end,
                })
            or {}

        file.images = {}
        file.image_sources = {}

        for _, side in ipairs({ 'old', 'new' }) do
            local data = bytes[side]
            local format = data and Images.format(data:sub(1, 32))

            if data and format then
                file.image_sources[side] = {
                    data = data,
                    format = format,
                    key = format ~= 'png' and convert.key(data) or nil,
                }
            end
        end
    end

    local images, sources = file.images, file.image_sources

    if images and sources ~= nil then
        for side, source in pairs(sources) do
            local found, waiting = version_image(source)

            images[side] = found

            if not waiting then
                sources[side] = nil
            end
        end

        if next(images) == nil and next(sources) == nil then
            file.images = false
        end
    end

    return file.images and next(file.images) ~= nil and file.images or nil
end

--- The cells each image of `file` takes in `room`, the text area of its side
--- by side, less the rows of the header and the label; nil when `file` has no
--- image. Reads the file's bytes the first time.
---@param file IterFileDiff
---@param room { old: { cols: integer, rows: integer }, new: { cols: integer, rows: integer } }
---@return IterImageCellSides?
function Images.cells(file, room)
    local images = Images.load(file)

    if images == nil then
        return nil
    end

    local cell = graphics.cell_size()
    local cells = {}

    for side, image in pairs(images) do
        local space = room[side]

        cells[side] = graphics.fit(image, {
            cols = space.cols,
            rows = math.max(1, space.rows - Images.SPARE_ROWS),
        }, cell)
    end

    return cells
end

---@return IterDiffImages
function Images.new()
    return setmetatable({ sent = {} }, Images)
end

---@param id integer
---@return string
local function group(id)
    return 'IterImage' .. id
end

--- Give each image's placeholder group its id as the foreground, again after
--- a colorscheme cleared it.
function Images:apply_highlights()
    for _, sent in pairs(self.sent) do
        local name = group(sent.id)

        if vim.api.nvim_get_hl(0, { name = name }).fg ~= sent.id then
            vim.api.nvim_set_hl(0, name, { fg = sent.id, nocombine = true })
        end
    end
end

--- Send the image of `key` unless the terminal has it in these cells.
---@param key string
---@param image IterDiffImage
---@param cells IterImageCells
---@return IterDiffImageSent
function Images:send(key, image, cells)
    local sent = self.sent[key]

    if
        sent ~= nil
        and sent.image.data == image.data
        and sent.cols == cells.cols
        and sent.rows == cells.rows
    then
        return sent
    end

    local held = sent ~= nil and sent.image.data == image.data

    sent = {
        id = sent and sent.id or graphics.take_id(),
        image = image,
        cols = cells.cols,
        rows = cells.rows,
        lines = protocol.placeholders(cells.cols, cells.rows),
    }
    self.sent[key] = sent

    -- The terminal already holds these bytes under this id.
    if held then
        graphics.send(protocol.replace(sent))
    else
        graphics.send(protocol.transmit_png({
            id = sent.id,
            cols = sent.cols,
            rows = sent.rows,
            data = image.data,
        }))
    end

    return sent
end

--- Free the image of `key`.
---@param key string
function Images:drop(key)
    local sent = self.sent[key]

    if sent == nil then
        return
    end

    if graphics.on() then
        graphics.send(protocol.delete(sent.id))
    end

    graphics.release_id(sent.id)
    self.sent[key] = nil
end

--- Overlay the image rows of `doc` in `panes` with their placeholders,
--- sending what the terminal lacks and freeing the images no row shows.
---@param doc IterDocument
---@param panes { buf: integer, rows: IterDocRow[] }[]
function Images:place(doc, panes)
    local shown = {}

    for _, pane in ipairs(panes) do
        vim.api.nvim_buf_clear_namespace(pane.buf, NS, 0, -1)

        for lnum, row in ipairs(pane.rows) do
            local line = row.cell ~= nil and doc.lines[lnum]
            local section = line and doc.sections[line.section]
            local file = section and section.file
            local images = file and file.images
            local image = images and images[row.side]
            local cells = file
                and file.image_cells
                and file.image_cells[row.side]

            if image and cells and section then
                local key = section.key .. '\0' .. row.side
                local sent = self:send(key, image, cells)

                shown[key] = true
                vim.api.nvim_buf_set_extmark(pane.buf, NS, lnum - 1, 0, {
                    virt_text = { { sent.lines[row.cell], group(sent.id) } },
                    virt_text_pos = 'overlay',
                })
            end
        end
    end

    for key in pairs(self.sent) do
        if not shown[key] then
            self:drop(key)
        end
    end

    self:apply_highlights()
end

--- Free every image.
function Images:close()
    for key in pairs(self.sent) do
        self:drop(key)
    end
end

return Images
