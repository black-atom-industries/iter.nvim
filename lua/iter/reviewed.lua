local git = require('iter.git')
local store = require('iter.store')
local util = require('iter.util')

---@alias IterReviewedState 'reviewed'|'changed'|'unreviewed'

---@class IterReviewedSummary
---@field reviewed integer
---@field changed integer
---@field total integer

---@class IterReviewedCacheEntry
---@field stat string worktree stat the hash was taken at
---@field hash? string

local M = {}

local DELETED = 'deleted'

-- Hashes by root and path. A file is hashed again only when its stat
-- (mtime, size) differs from the one its cached hash was taken at.
---@type table<string, table<string, IterReviewedCacheEntry>>
local cache = {}

--- `git hash-object` of one file, for the paths a batch can't carry or the
--- batch failed on.
---@param root string
---@param path string
---@return string?
local function hash_one(root, path)
    local out = git.run(
        { 'hash-object', '--', path },
        { cwd = root, ignore_error = true }
    )

    if out.exit_code ~= 0 then
        return nil
    end

    return vim.trim(out.output)
end

--- `git hash-object --stdin-paths` of every path in one process. A path
--- with a newline can't go through stdin, and a batch where one file fails
--- gives no hashes; those are hashed one by one.
---@param root string
---@param paths string[]
---@return table<string, string>
local function hash_batch(root, paths)
    local hashes = {}
    local batch = {}

    for _, path in ipairs(paths) do
        if not path:find('\n', 1, true) then
            table.insert(batch, path)
        end
    end

    if #batch > 0 then
        local out = git.run({ 'hash-object', '--stdin-paths' }, {
            cwd = root,
            ignore_error = true,
            stdin = table.concat(batch, '\n') .. '\n',
        })
        local lines = vim.split(out.output, '\n', { trimempty = true })

        if out.exit_code == 0 and #lines == #batch then
            for i, path in ipairs(batch) do
                hashes[path] = lines[i]
            end
        end
    end

    for _, path in ipairs(paths) do
        if hashes[path] == nil then
            hashes[path] = hash_one(root, path)
        end
    end

    return hashes
end

--- The blob id git stores for a symlink: the hash of its target's path.
--- `hash-object` with the link's own path follows it instead, and fails on a
--- link to a directory.
---@param root string
---@param target string
---@return string?
local function hash_link(root, target)
    local out = git.run(
        { 'hash-object', '--stdin' },
        { cwd = root, ignore_error = true, stdin = target }
    )

    return out.exit_code == 0 and vim.trim(out.output) or nil
end

--- The content hash of every path in the worktree of `root`: git's
--- `hash-object`, or `deleted` for a missing file. A path whose hash can't
--- be taken, such as a submodule, is left out, and not tried again while its
--- stat stays.
---@param root string
---@param paths string[]
---@param fresh? boolean hash again whatever the cache holds
---@return table<string, string>
function M.hashes(root, paths, fresh)
    cache[root] = cache[root] or {}
    local entries = cache[root]
    local hashes, stale, stats = {}, {}, {}

    for _, path in ipairs(paths) do
        local full = vim.fs.joinpath(root, path)
        local target = vim.uv.fs_readlink(full)
        local stat = target and 'link:' .. target or util.stat_key(full)
        local entry = entries[path]

        if stat == nil then
            hashes[path] = DELETED
            entries[path] = { stat = '', hash = DELETED }
        elseif not fresh and entry ~= nil and entry.stat == stat then
            hashes[path] = entry.hash
        elseif target ~= nil then
            hashes[path] = hash_link(root, target)
            entries[path] = { stat = stat, hash = hashes[path] }
        else
            table.insert(stale, path)
            stats[path] = stat
        end
    end

    if #stale > 0 then
        local found = hash_batch(root, stale)

        for _, path in ipairs(stale) do
            hashes[path] = found[path]
            entries[path] = { stat = stats[path], hash = found[path] }
        end
    end

    return hashes
end

--- The index's blob id of every staged path, `deleted` for a staged
--- deletion. Staging changes the index and not the worktree, so these are
--- read on every call, never cached with the worktree hashes.
---@param root string
---@return table<string, string>
function M.staged_hashes(root)
    local hashes = {}

    for path, blob in pairs(git.staged_blobs(root) or {}) do
        hashes[path] = blob:match('^0+$') and DELETED or blob
    end

    return hashes
end

---@param record? IterReviewed
---@param hash? string
---@param staged? string the index's hash, in the staged view
---@return IterReviewedState
local function state_of(record, hash, staged)
    if record == nil then
        return 'unreviewed'
    end

    return (record.hash == hash or record.hash == staged) and 'reviewed'
        or 'changed'
end

--- The state of every path: reviewed when its record's hash is the worktree
--- hash, changed when it differs, unreviewed without a record. With
--- `staged`, the staged view's hashes by path, the index's hash counts as
--- well. The cache keeps only `paths` afterwards.
---@param root string
---@param paths string[]
---@param records table<string, IterReviewed>
---@param staged? table<string, string>
---@return table<string, IterReviewedState>
function M.states(root, paths, records, staged)
    local hashes = M.hashes(root, paths)
    local states, kept = {}, {}

    for _, path in ipairs(paths) do
        states[path] =
            state_of(records[path], hashes[path], staged and staged[path])
        kept[path] = cache[root][path]
    end

    cache[root] = kept

    return states
end

--- The key reviewed marks against `spec` are stored under: `''` for
--- working changes, `branch:<ref>`, `commit:<sha>` or `rev:<sha>`. A branch
--- keeps its marks when it moves.
---@param spec? IterBaseSpec
---@return string
function M.base_key(spec)
    if spec == nil then
        return ''
    elseif spec.kind == 'branch' then
        return 'branch:' .. spec.ref
    end

    return spec.kind .. ':' .. spec.sha
end

--- The reviewed records of `data` made against the base `key`.
---@param data IterStoreFile
---@param key string
---@return table<string, IterReviewed>
function M.records(data, key)
    vim.validate('key', key, 'string')

    if key == '' then
        return data.reviewed
    end

    return data.reviewed_by_base and data.reviewed_by_base[key] or {}
end

--- Mark `path` reviewed against the base `key` at its current content
--- (`on`), or remove its mark there. A file reviewed at its current content
--- keeps its record. With `staged`, its hash in the staged view, the mark
--- is made at that hash, and a record at the worktree hash is kept as well.
---@param root string
---@param path string
---@param on boolean
---@param key string base key, `''` for working changes
---@param staged? string
---@return boolean? ok
---@return string? error
function M.set(root, path, on, key, staged)
    vim.validate('key', key, 'string')

    local hash, worktree

    if on then
        worktree = M.hashes(root, { path }, true)[path]
        hash = staged or worktree

        if hash == nil then
            return nil, 'Cannot hash ' .. path
        end
    end

    local _, err = store.update(root, function(data)
        local records = M.records(data, key)
        local record = records[path]

        if not on then
            records[path] = nil
        elseif
            record == nil
            or (record.hash ~= hash and record.hash ~= worktree)
        then
            records[path] = { hash = hash, at = os.time() }
        end

        if key == '' then
            return
        end

        local by_base = data.reviewed_by_base or {}
        by_base[key] = next(records) ~= nil and records or nil
        data.reviewed_by_base = next(by_base) ~= nil and by_base or nil
    end)

    if err ~= nil then
        return nil, err
    end

    return true
end

---@param states table<string, IterReviewedState>
---@return IterReviewedSummary
function M.summary(states)
    local summary = { reviewed = 0, changed = 0, total = 0 }

    for _, state in pairs(states) do
        summary.total = summary.total + 1

        if state == 'reviewed' then
            summary.reviewed = summary.reviewed + 1
        elseif state == 'changed' then
            summary.changed = summary.changed + 1
        end
    end

    return summary
end

return M
