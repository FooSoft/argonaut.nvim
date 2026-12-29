-- Minimal config for recording the demo with demo/record.py.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
vim.opt.runtimepath:prepend(root)
vim.o.termguicolors = true
vim.o.number = true
vim.o.showmode = true
vim.o.showcmd = true
vim.o.ruler = false
vim.o.laststatus = 0
vim.o.swapfile = false
vim.o.expandtab = true
vim.o.shiftwidth = 2

vim.api.nvim_create_autocmd('FileType', {
    pattern = 'lua',
    callback = function(ev)
        pcall(vim.treesitter.start, ev.buf)
    end,
})

require('argonaut').setup({ brace_pad = { ['{'] = true }, notify = true })

vim.keymap.set({ 'x', 'o' }, 'ia', '<cmd>ArgonautObject inner<cr>')
vim.keymap.set({ 'x', 'o' }, 'aa', '<cmd>ArgonautObject outer<cr>')
vim.keymap.set({ 'n', 'x', 'o' }, ']a', '<cmd>ArgonautObject next<cr>')
vim.keymap.set({ 'n', 'x', 'o' }, '[a', '<cmd>ArgonautObject previous<cr>')
