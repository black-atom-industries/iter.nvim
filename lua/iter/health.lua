local M = {}

local function check_nvim_version()
    if vim.fn.has('nvim-0.12') == 1 then
        vim.health.ok('Neovim 0.12 or newer')
    else
        vim.health.error('Neovim 0.12 or newer is required')
    end
end

local function check_git()
    if vim.fn.executable('git') == 1 then
        vim.health.ok('`git` is executable')
    else
        vim.health.error('`git` is not executable')
    end
end

local function check_rex()
    local install = require('iter.rex.install')

    if require('iter.rex').inside() then
        vim.health.ok('Running in a Rex pane')
    else
        vim.health.info('Not running in a Rex pane; `H` copies the hand back')
    end

    local status, version = install.status()
    local path = install.path()

    if status == 'missing' then
        vim.health.info(
            'No Rex module at '
                .. path
                .. '; `:Iter rex install` writes it, for `iter_review`'
        )
    elseif status == 'current' then
        vim.health.ok('The Rex module at ' .. path .. ' is current')
    else
        vim.health.warn(
            string.format(
                'The Rex module at %s is outdated (version %s, iter writes %d)',
                path,
                version ~= nil and tostring(version) or 'unknown',
                install.version()
            ),
            { 'Run `:Iter rex install`, then `rex config reload`' }
        )
    end
end

local function check_converter()
    local converter = require('iter.graphics.convert').converter()

    if converter ~= nil then
        vim.health.info(
            'Image previews convert JPEG, WebP and GIF files through `'
                .. converter
                .. '`'
        )
    else
        vim.health.info(
            'No `magick` or `sips` found; image previews show PNG files only'
        )
    end
end

M.check = function()
    vim.health.start('iter.nvim report')
    check_nvim_version()
    check_git()
    check_converter()
    vim.health.start('Rex')
    check_rex()
end

return M
