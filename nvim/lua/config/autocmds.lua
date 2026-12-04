-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

local dir_vault = vim.fn.expand("~/repos/arctic-lake/")

-- Markdown: the wrapped lines of a list item hang under the item's text
-- (list:-1 indents by the width of the 'formatlistpat' match, the bullet or
-- number), and those of an indented paragraph keep its indent.
-- Notes in the vault are not spell-checked (lazyvim_wrap_spell turns spell on for markdown).
vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown",
  callback = function(event)
    vim.opt_local.breakindent = true
    vim.opt_local.breakindentopt = "list:-1"
    if vim.startswith(vim.api.nvim_buf_get_name(event.buf), dir_vault) then
      vim.opt_local.spell = false
    end
  end,
})
