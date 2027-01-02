require("lazyload").on_vim_enter(function()
  vim.api.nvim_create_autocmd("PackChanged", {
    callback = function(ev)
      local name, kind = ev.data.spec.name, ev.data.kind
      if name == "diffbandit.nvim" and (kind == "install" or kind == "update") then
        if not ev.data.active then
          vim.cmd.packadd("diffbandit.nvim")
        end
        package.loaded["diffbandit.native_install"] = nil
        -- Installs libdiffbandit_ffi for in-process LuaJIT FFI; diffbandit.nvim
        -- does not use the standalone diffbandit CLI binary on PATH.
        require("diffbandit").install_native({})
      end
    end,
  })

  vim.pack.add({
    { src = "https://github.com/CoreyKaylor/diffbandit.nvim", version = vim.version.range("*") },
  })

  require("diffbandit").setup({})
end)
