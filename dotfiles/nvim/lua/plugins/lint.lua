return {
  "mfussenegger/nvim-lint",
  opts = {
    linters = {
      -- OpenTofu-only syntax fails `terraform validate`. Wrap the built-in function:
      -- a table would replace it and drop its args and parser.
      terraform_validate = function()
        local linter = require("lint.linters.terraform_validate")()
        if vim.fn.executable("tofu") == 1 then
          linter.cmd = "tofu"
        end
        return linter
      end,
    },
    linters_by_ft = {
      bash = { "shellcheck" },
      zsh = { "shellcheck" },
      sh = { "shellcheck" },
      shell = { "shellcheck" },
    },
  },
}
