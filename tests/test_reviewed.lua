local helpers = dofile('tests/helpers.lua')
local git = require('iter.git')
local store = require('iter.store')

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

---@type string
local repo
---@type table
local reviewed
---@type integer
local spawns
---@type function
local original_run

---@param path string
---@param lines string[]
local function write(path, lines)
    helpers.write_file(vim.fs.joinpath(repo, path), lines)
end

---@param paths string[]
---@return table<string, IterReviewedState>
local function states(paths)
    local data = assert(store.load(repo))

    return reviewed.states(repo, paths, data.reviewed)
end

local T = new_set({
    hooks = {
        pre_case = function()
            repo = helpers.create_repo({
                ['a.txt'] = { 'one', 'two' },
                ['b.txt'] = { 'bee' },
                ['sp ace/ü.txt'] = { 'odd' },
            })
            package.loaded['iter.reviewed'] = nil
            reviewed = require('iter.reviewed')
            spawns = 0
            original_run = git.run
            ---@diagnostic disable-next-line: duplicate-set-field
            git.run = function(args, opts)
                if args[1] == 'hash-object' then
                    spawns = spawns + 1
                end

                return original_run(args, opts)
            end
        end,
        post_case = function()
            git.run = original_run
            helpers.cleanup(repo)

            local data = vim.fn.stdpath('data')
            if vim.startswith(data, vim.env.ITER_TEST_HOME .. '/') then
                vim.fn.delete(data .. '/iter', 'rf')
            end
        end,
    },
})

T['states()'] = new_set()

T['states()']['a file without a record is unreviewed'] = function()
    eq(states({ 'a.txt' }), { ['a.txt'] = 'unreviewed' })
end

T['states()']['set marks reviewed and set off removes the mark'] = function()
    eq(reviewed.set(repo, 'a.txt', true, ''), true)
    eq(states({ 'a.txt', 'b.txt' }), {
        ['a.txt'] = 'reviewed',
        ['b.txt'] = 'unreviewed',
    })

    eq(reviewed.set(repo, 'a.txt', false, ''), true)
    eq(states({ 'a.txt' }), { ['a.txt'] = 'unreviewed' })
    eq(assert(store.load(repo)).reviewed, {})
end

T['states()']['clearing a subtree keeps marks outside it and on other bases'] = function()
    write('src/a', { 'a' })
    write('src/sub/b', { 'b' })
    local paths = { 'src/a', 'src/sub/b' }
    reviewed.set(repo, paths, true, '')
    reviewed.set(repo, paths, true, 'branch:main')
    reviewed.set(repo, 'a.txt', true, '')

    eq(reviewed.set(repo, paths, false, ''), true)
    local data = assert(store.load(repo))
    eq(vim.tbl_keys(data.reviewed), { 'a.txt' })
    eq(reviewed.states(repo, paths, reviewed.records(data, 'branch:main')), {
        ['src/a'] = 'reviewed',
        ['src/sub/b'] = 'reviewed',
    })
end

T['states()']['setting a reviewed file again keeps its record'] = function()
    reviewed.set(repo, 'a.txt', true, '')
    store.update(repo, function(data)
        data.reviewed['a.txt'].at = 1
    end)

    eq(reviewed.set(repo, 'a.txt', true, ''), true)
    eq(assert(store.load(repo)).reviewed['a.txt'].at, 1)
end

T['states()']['the record holds git hash-object of the worktree file'] = function()
    reviewed.set(repo, 'a.txt', true, '')

    local expected = vim.trim(helpers.git(repo, { 'hash-object', 'a.txt' }))
    local record = assert(store.load(repo)).reviewed['a.txt']

    eq(record.hash, expected)
    eq(type(record.at), 'number')
end

T['states()']['an edit turns reviewed into changed'] = function()
    reviewed.set(repo, 'a.txt', true, '')
    write('a.txt', { 'one', 'two', 'three' })

    eq(states({ 'a.txt' }), { ['a.txt'] = 'changed' })
end

T['states()']['setting a changed file marks the new content'] = function()
    reviewed.set(repo, 'a.txt', true, '')
    write('a.txt', { 'one', 'two', 'three' })

    eq(reviewed.set(repo, 'a.txt', true, ''), true)
    eq(states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
end

T['states()']['an edit back to the reviewed content is reviewed again'] = function()
    reviewed.set(repo, 'a.txt', true, '')
    write('a.txt', { 'other' })
    eq(states({ 'a.txt' }), { ['a.txt'] = 'changed' })

    write('a.txt', { 'one', 'two' })
    eq(states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
end

T['states()']['staging keeps a file reviewed'] = function()
    write('a.txt', { 'one', 'two', 'three' })
    reviewed.set(repo, 'a.txt', true, '')

    helpers.git(repo, { 'add', 'a.txt' })
    eq(states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })

    helpers.git(repo, { 'reset', '--quiet', 'a.txt' })
    eq(states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
end

T['states()']['a deleted file is reviewed with the hash deleted'] = function()
    vim.fn.delete(vim.fs.joinpath(repo, 'b.txt'))

    eq(states({ 'b.txt' }), { ['b.txt'] = 'unreviewed' })
    eq(reviewed.set(repo, 'b.txt', true, ''), true)
    eq(assert(store.load(repo)).reviewed['b.txt'].hash, 'deleted')
    eq(states({ 'b.txt' }), { ['b.txt'] = 'reviewed' })

    write('b.txt', { 'back' })
    eq(states({ 'b.txt' }), { ['b.txt'] = 'changed' })
end

T['states()']['a file deleted after it was reviewed is changed'] = function()
    reviewed.set(repo, 'b.txt', true, '')
    vim.fn.delete(vim.fs.joinpath(repo, 'b.txt'))

    eq(states({ 'b.txt' }), { ['b.txt'] = 'changed' })
end

T['states()']['paths with spaces and non-ASCII characters hash'] = function()
    eq(reviewed.set(repo, 'sp ace/ü.txt', true, ''), true)
    write('sp ace/ü.txt', { 'odd', 'more' })

    eq(states({ 'sp ace/ü.txt', 'a.txt' }), {
        ['sp ace/ü.txt'] = 'changed',
        ['a.txt'] = 'unreviewed',
    })
end

T['states()']['records survive a new module instance'] = function()
    reviewed.set(repo, 'a.txt', true, '')

    package.loaded['iter.reviewed'] = nil
    reviewed = require('iter.reviewed')

    eq(states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
end

T['states()']['set takes several paths, and names the ones it cannot hash'] = function()
    eq(reviewed.set(repo, { 'a.txt', 'b.txt' }, true, ''), true)
    eq(spawns, 1)
    eq(states({ 'a.txt', 'b.txt' }), {
        ['a.txt'] = 'reviewed',
        ['b.txt'] = 'reviewed',
    })

    eq(reviewed.set(repo, { 'a.txt', 'b.txt' }, false, ''), true)

    -- A directory, as a submodule's path is.
    local ok, err = reviewed.set(repo, { 'a.txt', 'sp ace' }, true, '')

    eq({ ok, err }, { nil, 'Cannot hash sp ace' })
    eq(states({ 'a.txt', 'b.txt' }), {
        ['a.txt'] = 'reviewed',
        ['b.txt'] = 'unreviewed',
    })
end

T['states()']['a link to a directory is marked by its target'] = function()
    local link = vim.fs.joinpath(repo, 'link')

    vim.uv.fs_symlink('sp ace', link)
    eq(reviewed.set(repo, 'link', true, ''), true)
    eq(states({ 'link' }), { link = 'reviewed' })

    -- The hash is the one git gives the link in the index.
    helpers.git(repo, { 'add', 'link' })
    eq(
        assert(store.load(repo)).reviewed.link.hash,
        reviewed.staged_hashes(repo).link
    )

    vim.fn.delete(link)
    vim.uv.fs_symlink('elsewhere', link)
    eq(states({ 'link' }), { link = 'changed' })
end

T['hashing'] = new_set()

T['hashing']['links and paths that cannot be hashed are tried once'] = function()
    vim.uv.fs_symlink('sp ace', vim.fs.joinpath(repo, 'link'))

    states({ 'a.txt', 'link', 'sp ace' })
    spawns = 0
    states({ 'a.txt', 'link', 'sp ace' })

    eq(spawns, 0)
end

T['hashing']['one batch for all files, none while stat is unchanged'] = function()
    reviewed.set(repo, 'a.txt', true, '')
    spawns = 0

    states({ 'a.txt', 'b.txt', 'sp ace/ü.txt' })
    eq(spawns, 1)

    states({ 'a.txt', 'b.txt', 'sp ace/ü.txt' })
    states({ 'a.txt', 'b.txt', 'sp ace/ü.txt' })
    eq(spawns, 1)
end

T['hashing']['only the file whose stat changed is hashed again'] = function()
    states({ 'a.txt', 'b.txt' })
    spawns = 0

    write('b.txt', { 'bee', 'changed' })
    states({ 'a.txt', 'b.txt' })

    eq(spawns, 1)
end

T['hashing']['a deleted file spawns nothing'] = function()
    vim.fn.delete(vim.fs.joinpath(repo, 'b.txt'))
    spawns = 0

    states({ 'b.txt' })

    eq(spawns, 0)
end

T['hashing']['the cache forgets paths that left the set'] = function()
    states({ 'a.txt', 'b.txt' })
    states({ 'a.txt' })
    spawns = 0

    states({ 'a.txt', 'b.txt' })

    eq(spawns, 1)
end

T['hashing']['equal mtime and size but another ctime or inode hash again'] = function()
    states({ 'a.txt' })
    spawns = 0

    local real = vim.uv.fs_stat
    local stat = assert(real(vim.fs.joinpath(repo, 'a.txt')))
    local variant = 'ctime'

    ---@param path string
    ---@return uv.fs_stat.result?
    local function fake_stat(path)
        if not vim.endswith(path, 'a.txt') then
            return real(path)
        end

        local copy = vim.deepcopy(stat)

        if variant == 'ctime' then
            copy.ctime.nsec = copy.ctime.nsec + 1
        else
            copy.ino = copy.ino + 1
        end

        return copy
    end

    ---@diagnostic disable-next-line: duplicate-set-field
    vim.uv.fs_stat = fake_stat

    local ok, err = pcall(function()
        states({ 'a.txt' })
        eq(spawns, 1)

        variant = 'ino'
        states({ 'a.txt' })
        eq(spawns, 2)
    end)

    vim.uv.fs_stat = real
    assert(ok, err)
end

T['bases'] = new_set()

---@param paths string[]
---@param key string
---@return table<string, IterReviewedState>
local function states_in(paths, key)
    local data = assert(store.load(repo))

    return reviewed.states(repo, paths, reviewed.records(data, key))
end

T['bases']['base_key names working changes, a branch, a commit and a ref'] = function()
    eq(reviewed.base_key(nil), '')
    eq(reviewed.base_key({ kind = 'branch', ref = 'main' }), 'branch:main')
    eq(reviewed.base_key({ kind = 'commit', sha = 'abc123' }), 'commit:abc123')
    eq(
        reviewed.base_key({ kind = 'rev', ref = 'v1.0', sha = 'abc123' }),
        'rev:abc123'
    )
end

T['bases']['marks in two bases on one file are apart'] = function()
    eq(reviewed.set(repo, 'a.txt', true, 'branch:main'), true)
    eq(states_in({ 'a.txt' }, 'branch:main'), { ['a.txt'] = 'reviewed' })
    eq(states_in({ 'a.txt' }, ''), { ['a.txt'] = 'unreviewed' })
    eq(states_in({ 'a.txt' }, 'commit:abc123'), { ['a.txt'] = 'unreviewed' })
    eq(assert(store.load(repo)).reviewed, {})

    eq(reviewed.set(repo, 'a.txt', true, ''), true)
    write('a.txt', { 'one', 'two', 'three' })
    eq(states_in({ 'a.txt' }, ''), { ['a.txt'] = 'changed' })
    eq(states_in({ 'a.txt' }, 'branch:main'), { ['a.txt'] = 'changed' })

    eq(reviewed.set(repo, 'a.txt', false, 'branch:main'), true)
    eq(states_in({ 'a.txt' }, ''), { ['a.txt'] = 'changed' })
    eq(states_in({ 'a.txt' }, 'branch:main'), { ['a.txt'] = 'unreviewed' })
    eq(assert(store.load(repo)).reviewed_by_base, nil)
end

T['bases']['an old store file reads as working changes'] = function()
    local path = assert(store.path(repo))
    local hash = reviewed.hashes(repo, { 'a.txt' })['a.txt']

    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    vim.fn.writefile({
        vim.json.encode({
            version = 2,
            annotations = {},
            reviewed = { ['a.txt'] = { hash = hash, at = 1 } },
        }),
    }, path)

    eq(states_in({ 'a.txt' }, ''), { ['a.txt'] = 'reviewed' })
    eq(states_in({ 'a.txt' }, 'branch:main'), { ['a.txt'] = 'unreviewed' })

    eq(reviewed.set(repo, 'b.txt', true, 'branch:main'), true)
    eq(assert(store.load(repo)).reviewed, {
        ['a.txt'] = { hash = hash, at = 1 },
    })
    eq(states_in({ 'b.txt' }, 'branch:main'), { ['b.txt'] = 'reviewed' })
end

T['staged'] = new_set()

--- `a.txt` with a staged version and a different worktree version.
local function stage_partly()
    write('a.txt', { 'one', 'two', 'staged' })
    git.stage(repo, { 'a.txt' })
    write('a.txt', { 'one', 'two', 'staged', 'worktree' })
end

---@param paths string[]
---@return table<string, IterReviewedState>
local function staged_states(paths)
    local data = assert(store.load(repo))

    return reviewed.states(
        repo,
        paths,
        data.reviewed,
        reviewed.staged_hashes(repo)
    )
end

T['staged']['staged_hashes() gives the index blob, deleted for a staged deletion'] = function()
    stage_partly()
    helpers.git(repo, { 'rm', '--quiet', '--force', 'b.txt' })

    local hashes = reviewed.staged_hashes(repo)

    eq(hashes['a.txt'], vim.trim(helpers.git(repo, { 'rev-parse', ':a.txt' })))
    eq(hashes['b.txt'], 'deleted')
    eq(hashes['sp ace/ü.txt'], nil)
end

T['staged']['a mark made in the staged view reads reviewed there, changed in the full view'] = function()
    stage_partly()

    eq(
        reviewed.set(repo, 'a.txt', true, '', reviewed.staged_hashes(repo)),
        true
    )
    eq(staged_states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
    eq(states({ 'a.txt' }), { ['a.txt'] = 'changed' })
end

T['staged']['a mark made on the whole file reads reviewed in both views'] = function()
    stage_partly()

    eq(reviewed.set(repo, 'a.txt', true, ''), true)
    eq(staged_states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
    eq(states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
end

T['staged']['marking in the staged view keeps a record made on the whole file'] = function()
    stage_partly()
    eq(reviewed.set(repo, 'a.txt', true, ''), true)

    local record = assert(store.load(repo)).reviewed['a.txt']

    eq(
        reviewed.set(repo, 'a.txt', true, '', reviewed.staged_hashes(repo)),
        true
    )
    eq(assert(store.load(repo)).reviewed['a.txt'], record)
    eq(states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
end

T['staged']['a fully staged file reads the same in both views'] = function()
    write('a.txt', { 'one', 'two', 'staged' })
    git.stage(repo, { 'a.txt' })

    eq(
        reviewed.set(repo, 'a.txt', true, '', reviewed.staged_hashes(repo)),
        true
    )
    eq(staged_states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
    eq(states({ 'a.txt' }), { ['a.txt'] = 'reviewed' })
end

T['staged']['a file staged again after its mark reads changed'] = function()
    stage_partly()
    eq(
        reviewed.set(repo, 'a.txt', true, '', reviewed.staged_hashes(repo)),
        true
    )
    write('a.txt', { 'one', 'two', 'staged', 'more' })
    git.stage(repo, { 'a.txt' })

    eq(staged_states({ 'a.txt' }), { ['a.txt'] = 'changed' })
end

T['staged']['a staged deletion marked reviewed stays reviewed'] = function()
    helpers.git(repo, { 'rm', '--quiet', '--force', 'b.txt' })

    eq(
        reviewed.set(repo, 'b.txt', true, '', reviewed.staged_hashes(repo)),
        true
    )
    eq(staged_states({ 'b.txt' }), { ['b.txt'] = 'reviewed' })
    eq(states({ 'b.txt' }), { ['b.txt'] = 'reviewed' })
end

T['summary()'] = new_set()

T['summary()']['counts reviewed and changed files'] = function()
    eq(
        reviewed.summary({
            ['a'] = 'reviewed',
            ['b'] = 'changed',
            ['c'] = 'unreviewed',
            ['d'] = 'reviewed',
        }),
        { reviewed = 2, changed = 1, total = 4 }
    )
end

T['summary()']['no files gives zeros'] = function()
    eq(reviewed.summary({}), { reviewed = 0, changed = 0, total = 0 })
end

return T
