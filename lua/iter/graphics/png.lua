--- What iter reads from a PNG file without decoding it: its size, from the
--- IHDR chunk that follows the signature.

local M = {}

local SIGNATURE = '\137PNG\r\n\26\n'

---@param bytes string
---@param pos integer
---@return integer
local function uint32(bytes, pos)
    local a, b, c, d = bytes:byte(pos, pos + 3)

    return ((a * 256 + b) * 256 + c) * 256 + d
end

--- Whether `head`, the start of a file, is that of a PNG file.
---@param head string
---@return boolean
function M.is_png(head)
    return head:sub(1, #SIGNATURE) == SIGNATURE
end

--- The pixel size of the PNG file `bytes`, nil when they aren't one.
---@param bytes string
---@return { width: integer, height: integer }?
function M.size(bytes)
    if #bytes < 24 or not M.is_png(bytes) then
        return nil
    end

    if bytes:sub(13, 16) ~= 'IHDR' then
        return nil
    end

    local width, height = uint32(bytes, 17), uint32(bytes, 21)

    if width == 0 or height == 0 then
        return nil
    end

    return { width = width, height = height }
end

return M
