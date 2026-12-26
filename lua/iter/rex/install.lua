--- `:Iter rex install`: write iter's Rex module beside Rex's config file, the
--- way plannotator-tui's `rex install` writes its own, and check it with
--- `rex config check` against a scratch config, never the real one.

local M = {}

---@class IterRexModuleValues what the module needs, since Rex runs actions with a bare environment
---@field nvim string absolute path of the `nvim` that runs the launcher
---@field rex_bin_dir string absolute folder of the `rex` the launcher calls
---@field iter string iter's root folder
---@field tmpdir string the temp folder Neovim keeps its sockets under
---@field user string
---@field data_home string the folder that holds Neovim's data folder, for iter's store
---@field appname string Neovim's `$NVIM_APPNAME`

---@class IterRexInstall what `run` did
---@field path string the module's file
---@field outcome 'created'|'updated'|'unchanged'
---@field checked boolean `rex config check` loaded the module cleanly
---@field check string what `rex config check` reported, or why it didn't run
---@field loads boolean Rex's init.lua already requires the module

-- What Rex's init.lua needs to load the module, at `iter/review.lua` beside it.
M.REQUIRE = "require('iter.review').setup({})"

local PLACEHOLDERS = {
    nvim = "'@NVIM@'",
    rex_bin_dir = "'@REX_BIN_DIR@'",
    iter = "'@ITER@'",
    tmpdir = "'@TMPDIR@'",
    user = "'@USER@'",
    data_home = "'@DATA_HOME@'",
    appname = "'@APPNAME@'",
}

---@return string
local function iter_root()
    local source = debug.getinfo(1, 'S').source:sub(2)

    return vim.fn.fnamemodify(source, ':p:h:h:h:h')
end

---@param path string
---@return string?
local function read(path)
    local file = io.open(path, 'r')

    if file == nil then
        return nil
    end

    local text = file:read('*a')

    file:close()

    return text
end

---@param path string
---@param text string
---@return boolean ok
---@return string? error
local function write(path, text)
    vim.fn.mkdir(vim.fs.dirname(path), 'p')

    local file, err = io.open(path, 'w')

    if file == nil then
        return false, err
    end

    file:write(text)
    file:close()

    return true
end

---@param text string
---@return integer?
local function version_of(text)
    return tonumber(text:match('\nM%.version = (%d+)'))
end

--- The module's source in iter, with its placeholders.
---@return string
function M.template()
    return vim.fs.joinpath(
        iter_root(),
        'lua',
        'iter',
        'rex',
        'module_template.lua'
    )
end

--- The version of the module this iter writes.
---@return integer
function M.version()
    return assert(version_of(assert(read(M.template()))))
end

--- Rex's config file: `$REX_CONFIG`, else `rex/init.lua` in
--- `$XDG_CONFIG_HOME` or `~/.config`.
---@return string
function M.init_path()
    local explicit = vim.env.REX_CONFIG

    if explicit ~= nil and explicit ~= '' then
        return vim.fs.normalize(explicit)
    end

    local xdg = vim.env.XDG_CONFIG_HOME
    local config = xdg ~= nil and vim.startswith(xdg, '/') and xdg
        or vim.fs.joinpath(vim.env.HOME or '', '.config')

    return vim.fs.joinpath(config, 'rex', 'init.lua')
end

--- Where `require('iter.review')` finds the module: `iter/review.lua` beside
--- Rex's config file.
---@return string
function M.path()
    return vim.fs.joinpath(vim.fs.dirname(M.init_path()), 'iter', 'review.lua')
end

--- Whether the installed module is missing, the one this iter writes, or
--- older, and its version.
---@return 'missing'|'current'|'outdated' status
---@return integer? version
function M.status()
    local text = read(M.path())

    if text == nil then
        return 'missing'
    end

    local installed = version_of(text)

    return installed == M.version() and 'current' or 'outdated', installed
end

--- The module with `values` filled in, each as a Lua string.
---@param values IterRexModuleValues
---@return string
function M.module(values)
    local text = assert(read(M.template()))

    for key, placeholder in pairs(PLACEHOLDERS) do
        local value = values[key]

        assert(type(value) == 'string', key .. ' is missing')

        local from, to = text:find(placeholder, 1, true)

        text = text:sub(1, from - 1)
            .. string.format('%q', value)
            .. text:sub(to + 1)
    end

    return text
end

--- The values for the module from this Neovim: its own binary, the `rex` of
--- the Rex pane it runs in, else the one on PATH, and its temp folder and
--- user. Nil and why when `rex` can't be found.
---@return IterRexModuleValues?
---@return string? error
function M.values()
    local dir = vim.env.REX_BIN_DIR

    if dir == nil or dir == '' then
        local rex = vim.fn.exepath('rex')

        dir = rex ~= '' and vim.fs.dirname(rex) or nil
    end

    if dir == nil then
        return nil, '`rex` not found: run :Iter rex install in a Rex pane'
    end

    return {
        nvim = vim.v.progpath,
        rex_bin_dir = dir,
        iter = iter_root(),
        tmpdir = vim.env.TMPDIR or '/tmp',
        user = vim.env.USER or vim.uv.os_get_passwd().username,
        data_home = vim.env.XDG_DATA_HOME
            or vim.fs.joinpath(vim.uv.os_homedir(), '.local', 'share'),
        appname = vim.env.NVIM_APPNAME or 'nvim',
    }
end

--- Ask `rex config check` about a scratch config that holds only the module
--- and its `require`, so Rex's own init.lua is neither read nor touched.
---@param module string
---@param rex_bin_dir string
---@return boolean ok
---@return string report
local function check(module, rex_bin_dir)
    -- Neovim's own temp folder is private to the user.
    local dir = vim.fn.tempname()
    local init = vim.fs.joinpath(dir, 'init.lua')

    if
        not write(vim.fs.joinpath(dir, 'iter', 'review.lua'), module)
        or not write(init, M.REQUIRE .. '\n')
    then
        vim.fn.delete(dir, 'rf')
        return false, 'could not write a scratch config'
    end

    local result = require('iter.rex.cli').run(
        { '--autostart=false', 'config', 'check', init },
        nil,
        rex_bin_dir .. '/rex'
    )

    vim.fn.delete(dir, 'rf')

    return result.code == 0, vim.trim(result.stdout .. '\n' .. result.stderr)
end

--- Write the module to `path()` unless it is already there, then check it.
---@param values? IterRexModuleValues `values()` when nil
---@return IterRexInstall?
---@return string? error
function M.run(values)
    local err

    if values == nil then
        values, err = M.values()
    end

    if values == nil then
        return nil, err
    end

    local module = M.module(values)
    local path = M.path()
    local existing = read(path)
    local outcome = existing == nil and 'created'
        or existing == module and 'unchanged'
        or 'updated'

    if outcome ~= 'unchanged' then
        local ok, write_err = write(path, module)

        if not ok then
            return nil,
                'could not write ' .. path .. ': ' .. tostring(write_err)
        end
    end

    local checked, report = check(module, values.rex_bin_dir)
    local init = read(M.init_path()) or ''

    return {
        path = path,
        outcome = outcome,
        checked = checked,
        check = report,
        loads = init:find('iter.review', 1, true) ~= nil,
    }
end

--- What `:Iter rex install` does: `run`, and a message saying what it did
--- and what is left to do.
function M.command()
    local util = require('iter.util')
    local result, err = M.run()

    if result == nil then
        util.error(err, 'Could not install the Rex module')
        return
    end

    local verb = ({
        created = 'Wrote',
        updated = 'Updated',
        unchanged = 'Unchanged:',
    })[result.outcome]
    local lines = { verb .. ' ' .. result.path }

    if result.checked then
        table.insert(lines, 'rex config check: the module loads cleanly')
    else
        table.insert(lines, 'rex config check found problems:')
        table.insert(lines, result.check)
    end

    if result.loads then
        table.insert(lines, 'Run `rex config reload` to pick up changes.')
    else
        table.insert(
            lines,
            'Add to ' .. M.init_path() .. ', then run `rex config reload`:'
        )
        table.insert(lines, '  ' .. M.REQUIRE)
        table.insert(lines, "  rex.bind('cmd+r', 'iter_review')")
    end

    util.notify(
        table.concat(lines, '\n'),
        result.checked and vim.log.levels.INFO or vim.log.levels.WARN
    )
end

return M
