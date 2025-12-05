---@module neotest-metals.frameworks.scalatest
---@brief ScalaTest framework support (AnyFunSpec style with describe/it blocks).

local utils = require("neotest-metals.utils")

local M = {}

M.TEST_PASSED = "passed"
M.TEST_FAILED = "failed"
M.TEST_SKIPPED = "skipped"

---@param project string
---@param class_name string|nil
---@param test_name string|nil
---@param extra_args string[]
---@return string[]
function M.build_bloop_command(project, class_name, test_name, extra_args)
  local cmd = { "bloop", "test", project .. "-test" }

  for _, arg in ipairs(extra_args or {}) do
    table.insert(cmd, arg)
  end

  if class_name then
    table.insert(cmd, "-o")
    table.insert(cmd, class_name)
  end

  if test_name then
    table.insert(cmd, "--")
    table.insert(cmd, "-z")
    table.insert(cmd, test_name)
  end

  return cmd
end

---@param project string
---@param class_name string|nil
---@param test_name string|nil
---@param extra_args string[]
---@return string[]
function M.build_sbt_command(project, class_name, test_name, extra_args)
  local cmd = { "sbt", "--no-colors" }

  for _, arg in ipairs(extra_args or {}) do
    table.insert(cmd, arg)
  end

  if class_name then
    local test_cmd = project .. "/testOnly " .. class_name
    if test_name then
      test_cmd = test_cmd .. ' -- -z "' .. test_name .. '"'
    end
    table.insert(cmd, test_cmd)
  else
    table.insert(cmd, project .. "/test")
  end

  return cmd
end

---@param runner "bloop"|"sbt"
---@param project string
---@param tree neotest.Tree
---@param extra_args string[]
---@return string[]
function M.build_command(runner, project, tree, extra_args)
  local position = tree:data()
  local class_name = nil
  local test_name = nil

  if position.type == "test" then
    test_name = utils.get_position_name(position)
    local parent = tree:parent()
    while parent do
      local parent_data = parent:data()
      if parent_data.type == "namespace" then
        class_name = utils.get_full_class_name(position.path, utils.get_position_name(parent_data))
        break
      end
      parent = parent:parent()
    end
  elseif position.type == "namespace" then
    class_name = utils.get_full_class_name(position.path, utils.get_position_name(position))
  elseif position.type == "file" then
    for _, child in tree:iter_nodes() do
      local child_data = child:data()
      if child_data.type == "namespace" then
        class_name = utils.get_full_class_name(position.path, utils.get_position_name(child_data))
        break
      end
    end
  end

  if runner == "bloop" then
    return M.build_bloop_command(project, class_name, test_name, extra_args)
  else
    return M.build_sbt_command(project, class_name, test_name, extra_args)
  end
end

---@param line string
---@return string|nil test_name
---@return string|nil status
local function parse_test_line(line)
  if not vim.startswith(line, "-") then
    return nil, nil
  end

  if line:match("%*%*%* FAILED %*%*%*$") then
    local test_name = line:match("^%- (.+) %*%*%* FAILED %*%*%*$")
    return test_name, M.TEST_FAILED
  else
    local test_name = line:match("^%- (.+)$")
    if test_name then
      return test_name, M.TEST_PASSED
    end
  end

  return nil, nil
end

---@param raw_line string
---@return number|nil indent level (number of leading spaces)
---@return string|nil describe block name
local function parse_describe_line(raw_line)
  local line = utils.strip_sbt_prefix(utils.strip_ansi(raw_line))
  if line:match("^%s*%-") then
    return nil, nil
  end
  local indent, name = line:match("^(%s*)(%S.*)$")
  if indent and name and not name:match("%*%*%*") then
    return #indent, vim.trim(name)
  end
  return nil, nil
end

-- simpler approach: just key by test name since neotest position IDs don't include describe blocks
---@param output_lines string[]
---@return table<string, {status: string, output: string|nil}>
function M.parse_results(output_lines)
  local results = {}
  local last_failed_test_name = nil
  local error_output = {}

  for _, raw_line in ipairs(output_lines) do
    local line = vim.trim(utils.strip_sbt_prefix(utils.strip_ansi(raw_line)))

    local test_name, status = parse_test_line(line)
    if test_name and status then
      if last_failed_test_name and #error_output > 0 then
        results[last_failed_test_name].output = table.concat(error_output, "\n")
      end

      results[test_name] = {
        status = status,
        output = nil,
      }

      if status == M.TEST_FAILED then
        last_failed_test_name = test_name
        error_output = {}
      else
        last_failed_test_name = nil
        error_output = {}
      end
    elseif last_failed_test_name and line ~= "" then
      error_output[#error_output + 1] = line
    end
  end

  if last_failed_test_name and #error_output > 0 then
    results[last_failed_test_name].output = table.concat(error_output, "\n")
  end

  return results
end

function M.debug_parse(output_lines)
  local parsed = M.parse_results(output_lines)
  for key, result in pairs(parsed) do
    print(string.format("KEY: %s | status: %s | output: %s", key, result.status, result.output and "yes" or "no"))
  end
end

--- extracts just the test name from position_id
--- position_id format: "path::ClassName::test_name" (neotest doesn't capture describe blocks)
---@param position_id string
---@return string|nil
local function extract_test_name_from_position_id(position_id)
  local segments = vim.split(position_id, "::", { plain = true })
  if #segments < 3 then
    return nil
  end
  -- last segment is always the test name
  return utils.strip_quotes(segments[#segments])
end

---@param test_results table<string, {status: string, output: string|nil}>
---@param position_id string
---@return {status: string, output: string|nil}|nil
function M.match_result(test_results, position_id)
  local test_name = extract_test_name_from_position_id(position_id)
  if not test_name then
    return nil
  end

  return test_results[test_name]
end

return M
