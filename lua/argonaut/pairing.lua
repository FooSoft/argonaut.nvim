local Cursor = require('argonaut.cursor')
local Options = require('argonaut.options')

local Pairing = {}
Pairing.__index = Pairing

function Pairing.new(open, close)
    local pair = {
        open = open,
        close = close
    }

    return setmetatable(pair, Pairing)
end

function Pairing.from_brace(brace)
    local all_pairs = {
        { '(', ')' },
        { '[', ']' },
        { '{', '}' },
        { '<', '>' },
    }

    for _, pair in ipairs(all_pairs) do
        if pair[1] == brace or pair[2] == brace then
            return Pairing.new(pair[1], pair[2])
        end
    end
end

-- Syntax tree nodes enclosing an angle bracket token, by role.
local angle_operator_nodes = { 'binary', 'comparison', 'shift', 'operator', 'assignment' }
local angle_bracket_nodes = { 'type_arg', 'type_param', 'template_arg', 'template_param', 'generic', 'bracketed_type' }

local function node_type_matches(node_type, patterns)
    for _, pattern in ipairs(patterns) do
        if node_type:find(pattern, 1, true) then
            return true
        end
    end
    return false
end

-- Returns whether treesitter parses an angle bracket as an operator, or nil if unknown.
local function treesitter_is_operator(cursor)
    local bufnr = vim.api.nvim_get_current_buf()
    local ok, node = pcall(function()
        -- Prefer the highlighter's parser, whose language need not match 'filetype'.
        local highlighter = vim.treesitter.highlighter.active[bufnr]
        local parser = highlighter and highlighter.tree or vim.treesitter.get_parser(bufnr)
        if not parser then
            return nil
        end
        parser:parse()
        -- The bracket itself is anonymous; the smallest named node is its construct.
        local row, col = cursor.row - 1, cursor.col - 1
        return parser:named_node_for_range({ row, col, row, col + 1 }, { ignore_injections = true })
    end)
    if not ok or not node then
        return nil
    end

    local node_type = node:type():lower()
    if node_type_matches(node_type, angle_bracket_nodes) then
        return false
    elseif node_type_matches(node_type, angle_operator_nodes) then
        return true
    end
end

-- Angle brackets double as operators. Treesitter decides when it recognizes the
-- construct; otherwise these forms never delimit a range. Shifts are not listed:
-- '<<' may open a qualified path such as <<T as Trait>::K, V>, and '>>' may close
-- nested generics such as vector<vector<T>>.
function Pairing.is_operator(cursor)
    local value = cursor:get_value()
    if value ~= '<' and value ~= '>' then
        return false
    end

    local operator = treesitter_is_operator(cursor)
    if operator ~= nil then
        return operator
    end

    local line = vim.fn.getline(cursor.row)
    local before = line:sub(cursor.col - 1, cursor.col - 1)
    local after = line:sub(cursor.col + 1, cursor.col + 1)
    if value == '<' then
        return after == '='
    else
        return after == '=' or before == '-' or before == '='
    end
end

function Pairing:get_escaped()
    local escape_func = function(brace_raw)
        if brace_raw == '[' or brace_raw == ']' then
            return '\\' .. brace_raw
        else
            return brace_raw
        end
    end

    return Pairing.new(
        escape_func(self.open),
        escape_func(self.close)
    )
end

function Pairing:find_closest_pair(allow_current)
    local stop_cursor = self:find_closest(true, allow_current)
    if stop_cursor then
        local start_cursor = self:find_closest(false, allow_current)
        if start_cursor then
            return { start_cursor = start_cursor, stop_cursor = stop_cursor }
        end
    end
end

function Pairing:find_closest(forward, allow_current)
    local ignore_list = {}

    -- searchpairpos excludes the current brace. Also skip its mate when looking
    -- for the surrounding list, so a cursor on a nested brace selects its parent.
    if not allow_current then
        local cursor_1 = Cursor.get_current()
        local pairing = Pairing.from_brace(cursor_1:get_value())
        if pairing then
            local cursor_2 = pairing:find_closest(forward, true)
            if cursor_2 and cursor_1:get_value() ~= cursor_2:get_value() then
                table.insert(ignore_list, cursor_2)
            end
        end
    end

    -- W disables buffer wrapping, n preserves the cursor, and b searches backward.
    local flags = 'Wnb'
    if forward then
        flags = 'Wn'
    end

    local ignore_func = function()
        -- During this callback, Vim places the cursor at the candidate match.
        local cursor = Cursor.get_current()
        if cursor:is_comment() or cursor:is_string() or Pairing.is_operator(cursor) then
            return true
        end

        for _, ignore_cursor in ipairs(ignore_list) do
            if ignore_cursor == cursor then
                return true
            end
        end

        return false
    end

    local escaped_pair = self:get_escaped()
    local row_limit = Options.query('limit_rows', self)
    local stop_row = math.max(1, Cursor.get_current().row + (forward and row_limit or -row_limit))
    local cursor = Cursor.new(unpack(vim.fn.searchpairpos(
        escaped_pair.open,
        '',
        escaped_pair.close,
        flags,
        ignore_func,
        stop_row
    )))

    if cursor:is_valid() then
        return cursor
    end
end

return Pairing
