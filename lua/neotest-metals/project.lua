---Project detection for multi-module Scala builds.
---@module neotest-metals.project

local utils = require("neotest-metals.utils")

local M = {}

---Extract project name from file path.
---Looks for pattern: /<project-name>/src/test/scala/
---@param file_path string
---@return string|nil Project name or nil if not found
function M.get_project_from_path(file_path)
  -- Match: /<project-name>/src/test/ or /<project-name>/src/main/
  local project = file_path:match("/([^/]+)/src/test/")
  if project then
    return project
  end

  -- Also check main source for running from non-test files
  project = file_path:match("/([^/]+)/src/main/")
  return project
end

---Get project name from bloop by matching file path to source directories.
---@param file_path string
---@param root_dir string
---@return string|nil Project name or nil if not found
function M.get_project_from_bloop(file_path, root_dir)
  local bloop_dir = root_dir .. "/.bloop"

  -- Check if .bloop directory exists
  local stat = vim.loop.fs_stat(bloop_dir)
  if not stat or stat.type ~= "directory" then
    return nil
  end

  -- Read bloop project files
  local handle = vim.loop.fs_scandir(bloop_dir)
  if not handle then
    return nil
  end

  while true do
    local name, type = vim.loop.fs_scandir_next(handle)
    if not name then
      break
    end

    if type == "file" and name:match("%.json$") then
      local project_name = name:gsub("%.json$", "")
      -- Skip -test suffix projects for now, we'll add it when needed
      if not project_name:match("-test$") then
        local json_path = bloop_dir .. "/" .. name
        local json_file = io.open(json_path, "r")
        if json_file then
          local content = json_file:read("*a")
          json_file:close()

          -- Simple check: see if file_path is under this project's directory
          local project_dir = root_dir .. "/" .. project_name
          if file_path:find(project_dir, 1, true) then
            return project_name
          end
        end
      end
    end
  end

  return nil
end

---Get the test project name (with -test suffix if needed for bloop).
---@param project string
---@param runner string "bloop" or "sbt"
---@return string
function M.get_test_project_name(project, runner)
  if runner == "bloop" then
    -- Bloop uses separate -test projects
    return project .. "-test"
  end
  return project
end

---Detect the project for a given file path.
---Tries path-based detection first, then falls back to bloop.
---@param file_path string
---@param root_dir string
---@return string|nil Project name or nil if not found
function M.detect_project(file_path, root_dir)
  -- Strategy 1: Path-based detection (most reliable for multi-module)
  local project = M.get_project_from_path(file_path)
  if project then
    return project
  end

  -- Strategy 2: Bloop project matching
  project = M.get_project_from_bloop(file_path, root_dir)
  if project then
    return project
  end

  -- Strategy 3: For single-module projects, try to find the project name
  -- from the root directory name
  local root_name = root_dir:match("([^/]+)$")
  if root_name then
    return root_name
  end

  return nil
end

return M
