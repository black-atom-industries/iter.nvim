--- iter in Rex: whether Neovim runs in a Rex pane, the agent a review was
--- opened for, the agents of the current Rex session, and sending a hand
--- back into an agent's pane. Discovery, the checks before sending and the
--- delivery follow plannotator-tui (ADR 11). Every call of `rex` goes
--- through `iter.rex.cli`.

local M = {}

---@class IterRexTarget the agent a review was opened for
---@field block string the agent's block
---@field pid? integer the agent's process when the review was asked for; a send needs it in the block's foreground
---@field owned boolean this Neovim exists for the review and quits after an approval
---@field module? string the version of the Rex module that opened the review

---@class IterRexAgent an agent in a block of the current Rex session
---@field block string
---@field session string the session's id
---@field agent string `claude`, `codex`, `pi`, `omp`, `opencode` or `agy`
---@field name? string the block's label when someone gave it one, else the title the agent set
---@field label string `agent · name`, or the agent alone
---@field pid integer the agent's process
---@field state string `blocked`, `error`, `working`, `idle`, `done`, or `no state` when the agent reported none
---@field cwd? string the agent's folder
---@field here boolean in the same Rex tab as this Neovim
---@field place string `session › tab · block`, the block by its short id
---@field rank integer Rex's own order of the block in the session

---@class IterRexSend what sending did
---@field sent boolean the text landed in the agent's prompt
---@field label? string the agent, as `agent · name`, when the block holds one
---@field reason? string why nothing was sent
---@field gone? boolean true when nothing was sent because the agent the text was for no longer runs in its block, or no process was recorded for it
---@field notice? string what is left to do after a send, when Enter did not reach the agent

local TERMINAL = 'com.superlogical.terminal'

local NO_STATE = 'no state'

-- The programs plannotator-tui knows as agents, by the name of their binary.
local AGENTS = {
    claude = true,
    codex = true,
    pi = true,
    omp = true,
    opencode = true,
    agy = true,
}

-- A record's states, the one that most needs you first.
local URGENCY = { 'blocked', 'error', 'working', 'idle', 'done' }

---@type table<string, integer>
local RANK = {}

for i, name in ipairs(URGENCY) do
    RANK[name] = i
end

-- The longest title a name keeps, in characters.
local NAME_CHARS = 28

-- The keys that empty an agent's input wherever its cursor is: to the end,
-- then delete backwards, two presses a line. In Claude Code's Vim normal mode
-- End does nothing, so Delete takes what is left of the last line. Ctrl+K
-- does nothing through `rex send-key`, and Ctrl+C and Escape would interrupt
-- a working agent.
local CLEAR_KEYS = vim.iter({
    vim.fn['repeat']({ 'down' }, 50),
    'end',
    vim.fn['repeat']({ 'ctrl+u' }, 100),
    vim.fn['repeat']({ 'delete' }, 200),
})
    :flatten()
    :totable()

---@type { inside?: boolean, env_read: boolean, pending?: IterRexTarget, warned?: boolean, owned?: boolean }
local state = { env_read = false }

---@return string?
local function non_empty(value)
    return value ~= nil and value ~= '' and value or nil
end

--- The session this Neovim runs in: `REX_SESSION`, else `REX_BLOCK`. Rex
--- sets only `REX_BLOCK` in a pane, and a block's id names its session
--- wherever Rex takes one.
---@return string?
local function session()
    return non_empty(vim.env.REX_SESSION) or non_empty(vim.env.REX_BLOCK)
end

--- The last six characters of a Rex id, the short form `rex ls` prints.
---@param id string
---@return string
local function short_id(id)
    return #id > 6 and id:sub(-6) or id
end

---@param result IterRexResult
---@return table?
local function decode(result)
    if result.code ~= 0 then
        return nil
    end

    local ok, value = pcall(
        vim.json.decode,
        result.stdout,
        { luanil = { object = true, array = true } }
    )

    return ok and type(value) == 'table' and value or nil
end

---@param value any
---@return string?
local function str(value)
    return type(value) == 'string' and value or nil
end

--- `args` for `rex`, scoped to the session.
---@param args string[]
---@return string[]
local function scoped(args)
    return vim.list_extend(vim.list_extend({}, args), { '-s', session() })
end

---@param method string
---@param block string
---@return string[]
local function terminal_call(method, block)
    return scoped({ 'do', TERMINAL .. '.' .. method, '-b', block, '--json' })
end

--- A program's name without its folder or a `.exe` suffix.
---@param name string
---@return string
local function program_name(name)
    local base = name:match('[^/\\]+$') or name

    return (base:gsub('%.[eE][xX][eE]$', ''))
end

---@param name? string
---@return string?
local function known_agent(name)
    if name == nil then
        return nil
    end

    local program = program_name(name)

    return AGENTS[program] and program or nil
end

---@class IterRexForeground
---@field pid integer
---@field cwd? string
---@field agent? string

--- The program in a block's foreground, from its `process` reply. Claude
--- Code's binary is named by its version, so the name it was invoked by is
--- read first.
---@param process? table
---@return IterRexForeground?
local function foreground(process)
    local fg = process and process.foreground

    if type(fg) ~= 'table' or type(fg.pid) ~= 'number' then
        return nil
    end

    local agent

    for _, key in ipairs({ 'argv0', 'invoked_path', 'name', 'path', 'script' }) do
        agent = agent or known_agent(str(fg[key]))
    end

    return { pid = fg.pid, cwd = str(fg.cwd), agent = agent }
end

--- The records of `status` that process `pid` owns. Rex keeps records of
--- programs that have exited, so only the owner's count.
---@param status? table
---@param pid integer
---@return table[]
local function owned_records(status, pid)
    local records = status and status.records

    if type(records) ~= 'table' then
        return {}
    end

    return vim.tbl_filter(function(record)
        return type(record) == 'table'
            and type(record.owner) == 'table'
            and record.owner.pid == pid
    end, records)
end

--- The agent process `pid` reports itself as in `program_status`.
---@param status? table
---@param pid integer
---@return string?
local function reported_agent(status, pid)
    for _, record in ipairs(owned_records(status, pid)) do
        for _, key in ipairs({ 'effective_app', 'app' }) do
            local app = str(record[key])

            if app == 'claude-code' then
                return 'claude'
            end

            local agent = known_agent(app)

            if agent ~= nil then
                return agent
            end
        end
    end

    return nil
end

--- The most urgent state of the records process `pid` owns; a state Rex
--- doesn't know reads as idle.
---@param status? table
---@param pid integer
---@return string
local function state_of(status, pid)
    local best

    for _, record in ipairs(owned_records(status, pid)) do
        local rank = RANK[record.state] or RANK.idle

        best = math.min(best or rank, rank)
    end

    return best ~= nil and URGENCY[best] or NO_STATE
end

--- What a blocked agent waits for, from any record Rex marks `blocked`.
---@param status? table
---@return string?
local function blocked_reason(status)
    local records = status and status.records

    for _, record in ipairs(type(records) == 'table' and records or {}) do
        if type(record) == 'table' and record.state == 'blocked' then
            return ({
                permission = 'waiting for a permission answer',
                question = 'waiting for an answer to its question',
                auth = 'waiting for a credential',
            })[record.kind] or 'waiting for you'
        end
    end

    return nil
end

--- The title the agent, process `pid`, set: without the spinner or mark in
--- front, cut to `NAME_CHARS`. Nil when another program set it, or when it
--- only names the agent.
---@param title? table
---@param pid integer
---@param agent string
---@param status? table
---@return string?
local function agent_title(title, pid, agent, status)
    if title == nil then
        return nil
    end

    local owner = type(title.owner) == 'table' and title.owner.pid or nil

    if owner ~= nil and owner ~= pid then
        return nil
    end

    local text = str(title.title)

    if text == nil then
        return nil
    end

    text = vim.trim((text:gsub('^[^%w]+', '')))

    local plain = text:lower()
    local app

    for _, record in ipairs(owned_records(status, pid)) do
        app = app or str(record.effective_app) or str(record.app)
    end

    if
        text == ''
        or plain == agent
        or (app ~= nil and (plain:gsub(' ', '-')) == app)
    then
        return nil
    end

    if vim.fn.strchars(text) > NAME_CHARS then
        return vim.trim(vim.fn.strcharpart(text, 0, NAME_CHARS - 1)) .. '…'
    end

    return text
end

---@param entry table
---@param fallback string
---@return string
local function label_or(entry, fallback)
    local label = str(entry.label)

    label = label and vim.trim(label)

    return non_empty(label) or fallback
end

--- A block's label when someone gave it one: not the name of its flavor,
--- which Rex gives every new block.
---@param block table
---@return string?
local function given_label(block)
    local label = non_empty(vim.trim(str(block.label) or ''))
    local flavor = str(block.flavor) or ''

    if label == nil or label == flavor:match('[^.]*$') then
        return nil
    end

    return label
end

---@class IterRexCandidate a terminal block that may hold an agent
---@field block string
---@field session string
---@field place string
---@field label? string
---@field here boolean
---@field rank integer

--- The terminal blocks of `view`, a session's `rex window ls --json`, tab
--- by tab in every layer, leaving out `own`.
---@param view table
---@param own? string
---@return IterRexCandidate[]
local function candidates(view, own)
    local session_id = str(view.session_id) or ''
    local session_label = label_or(view, short_id(session_id))
    local found = {}

    for position, window in
        ipairs(type(view.windows) == 'table' and view.windows or {})
    do
        local blocks = {}

        for _, layer in ipairs(window.layers or {}) do
            vim.list_extend(blocks, layer.blocks or {})
        end

        local here = own ~= nil
            and vim.iter(blocks):any(function(block)
                return block.block_id == own
            end)
        local tab = label_or(window, tostring(position))

        for _, block in ipairs(blocks) do
            local id = str(block.block_id)
            local creator = str(block.creator_name)

            if
                id ~= nil
                and id ~= own
                and (creator == nil or creator == TERMINAL)
            then
                table.insert(found, {
                    block = id,
                    session = session_id,
                    place = session_label
                        .. ' › '
                        .. tab
                        .. ' · '
                        .. short_id(id),
                    label = given_label(block),
                    here = here,
                    rank = #found + 1,
                })
            end
        end
    end

    return found
end

--- The agent in `candidate`'s block, from its replies; nil when its
--- foreground program is no agent. The agent its status report names
--- wins over the one its process names.
---@param candidate IterRexCandidate
---@param process? table
---@param status? table
---@param title? table
---@return IterRexAgent?
local function agent_of(candidate, process, status, title)
    local fg = foreground(process)

    if fg == nil then
        return nil
    end

    local agent = reported_agent(status, fg.pid) or fg.agent

    if agent == nil then
        return nil
    end

    local name = candidate.label or agent_title(title, fg.pid, agent, status)

    return {
        block = candidate.block,
        session = candidate.session,
        agent = agent,
        name = name,
        label = name ~= nil and agent .. ' · ' .. name or agent,
        pid = fg.pid,
        state = state_of(status, fg.pid),
        cwd = fg.cwd,
        here = candidate.here,
        place = candidate.place,
        rank = candidate.rank,
    }
end

--- Whether `cwd` is `root`, inside it, or a folder above it.
---@param cwd? string
---@param root string
---@return boolean
local function in_repository(cwd, root)
    if cwd == nil then
        return false
    end

    cwd, root = vim.fs.normalize(cwd), vim.fs.normalize(root)

    return cwd == root
        or vim.startswith(cwd, root .. '/')
        or vim.startswith(root, cwd .. '/')
end

--- Warn, once per Neovim, when the Rex module that opened a review for
--- `target` is older than the one this iter writes.
---@param target? IterRexTarget
local function warn_outdated(target)
    if target == nil or target.module == nil or state.warned then
        return
    end

    local ok, version = pcall(require('iter.rex.install').version)

    if ok and tostring(version) ~= target.module then
        state.warned = true
        require('iter.util').warn(
            string.format(
                'The Rex module is outdated (version %s, iter writes %d): run :Iter rex install, then rex config reload',
                target.module,
                version
            )
        )
    end
end

--- Whether Neovim runs in a Rex pane: Rex's pane variables are set and
--- `rex` runs. Asked once per session.
---@return boolean
function M.inside()
    if state.inside == nil then
        state.inside = session() ~= nil
            and require('iter.rex.cli').run({ 'version' }).code == 0
    end

    return state.inside
end

--- Read, once, the target this Neovim was started with in
--- `ITER_REX_TARGET`, `ITER_REX_PID`, `ITER_REX_OWNED` and
--- `ITER_REX_MODULE`, and whether it exists for a review at all.
local function read_env()
    if state.env_read then
        return
    end

    state.env_read = true
    state.owned = vim.env.ITER_REX_OWNED == '1'

    local block = non_empty(vim.env.ITER_REX_TARGET)

    if block ~= nil then
        state.pending = {
            block = block,
            pid = tonumber(vim.env.ITER_REX_PID),
            owned = state.owned,
            module = non_empty(vim.env.ITER_REX_MODULE),
        }
    end

    -- A Neovim started from this one, as in `:terminal`, is no review's
    -- Neovim and must not inherit the target.
    vim.env.ITER_REX_TARGET = nil
    vim.env.ITER_REX_PID = nil
    vim.env.ITER_REX_OWNED = nil
    vim.env.ITER_REX_MODULE = nil
end

--- Aim the next review that opens at an agent. A review takes the target
--- when it opens and drops it when it closes.
---@param opts { block: string, pid?: integer, owned?: boolean, module?: string }
function M.target(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.block', opts.block, 'string')
    vim.validate('opts.pid', opts.pid, 'number', true)
    vim.validate('opts.owned', opts.owned, 'boolean', true)
    vim.validate('opts.module', opts.module, 'string', true)

    read_env()
    state.pending = {
        block = opts.block,
        pid = opts.pid,
        owned = opts.owned == true,
        module = opts.module,
    }
end

--- The target waiting for the next review, which takes it: the last one
--- `target` set, else the one this Neovim was started with in
--- `ITER_REX_TARGET`, `ITER_REX_PID`, `ITER_REX_OWNED` and
--- `ITER_REX_MODULE`. The variables are read once.
---@return IterRexTarget?
function M.take()
    read_env()

    local target = state.pending

    state.pending = nil

    warn_outdated(target)

    return target
end

--- Whether this Neovim was started for a review, so it quits after an
--- approval.
---@return boolean
function M.owned()
    read_env()

    return state.owned == true
end

--- The agents in the current Rex session, in the picker's order: those in
--- this Neovim's tab first, then those working in `root`, then by label and
--- Rex's order. This Neovim's own block and shells never show. Empty when
--- Rex can't be read.
---@param root string the repository under review
---@return IterRexAgent[]
function M.agents(root)
    vim.validate('root', root, 'string')

    if session() == nil then
        return {}
    end

    local cli = require('iter.rex.cli')
    local view = decode(cli.run(scoped({ 'window', 'ls', '--json' })))

    if view == nil then
        return {}
    end

    local found = candidates(view, non_empty(vim.env.REX_BLOCK))
    local calls = {}

    for _, candidate in ipairs(found) do
        table.insert(calls, terminal_call('process', candidate.block))
        table.insert(calls, terminal_call('program_status', candidate.block))
    end

    local replies = cli.run_all(calls)
    local agents, titles = {}, {}

    for i, candidate in ipairs(found) do
        local process = decode(replies[2 * i - 1])
        local status = decode(replies[2 * i])
        local fg = foreground(process)

        if fg ~= nil and (reported_agent(status, fg.pid) or fg.agent) then
            table.insert(agents, { candidate, process, status })
            table.insert(titles, terminal_call('title', candidate.block))
        end
    end

    local title_replies = cli.run_all(titles)
    local result = {}

    for i, read in ipairs(agents) do
        local agent =
            agent_of(read[1], read[2], read[3], decode(title_replies[i]))

        if agent ~= nil then
            table.insert(result, agent)
        end
    end

    table.sort(result, function(a, b)
        if a.here ~= b.here then
            return a.here
        end

        local a_in, b_in =
            in_repository(a.cwd, root), in_repository(b.cwd, root)

        if a_in ~= b_in then
            return a_in
        end

        if a.label ~= b.label then
            return a.label < b.label
        end

        return a.rank < b.rank
    end)

    return result
end

--- Send `text` to the agent in `block` as its next message: empty its input,
--- paste the text, then press Enter. What stood in the input is lost.
--- Nothing is sent when `pid` no longer runs in the block's foreground (the
--- reply is then `gone`, as when no `pid` was recorded), or when Rex marks the
--- agent blocked, as at a permission prompt or a question, since the keys and
--- Enter would answer it. An agent that reports
--- no state gets the text too. A failed Enter after the paste still counts
--- as sent, and the block takes the focus.
---@param block string
---@param pid? integer the agent's process, as recorded when it was chosen
---@param text string
---@return IterRexSend
function M.send(block, pid, text)
    vim.validate('block', block, 'string')
    vim.validate('pid', pid, 'number', true)
    vim.validate('text', text, 'string')

    local short = short_id(block)

    if session() == nil then
        return { sent = false, reason = 'Neovim runs outside Rex' }
    end

    if pid == nil then
        return {
            sent = false,
            gone = true,
            reason = 'no agent process was recorded for ' .. short,
        }
    end

    local cli = require('iter.rex.cli')
    local replies = cli.run_all({
        scoped({ 'window', 'ls', '--json' }),
        terminal_call('process', block),
        terminal_call('program_status', block),
        terminal_call('title', block),
    })
    local view = decode(replies[1])
    local process = decode(replies[2])
    local status = decode(replies[3])
    local candidate = vim.iter(view and candidates(view) or {}):find(function(c)
        return c.block == block
    end) or {
        block = block,
        session = '',
        place = short,
        here = false,
        rank = 0,
    }
    local agent = agent_of(candidate, process, status, decode(replies[4]))
    local fg = foreground(process)

    if fg == nil or fg.pid ~= pid or agent == nil then
        return {
            sent = false,
            gone = true,
            reason = 'the agent no longer runs in ' .. short,
        }
    end

    local who = agent.label .. ' in ' .. short
    local blocked = blocked_reason(status)

    if blocked ~= nil then
        return {
            sent = false,
            label = agent.label,
            reason = who .. ' is ' .. blocked,
        }
    end

    ---@param what string
    ---@param result IterRexResult
    ---@return IterRexSend
    local function not_taken(what, result)
        local err = vim.trim(result.stderr)

        return {
            sent = false,
            label = agent.label,
            reason = 'Rex did not take '
                .. what
                .. (err ~= '' and ': ' .. err or ''),
        }
    end

    local clear = cli.run(
        scoped(vim.list_extend({ 'send-key', '-b', block }, CLEAR_KEYS))
    )

    if clear.code ~= 0 then
        return not_taken('the keys that empty the input', clear)
    end

    local paste = cli.run(
        scoped({ 'api', 'call', 'block.event', '-' }),
        vim.json.encode({
            block_id = block,
            event = { type = 'paste', payload = { text = text } },
        })
    )

    if paste.code ~= 0 then
        return not_taken('the paste', paste)
    end

    if cli.run(scoped({ 'send-key', '-b', block, 'enter' })).code ~= 0 then
        M.focus(block)

        return {
            sent = true,
            label = agent.label,
            notice = 'Enter did not reach it; press Enter in its pane',
        }
    end

    return { sent = true, label = agent.label }
end

--- The agent in a block's foreground, from the block's `process` and
--- `program_status` replies, decoded: `claude`, `codex`, …; nil when the
--- program there is no agent, such as a shell or an editor.
---@param process? table
---@param status? table
---@return string?
function M.agent_in(process, status)
    local fg = foreground(process)

    if fg == nil then
        return nil
    end

    return reported_agent(status, fg.pid) or fg.agent
end

--- Show the block in Rex, and wait until Rex has.
---@param block string
---@return boolean ok
function M.focus(block)
    vim.validate('block', block, 'string')

    if session() == nil then
        return false
    end

    return require('iter.rex.cli').run(scoped({ 'focus', block })).code == 0
end

--- Minimize the Rex popup this Neovim runs in. False when it runs in no
--- popup or Rex refuses.
---@return boolean hidden
function M.hide()
    local own = non_empty(vim.env.REX_BLOCK)

    if own == nil then
        return false
    end

    local cli = require('iter.rex.cli')
    local view = decode(cli.run(scoped({ 'window', 'ls', '--json' })))

    for _, window in ipairs(view and view.windows or {}) do
        for _, layer in ipairs(window.layers or {}) do
            local holds = vim.iter(layer.blocks or {}):any(function(block)
                return block.block_id == own
            end)

            if holds and layer.kind == 'floating' then
                return cli.run(
                    scoped({ 'api', 'call', 'session.set_layer_state', '-' }),
                    vim.json.encode({
                        layer_id = layer.layer_id,
                        state = 'minimized',
                    })
                ).code == 0
            end
        end
    end

    return false
end

--- Open a review for the agent in `opts.block`, or without a target when
--- there is no block: what the launcher of iter's Rex module asks a Neovim
--- it reuses, through `nvim --remote-expr`. The answer comes at once, and
--- the review opens on the next turn of the event loop. `busy` when the open
--- review is aimed at another agent, which keeps it; an open review without
--- a target takes this one. A Neovim started for a review stays owned, so it
--- still quits after an approval.
---@param opts { block?: string, pid?: integer, module?: string, base?: string, staged?: boolean }
---@return 'ok'|'busy'
function M.open(opts)
    vim.validate('opts', opts, 'table')
    vim.validate('opts.block', opts.block, 'string', true)
    vim.validate('opts.pid', opts.pid, 'number', true)
    vim.validate('opts.module', opts.module, 'string', true)
    vim.validate('opts.base', opts.base, 'string', true)
    vim.validate('opts.staged', opts.staged, 'boolean', true)

    local iter = require('iter')

    ---@return IterReview?
    local function open_review()
        local review = iter.current_review

        return review ~= nil and review:is_open() and review or nil
    end

    local review = open_review()

    if
        review ~= nil
        and review.rex_target ~= nil
        and review.rex_target.block ~= opts.block
    then
        return 'busy'
    end

    vim.schedule(function()
        read_env()

        local current = open_review()

        if opts.block == nil then
            iter.review({ base = opts.base, staged = opts.staged })
            return
        end

        local target = {
            block = opts.block,
            pid = opts.pid,
            owned = state.owned == true,
            module = opts.module,
        }

        if current == nil then
            M.target(target)
        elseif current.rex_target == nil then
            current.rex_target = target
            warn_outdated(target)
        elseif current.rex_target.block == opts.block then
            current.rex_target.pid = opts.pid
            current.rex_target.module = opts.module
            warn_outdated(target)
        else
            return
        end

        iter.review({ base = opts.base, staged = opts.staged })
        -- A review that opened took the target already; one that didn't
        -- open, as for an unknown ref, must not leave it to the next.
        state.pending = nil
    end)

    return 'ok'
end

return M
