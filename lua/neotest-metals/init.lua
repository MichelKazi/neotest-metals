---@module neotest-metals
---@brief A neotest adapter for Scala with multi-module project support.

local lib = require("neotest.lib")
local project = require("neotest-metals.project")
local scalatest = require("neotest-metals.frameworks.scalatest")
local utils = require("neotest-metals.utils")

---@alias neotest-metals.SummaryBehavior "always"|"on_fail"|"never"

---@class neotest-metals.Config
---@field runner? "bloop"|"sbt" Test runner to use (default: "bloop")
---@field args? string[]|fun():string[] Extra arguments for test runner
---@field framework? "scalatest" Test framework (default: "scalatest")
---@field on_complete? neotest-metals.SummaryBehavior When to show summary panel (default: "on_fail")
---@field auto_show_errors? boolean Auto-show error float on CursorHold for failed tests (default: true)
---@field jump_to_first_failure? boolean Jump to first failed test after completion (default: false)

---@type neotest.Adapter
local NeotestMetalsAdapter = { name = "neotest-metals" }

local config = {
  runner = "bloop",
  args = {},
  framework = "scalatest",
  on_complete = "on_fail",
  auto_show_errors = true,
  jump_to_first_failure = false,
}

local autocmd_group = nil

NeotestMetalsAdapter.root = lib.files.match_root_pattern("build.sbt", ".bloop", ".metals")

---@async
---@param file_path string
---@return boolean
function NeotestMetalsAdapter.is_test_file(file_path)
  if not vim.endswith(file_path, ".scala") then
    return false
  end
  if not file_path:match("/src/test/scala/") then
    return false
  end
  local file_name = string.lower(vim.fn.fnamemodify(file_path, ":t"))
  local patterns = { "test", "spec", "suite", "it" }
  for _, pattern in ipairs(patterns) do
    if file_name:find(pattern) then
      return true
    end
  end
  return false
end

---@param name string
---@param rel_path string
---@param root string
---@return boolean
function NeotestMetalsAdapter.filter_dir(name, rel_path, root)
  local skip_dirs = {
    ".git",
    ".bloop",
    ".metals",
    ".bsp",
    "target",
    "project",
    "node_modules",
  }
  for _, skip in ipairs(skip_dirs) do
    if name == skip then
      return false
    end
  end
  return true
end

local scalatest_query = [[
  (class_definition
    name: (identifier) @namespace.name)
  @namespace.definition

  (object_definition
    name: (identifier) @namespace.name)
  @namespace.definition

  (call_expression
    function: (identifier) @_func (#eq? @_func "describe")
    arguments: (arguments (string) @namespace.name))
  @namespace.definition

  (call_expression
    function: (identifier) @_func (#eq? @_func "it")
    arguments: (arguments (string) @test.name))
  @test.definition
]]

---@async
---@param path string
---@return neotest.Tree|nil
function NeotestMetalsAdapter.discover_positions(path)
  return lib.treesitter.parse_positions(path, scalatest_query, {
    nested_tests = true,
    require_namespaces = true,
  })
end

---@return string[]
local function get_args()
  if type(config.args) == "function" then
    return config.args()
  end
  return config.args or {}
end

---@return "bloop"|"sbt"
local function get_runner()
  if config.runner == "bloop" and not utils.is_bloop_available() then
    return "sbt"
  end
  return config.runner
end

---@async
---@param args neotest.RunArgs
---@return neotest.RunSpec|nil
function NeotestMetalsAdapter.build_spec(args)
  local position = args.tree:data()
  local root = NeotestMetalsAdapter.root(position.path)

  if not root then
    vim.notify("neotest-metals: Could not find project root", vim.log.levels.ERROR)
    return nil
  end

  local proj = project.detect_project(position.path, root)
  if not proj then
    vim.notify("neotest-metals: Could not detect project for " .. position.path, vim.log.levels.ERROR)
    return nil
  end

  local runner = get_runner()
  local extra_args = get_args()
  local command = scalatest.build_command(runner, proj, args.tree, extra_args)

  return {
    command = command,
    cwd = root,
    context = {
      project = proj,
      runner = runner,
      file = position.path,
    },
  }
end

---@async
---@param spec neotest.RunSpec
---@param result neotest.StrategyResult
---@param tree neotest.Tree
---@return table<string, neotest.Result>
function NeotestMetalsAdapter.results(spec, result, tree)
  local results = {}

  local success, lines = pcall(lib.files.read_lines, result.output)
  if not success then
    for _, node in tree:iter_nodes() do
      local pos = node:data()
      if pos.type == "test" then
        results[pos.id] = { status = "failed", output = result.output }
      end
    end
    return results
  end

  utils.clear_test_errors()
  local parsed_results = scalatest.parse_results(lines)

  for _, node in tree:iter_nodes() do
    local pos = node:data()

    if pos.type == "test" then
      local test_result = scalatest.match_result(parsed_results, pos.id)
      if test_result then
        results[pos.id] = {
          status = test_result.status,
          output = result.output,
          short = test_result.output,
        }
        if test_result.status == "failed" then
          utils.store_test_error(pos.id, test_result.output or "Test failed", {
            path = pos.path,
            range = pos.range,
          })
        end
      end
    elseif pos.type == "namespace" or pos.type == "file" then
      local has_failed = false
      local has_passed = false

      for _, child in node:iter_nodes() do
        local child_pos = child:data()
        if child_pos.type == "test" and results[child_pos.id] then
          if results[child_pos.id].status == "failed" then
            has_failed = true
          elseif results[child_pos.id].status == "passed" then
            has_passed = true
          end
        end
      end

      if has_failed then
        results[pos.id] = { status = "failed", output = result.output }
      elseif has_passed then
        results[pos.id] = { status = "passed", output = result.output }
      end
    end
  end

  vim.schedule(function()
    local has_failures = false
    for _, res in pairs(results) do
      if res.status == "failed" then
        has_failures = true
        break
      end
    end

    local should_show = config.on_complete == "always"
      or (config.on_complete == "on_fail" and has_failures)

    if should_show then
      require("neotest").summary.open()
    end

    if config.jump_to_first_failure and has_failures then
      local first_failed = utils.get_first_failed()
      if first_failed and first_failed.path and first_failed.range then
        vim.cmd("edit " .. vim.fn.fnameescape(first_failed.path))
        vim.api.nvim_win_set_cursor(0, { first_failed.range[1] + 1, 0 })
      end
    end
  end)

  return results
end

local function setup_auto_show_errors()
  if autocmd_group then
    vim.api.nvim_del_augroup_by_id(autocmd_group)
    autocmd_group = nil
  end

  if not config.auto_show_errors then
    return
  end

  autocmd_group = vim.api.nvim_create_augroup("neotest-metals-auto-errors", { clear = true })

  vim.api.nvim_create_autocmd("CursorHold", {
    group = autocmd_group,
    pattern = "*.scala",
    callback = function()
      -- I tried using neotest.state.positions() but it wasn't working
      -- so I'm just gonna reinvent the wheel here - see utils._failed_positions
      utils.show_nearest_test_error(true)
    end,
  })
end

---@param opts neotest-metals.Config
---@return neotest.Adapter
local function setup(opts)
  opts = opts or {}

  if opts.runner then
    config.runner = opts.runner
  end
  if opts.args then
    config.args = opts.args
  end
  if opts.framework then
    config.framework = opts.framework
  end
  if opts.on_complete then
    config.on_complete = opts.on_complete
  end
  if opts.auto_show_errors ~= nil then
    config.auto_show_errors = opts.auto_show_errors
  end
  if opts.jump_to_first_failure ~= nil then
    config.jump_to_first_failure = opts.jump_to_first_failure
  end

  vim.schedule(setup_auto_show_errors)

  return NeotestMetalsAdapter
end

function NeotestMetalsAdapter.show_error()
  utils.show_nearest_test_error()
end

setmetatable(NeotestMetalsAdapter, {
  __call = function(_, opts)
    return setup(opts)
  end,
})

return NeotestMetalsAdapter
