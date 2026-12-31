require("lazyload").on_vim_enter(function()
  vim.pack.add({
    { src = "https://github.com/CoreyKaylor/diffbandit.nvim", version = vim.version.range("*") },
  })

  require("diffbandit").setup({})
end)
