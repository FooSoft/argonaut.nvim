local options_current = {
    brace_last_indent = false,
    brace_last_wrap = true,
    brace_pad = false,
    comma_last = false,
    comma_prefix = false,
    comma_prefix_indent = false,
    fit_cols = 0,
    limit_cols = 512,
    limit_rows = 64,
    notify = false,
    by_filetype = {
        go = { comma_last = true },
    },
}

local options_default = vim.deepcopy(options_current)

-- Options queried with a brace pairing may also be tables keyed by opening brace.
local schema = {
    brace_last_indent = { type = 'boolean', per_brace = true },
    brace_last_wrap = { type = 'boolean', per_brace = true },
    brace_pad = { type = 'boolean', per_brace = true },
    comma_last = { type = 'boolean', per_brace = true },
    comma_prefix = { type = 'boolean', per_brace = true },
    comma_prefix_indent = { type = 'boolean', per_brace = true },
    fit_cols = { type = 'count', per_brace = true },
    limit_cols = { type = 'count', per_brace = true },
    limit_rows = { type = 'count', per_brace = true },
    notify = { type = 'boolean' },
}

local brace_keys = { ['('] = true, ['['] = true, ['{'] = true, ['<'] = true, ['*'] = true }

local function check_scalar(spec, value)
    if spec.type == 'count' then
        return type(value) == 'number' and value >= 0 and value % 1 == 0, 'a non-negative integer'
    end
    return type(value) == spec.type, 'a ' .. spec.type
end

local function check_option(name, value, path, errors)
    local spec = schema[name]
    if not spec then
        table.insert(errors, string.format('%s: unknown option', path))
        return false
    end

    if type(value) == 'table' and spec.per_brace then
        local valid = true
        for key, sub_value in pairs(value) do
            local sub_path = string.format('%s[%s]', path, vim.inspect(key))
            local ok, expected = check_scalar(spec, sub_value)
            if not brace_keys[key] then
                table.insert(errors, sub_path .. ": expected an opening brace or '*' key")
                valid = false
            elseif not ok then
                table.insert(errors, string.format('%s: expected %s, got %s', sub_path, expected, vim.inspect(sub_value)))
                valid = false
            end
        end
        return valid
    end

    local ok, expected = check_scalar(spec, value)
    if not ok then
        local suffix = spec.per_brace and ' or a per-brace table' or ''
        table.insert(errors, string.format('%s: expected %s%s, got %s', path, expected, suffix, vim.inspect(value)))
    end
    return ok
end

-- Returns a copy of options without invalid entries, and descriptions of those entries.
local function sanitize(options)
    local errors = {}
    if type(options) ~= 'table' then
        return {}, { string.format('expected a table, got %s', vim.inspect(options)) }
    end

    local result = {}
    for name, value in pairs(options) do
        if name == 'by_filetype' then
            if type(value) ~= 'table' then
                table.insert(errors, 'by_filetype: expected a table keyed by filetype')
            else
                result.by_filetype = {}
                for filetype, filetype_options in pairs(value) do
                    local path = 'by_filetype.' .. tostring(filetype)
                    if type(filetype) ~= 'string' or type(filetype_options) ~= 'table' then
                        table.insert(errors, path .. ': expected a table of options keyed by filetype name')
                    else
                        result.by_filetype[filetype] = {}
                        for sub_name, sub_value in pairs(filetype_options) do
                            if check_option(sub_name, sub_value, path .. '.' .. tostring(sub_name), errors) then
                                result.by_filetype[filetype][sub_name] = sub_value
                            end
                        end
                    end
                end
            end
        elseif check_option(name, value, tostring(name), errors) then
            result[name] = value
        end
    end

    table.sort(errors)
    return result, errors
end

local function merge_table(target, source)
    for key, value in pairs(source) do
        if type(target[key]) == 'table' and type(value) == 'table' then
            merge_table(target[key], value)
        else
            -- Later setup calls must not mutate tables supplied by the caller.
            target[key] = vim.deepcopy(value)
        end
    end
end

local function query_with_pairing(value, pairing)
    -- Only nil falls back: an explicit false overrides a wildcard or global value.
    if type(value) == 'table' and pairing then
        local sub_value = value[pairing.open]
        if sub_value == nil then
            value = value['*']
        else
            value = sub_value
        end
    end

    return value
end

local function query(name, pairing)
    -- Resolve per-brace values within the filetype override before global options.
    local options_current_by_filetype = options_current.by_filetype[vim.bo.filetype]
    if options_current_by_filetype then
        local value = query_with_pairing(options_current_by_filetype[name], pairing)
        if value ~= nil then
            return value
        end
    end

    local value = query_with_pairing(options_current[name], pairing)
    if value == nil then
        -- A per-brace table without '*' leaves other braces at their defaults.
        value = options_default[name]
    end
    return value
end

-- Invalid entries are reported and skipped so a typo cannot break startup.
local function setup(options)
    local valid, errors = sanitize(options or {})
    if #errors > 0 then
        vim.notify('argonaut: ignoring invalid setup options:\n  ' .. table.concat(errors, '\n  '), vim.log.levels.WARN)
    end
    merge_table(options_current, valid)
end

return {
    setup = setup,
    query = query,
}
