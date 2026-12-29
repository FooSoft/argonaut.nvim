local function open(title, buf)
  local cfg = { width = 50, height = 9, focusable = false, noautocmd = true, relative = 'win', row = 1, col = 2 }
  return vim.api.nvim_open_win(buf, true, vim.tbl_extend('force', cfg, { title = title, border = 'rounded' }))
end

local win = open('Argonaut', vim.api.nvim_create_buf(false, true))
