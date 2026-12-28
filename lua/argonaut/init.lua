local Builder = require('argonaut.builder')
local Cursor  = require('argonaut.cursor')
local Log     = require('argonaut.log')
local Options = require('argonaut.options')
local Range   = require('argonaut.range')

local object_modes = { 'inner', 'outer', 'previous', 'next', 'beginning', 'end' }
local swap_directions = { 'next', 'previous' }

-- Commands do nothing when they cannot act safely; optionally explain why.
local function fail(reason)
    if Options.query('notify') then
        vim.notify('argonaut: ' .. reason, vim.log.levels.WARN)
    end
    return false
end

local function check_choice(kind, value, choices)
    if vim.tbl_contains(choices, value) then
        return true
    end
    vim.notify(
        string.format('argonaut: invalid %s %q (expected %s)', kind, tostring(value), table.concat(choices, ', ')),
        vim.log.levels.ERROR
    )
    return false
end

-- Returns the argument under the cursor and the character or brace it resolved to.
local function find_param()
    local range, reason = Range.find_closest(false)
    if not range then
        return nil, nil, reason
    end

    local trace = range:hit_test(Cursor.get_current())
    if not trace then
        return nil, nil, 'no argument at cursor'
    end

    local source_cursor = range:hit_search(trace, 1)
    -- Drop the character/brace frame to address the containing argument.
    table.remove(trace, #trace)
    return range:hit_search(trace, 1), source_cursor
end

local function render(range, wrapped)
    local cursor = Cursor.get_current()
    local trace = range:hit_test(cursor)
    -- Resolve padding to an argument character; the builder tracks its new position
    -- without reparsing output that may exceed the input parsing limits.
    local source_cursor = range.start_cursor
    if trace then
        source_cursor = range:hit_search(trace, 1)
    elseif cursor == range.stop_cursor then
        source_cursor = range.stop_cursor
    end

    local line_first = vim.fn.getline(range.start_cursor.row)
    local line_last = vim.fn.getline(range.stop_cursor.row)

    local indent_prefix = line_first:match('^%s*')
    local range_prefix = line_first:sub(#indent_prefix + 1, range.start_cursor.col - 1)
    local range_suffix = line_last:sub(range.stop_cursor.col + 1)

    local builder = Builder.new(indent_prefix, source_cursor)
    builder:write(range_prefix)
    range:write(builder, wrapped)
    builder:write(range_suffix)
    builder:endline()
    return builder
end

local function reflow(toggle_wrapping)
    local range, reason = Range.find_closest(false)
    if not range then
        return fail(reason)
    end

    local wrapped = range:is_wrapped()
    if toggle_wrapping then
        wrapped = not wrapped
    end
    render(range, wrapped):output(range.start_cursor.row, range.stop_cursor.row)
    return true
end

-- Joins the range onto one line if every resulting line fits, otherwise wraps it.
local function fit()
    local range, reason = Range.find_closest(false)
    if not range then
        return fail(reason)
    end

    local width = range:query_option('fit_cols')
    if width == 0 then
        width = vim.bo.textwidth > 0 and vim.bo.textwidth or 79
    end

    local builder = render(range, false)
    for _, line in ipairs(builder.buffer) do
        if vim.fn.strdisplaywidth(line) > width then
            builder = render(range, true)
            break
        end
    end
    builder:output(range.start_cursor.row, range.stop_cursor.row)
    return true
end

local function inspect()
    local range, reason = Range.find_closest(false)
    if not range then
        print('argonaut: ' .. reason)
        return
    end

    range:dump(Log.new())
    local trace = range:hit_test(Cursor.get_current())
    if trace then
        print(vim.inspect(trace))
    end
end

local function object(mode, count)
    if not check_choice('object mode', mode, object_modes) then
        return false
    end

    local param, _, reason = find_param()
    if not param then
        return fail(reason)
    end

    local ok
    ok, reason = param:object(mode, count)
    if not ok then
        return fail(reason)
    end
    return true
end

-- Returns the text and 0-based, end-exclusive bounds of an argument without padding.
local function get_param_text(param)
    local start_cursor = param:get_first_unpadded_cell():get_start_cursor()
    local stop_cursor = param:get_last_unpadded_cell():get_stop_cursor()
    local start = { start_cursor.row - 1, start_cursor.col - 1 }
    local stop = { stop_cursor.row - 1, stop_cursor.col - 1 + #stop_cursor:get_value() }
    return vim.api.nvim_buf_get_text(0, start[1], start[2], stop[1], stop[2], {}), start, stop
end

-- Returns the 0-based position just past text inserted at pos.
local function advance(pos, lines)
    if #lines == 1 then
        return { pos[1], pos[2] + #lines[1] }
    end
    return { pos[1] + #lines - 1, #lines[#lines] }
end

local function swap_once(direction)
    local param, source_cursor, reason = find_param()
    if not param then
        return fail(reason)
    end

    local other
    if direction == 'next' then
        other = param:get_next()
    else
        other = param:get_previous()
    end
    if not other then
        return fail('no ' .. direction .. ' argument')
    end

    local first, second = param, other
    if other.index < param.index then
        first, second = other, param
    end

    local first_text, first_start, first_stop = get_param_text(first)
    local second_text, second_start, second_stop = get_param_text(second)
    local gap = vim.api.nvim_buf_get_text(0, first_stop[1], first_stop[2], second_start[1], second_start[2], {})

    -- Replace the later argument first so the earlier bounds stay valid.
    vim.api.nvim_buf_set_text(0, second_start[1], second_start[2], second_stop[1], second_stop[2], first_text)
    vim.api.nvim_buf_set_text(0, first_start[1], first_start[2], first_stop[1], first_stop[2], second_text)

    -- Keep the cursor at the same place within the moved argument.
    local old_start = param == first and first_start or second_start
    local new_start = first_start
    if param == first then
        new_start = advance(advance(first_start, second_text), gap)
    end
    local row_offset = source_cursor.row - 1 - old_start[1]
    local col = source_cursor.col - 1
    if row_offset == 0 then
        col = new_start[2] + col - old_start[2]
    end
    Cursor.new(new_start[1] + row_offset + 1, col + 1):set_current()
    return true
end

-- Moves the argument under the cursor count places in the given direction.
local function swap(direction, count)
    if not check_choice('swap direction', direction, swap_directions) then
        return false
    end

    for i = 1, math.max(1, count or 1) do
        if not swap_once(direction) then
            return i > 1
        end
    end
    return true
end

return {
    fit = fit,
    inspect = inspect,
    object = object,
    object_modes = object_modes,
    reflow = reflow,
    setup = Options.setup,
    swap = swap,
    swap_directions = swap_directions,
}
