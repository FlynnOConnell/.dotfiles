-- Markdown is edited as plain text: LazyVim's markdown extra brings an
-- in-buffer renderer and a browser preview, both off.
local dir_vault = vim.fn.expand("~/repos/arctic-lake/")

return {
  { "MeanderingProgrammer/render-markdown.nvim", enabled = false },
  { "iamcco/markdown-preview.nvim", enabled = false },
  {
    "mfussenegger/nvim-lint",
    opts = {
      linters = {
        -- notes in the vault are not held to markdownlint's rules
        ["markdownlint-cli2"] = {
          condition = function(ctx)
            return not vim.startswith(ctx.filename, dir_vault)
          end,
        },
      },
    },
  },
}
