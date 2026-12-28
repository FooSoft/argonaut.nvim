if vim.g.argonaut_loaded then
    return
else
    vim.g.argonaut_loaded = true
end

local function complete(choices)
    return function(arg_lead)
        return vim.tbl_filter(function(choice)
            return vim.startswith(choice, arg_lead)
        end, require('argonaut')[choices])
    end
end

-- Mappings pass their count through v:count, e.g. "3<leader>n" or "d2ia".
local function get_count(ctx)
    return ctx.count > 0 and ctx.count or vim.v.count1
end

vim.api.nvim_create_user_command(
    'ArgonautFit',
    function()
        require('argonaut').fit()
    end,
    { desc = 'Unwrap the brace range at the cursor if it fits, otherwise wrap it' }
)

vim.api.nvim_create_user_command(
    'ArgonautInspect',
    function()
        require('argonaut').inspect()
    end,
    { desc = 'Print the parsed brace range at the cursor' }
)

vim.api.nvim_create_user_command(
    'ArgonautObject',
    function(ctx)
        require('argonaut').object(ctx.fargs[1], get_count(ctx))
    end,
    { nargs = 1, count = 0, complete = complete('object_modes'), desc = 'Select or move by argument' }
)

vim.api.nvim_create_user_command(
    'ArgonautReflow',
    function()
        require('argonaut').reflow(false)
    end,
    { desc = 'Reformat the brace range at the cursor' }
)

vim.api.nvim_create_user_command(
    'ArgonautSwap',
    function(ctx)
        require('argonaut').swap(ctx.fargs[1], get_count(ctx))
    end,
    { nargs = 1, count = 0, complete = complete('swap_directions'), desc = 'Swap the argument at the cursor with a neighbor' }
)

vim.api.nvim_create_user_command(
    'ArgonautToggle',
    function()
        require('argonaut').reflow(true)
    end,
    { desc = 'Wrap or unwrap the brace range at the cursor' }
)
