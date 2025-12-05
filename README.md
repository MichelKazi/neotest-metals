# neotest-metals

A [neotest](https://github.com/nvim-neotest/neotest) adapter for Scala projects with multi-module SBT support.

## Features

- Multi-module SBT project support (detects project from file path)
- ScalaTest AnyFunSpec style support (`describe`/`it` blocks)
- Bloop runner (fast, default) with SBT fallback
- Gutter icons showing test pass/fail status
- Jump to failing tests from neotest panel
- Test output in neotest output panel

## Requirements

- Neovim 0.9+
- [neotest](https://github.com/nvim-neotest/neotest)
- [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter) with Scala parser
- [plenary.nvim](https://github.com/nvim-lua/plenary.nvim)
- [bloop](https://scalacenter.github.io/bloop/) (recommended) or sbt

## Installation

### lazy.nvim

```lua
{
  "nvim-neotest/neotest",
  dependencies = {
    "nvim-neotest/nvim-nio",
    "nvim-lua/plenary.nvim",
    "antoinemadec/FixCursorHold.nvim",
    "nvim-treesitter/nvim-treesitter",
    -- Use local path during development:
    { dir = "~/projects/neotest-metals" },
    -- Or from GitHub once published:
    -- "mkazi/neotest-metals",
  },
  config = function()
    require("neotest").setup({
      adapters = {
        require("neotest-metals")({
          runner = "bloop",  -- "bloop" (default) or "sbt"
          framework = "scalatest",
        }),
      },
    })
  end,
}
```

## Configuration

```lua
require("neotest-metals")({
  -- Test runner: "bloop" (default, faster) or "sbt"
  runner = "bloop",

  -- Test framework (currently only scalatest is supported)
  framework = "scalatest",

  -- Extra arguments passed to the test runner
  -- Can be a table or a function returning a table
  args = {},
})
```

## Keybindings

Add these keybindings to your config (customize as needed):

```lua
vim.keymap.set("n", "<leader>tt", function()
  require("neotest").run.run()
end, { desc = "Run nearest test" })

vim.keymap.set("n", "<leader>tf", function()
  require("neotest").run.run(vim.fn.expand("%"))
end, { desc = "Run test file" })

vim.keymap.set("n", "<leader>ts", function()
  require("neotest").summary.toggle()
end, { desc = "Toggle test summary" })

vim.keymap.set("n", "<leader>to", function()
  require("neotest").output.open({ enter = true })
end, { desc = "Open test output" })

vim.keymap.set("n", "<leader>tp", function()
  require("neotest").output_panel.toggle()
end, { desc = "Toggle output panel" })

vim.keymap.set("n", "[t", function()
  require("neotest").jump.prev({ status = "failed" })
end, { desc = "Jump to previous failed test" })

vim.keymap.set("n", "]t", function()
  require("neotest").jump.next({ status = "failed" })
end, { desc = "Jump to next failed test" })
```

## Multi-Module Project Support

This adapter supports multi-module SBT projects by detecting the project name from the file path.

For a project structure like:

```
my-project/
├── build.sbt
├── module-a/
│   └── src/test/scala/com/example/MySpec.scala
└── module-b/
    └── src/test/scala/com/example/OtherSpec.scala
```

The adapter will automatically detect `module-a` or `module-b` as the project name and run tests with:

```bash
# With bloop:
bloop test module-a-test -o com.example.MySpec -- -z "test name"

# With sbt:
sbt "module-a/testOnly com.example.MySpec -- -z \"test name\""
```

## Supported Test Styles

Currently supports ScalaTest AnyFunSpec style:

```scala
class MySpec extends AnyFunSpec with Matchers {
  describe("feature") {
    it("should do something") {
      // test code
    }

    it("should do another thing") {
      // test code
    }
  }
}
```

## Troubleshooting

### Tests not discovered

1. Ensure the file is under `src/test/scala/`
2. Ensure the filename contains "test", "spec", or "suite"
3. Check that TreeSitter Scala parser is installed: `:TSInstall scala`

### Project not detected

1. Ensure your project follows standard SBT layout with modules in subdirectories
2. Check that the file path contains `/<module>/src/test/`

### Bloop not working

1. Ensure bloop is installed and in your PATH
2. Run `bloop projects` to verify bloop can see your projects
3. If bloop fails, set `runner = "sbt"` as fallback

## Contributing

Contributions welcome! Please open issues for bug reports and feature requests.

## License

MIT
