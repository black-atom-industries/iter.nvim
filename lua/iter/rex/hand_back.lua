--- What `H` does: outside Rex it copies the feedback or the approval. In
--- Rex it sends it into an agent's pane: the review's target, else the one
--- picked from the agents of the current Rex session. After feedback it
--- clears what was sent as `export.clear` says; after an approval Rex shows
--- the agent and the review ends. A review in a Rex popup minimizes it
--- after feedback; after an approval its Neovim quits.

local util = require('iter.util')

local M = {}

---@class IterRexHandBackOptions: IterCopyHandBackOptions
---@field target? IterRexTarget the agent the review was opened for
---@field on_end fun() closes the review after an approval was sent

--- End the review after an approval: Rex shows the agent first, then the
--- review closes, and a Neovim that exists for the review quits as the
--- very last step. `qa` keeps unsaved buffers, which stop it with
--- Neovim's own message.
---@param block string
---@param owned boolean
---@param on_end fun()
local function finish(block, owned, on_end)
    require('iter.rex').focus(block)
    on_end()

    if not owned then
        return
    end

    vim.schedule(function()
        local ok, err = pcall(vim.cmd.qall)

        if not ok then
            local message = tostring(err):gsub('^Vim[^:]*:', '')

            vim.api.nvim_echo({ { message, 'ErrorMsg' } }, true, {})
        end
    end)
end

--- Send `result` to the agent in `block`, or copy it with the reason
--- when it can't go.
---@param result IterHandBack
---@param block string
---@param pid? integer
---@param owned boolean
---@param opts IterRexHandBackOptions
local function deliver(result, block, pid, owned, opts)
    local export = require('iter.export')
    local feedback = result.kind == 'feedback'
    local sent = require('iter.rex').send(block, pid, result.text)

    if not sent.sent then
        export.copy(result.text)
        util.warn(
            string.format(
                'Copied the %s instead: %s',
                feedback and 'feedback' or 'approval',
                sent.reason
            )
        )
        return
    end

    local message = string.format(
        'Sent %s to %s',
        feedback and 'feedback' or 'the approval',
        sent.label
    )

    if sent.notice ~= nil then
        message = message .. '. ' .. sent.notice
    end

    if feedback then
        local mode = opts.config.options.export.clear

        if mode == 'ask' then
            vim.api.nvim_echo({ { message } }, true, {})
            vim.cmd.redraw()
            export.clear_sent(
                opts.root,
                result.annotations,
                mode,
                opts.on_clear
            )
            -- The question took the message's place; it names the agent, so
            -- it comes back.
            vim.api.nvim_echo({ { message } }, false, {})
        else
            if
                export.clear_sent(
                    opts.root,
                    result.annotations,
                    mode,
                    opts.on_clear
                )
            then
                local n = #result.annotations

                message = message
                    .. (
                        n == 1 and ' and cleared the annotation'
                        or string.format(' and cleared the %d annotations', n)
                    )
            end

            vim.api.nvim_echo({ { message } }, true, {})
        end

        require('iter.rex').hide()
    else
        vim.api.nvim_echo({ { message } }, true, {})
        finish(block, owned, opts.on_end)
    end
end

--- Hand the review back. Outside Rex, and in Rex when the session holds
--- no agent and the review has no target, this copies. With a target it
--- sends there and nowhere else; without, a picker asks where to. A
--- review without files or annotations hands back nothing.
---@param opts IterRexHandBackOptions
function M.run(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.root', opts.root, 'string')
    vim.validate('opts.config', opts.config, 'table')
    vim.validate('opts.target', opts.target, 'table', true)
    vim.validate('opts.on_end', opts.on_end, 'function')

    local rex = require('iter.rex')
    local export = require('iter.export')

    if not rex.inside() then
        export.copy_hand_back(opts)
        return
    end

    local result = export.stored_hand_back(opts)

    if result.kind == 'none' then
        export.nothing_to_hand_back()
        return
    end

    local target = opts.target

    if target ~= nil then
        deliver(result, target.block, target.pid, target.owned, opts)
        return
    end

    local agents = rex.agents(opts.root)

    if #agents == 0 then
        export.copy_hand_back(opts)
        return
    end

    local config = opts.config

    require('iter.ui.agent_picker').open({
        agents = agents,
        root = opts.root,
        title = result.kind == 'feedback' and 'Send the feedback to'
            or 'Send the approval to',
        keys = config.keys.picker,
        zindex = config.options.drawer.zindex + 10,
        on_pick = function(agent)
            if agent == nil then
                export.copy_hand_back(opts)
            else
                deliver(result, agent.block, agent.pid, false, opts)
            end
        end,
    })
end

return M
