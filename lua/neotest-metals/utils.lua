---@module neotest-metals.utils
---@brief Utility functions for neotest-metals.

local lib = require("neotest.lib")

local M = {}

M._test_errors = {}

-- I tried using neotest.state.positions() but it wasn't working
-- so I'm just gonna reinvent the wheel here - see init.lua
M._failed_positions = {}

M._shown_errors = {}

---@param str string
---@return string
function M.strip_ansi(str)
  local result = str
    :gsub("\x1b%[%d+;%d+;%d+;%d+;%d+m", "")
    :gsub("\x1b%[%d+;%d+;%d+;%d+m", "")
    :gsub("\x1b%[%d+;%d+;%d+m", "")
    :gsub("\x1b%[%d+;%d+m", "")
    :gsub("\x1b%[%d+m", "")
    :gsub("\x1b%[%dm", "")
  return result
end

---@param str string
---@return string
function M.strip_sbt_prefix(str)
  return str:gsub("^%[info%] ", ""):gsub("^%[error%] ", "")
end

---@param file_path string
---@return string Package name with trailing dot, or empty string if no package
function M.get_package_name(file_path)
  local success, lines = pcall(lib.files.read_lines, file_path)
  if not success or not lines or #lines == 0 then
    return ""
  end

  local line = lines[1]
  if vim.startswith(line, "package") then
    local package = vim.split(line, " ")[2]
    if package then
      return package .. "."
    end
  end
  return ""
end

---@param name string
---@return string
function M.strip_quotes(name)
  return name:gsub('^"', ""):gsub('"$', ""):gsub("^'", ""):gsub("'$", "")
end

---@param position neotest.Position
---@return string
function M.get_position_name(position)
  if position.type == "test" or position.type == "namespace" then
    return M.strip_quotes(position.name)
  end
  return position.name
end

---@param file_path string
---@param class_name string
---@return string
function M.get_full_class_name(file_path, class_name)
  local package = M.get_package_name(file_path)
  return package .. class_name
end

---@return boolean
function M.is_bloop_available()
  local handle = io.popen("which bloop 2>/dev/null")
  if not handle then
    return false
  end
  local result = handle:read("*a")
  handle:close()
  return result and result ~= ""
end

---@return string[]
function M.get_bloop_projects()
  local handle = io.popen("bloop projects 2>/dev/null")
  if not handle then
    return {}
  end
  local result = handle:read("*a")
  handle:close()

  if not result or result == "" then
    return {}
  end

  local projects = {}
  for line in result:gmatch("[^\r\n]+") do
    if line and line ~= "" then
      table.insert(projects, line)
    end
  end
  return projects
end

---@param position_id string
---@param error_output string|nil
---@param position? {path: string, range: number[]}
function M.store_test_error(position_id, error_output, position)
  if error_output and error_output ~= "" then
    M._test_errors[position_id] = error_output
    if position then
      M._failed_positions[position_id] = position
    end
  else
    M._test_errors[position_id] = nil
    M._failed_positions[position_id] = nil
  end
end

---@param position_id string
---@return string|nil
function M.get_test_error(position_id)
  return M._test_errors[position_id]
end

---@return {id: string, path: string, range: number[], error: string}|nil
function M.get_first_failed()
  for id, pos in pairs(M._failed_positions) do
    return {
      id = id,
      path = pos.path,
      range = pos.range,
      error = M._test_errors[id],
    }
  end
  return nil
end

function M.clear_test_errors()
  M._test_errors = {}
  M._failed_positions = {}
  M._shown_errors = {}
end

---@param error_text string
---@param opts? {title?: string}
function M.show_error_float(error_text, opts)
  opts = opts or {}
  local title = opts.title or "Test Error"

  if not error_text or error_text == "" then
    vim.notify("No error details available", vim.log.levels.INFO)
    return
  end

  local lines = vim.split(error_text, "\n")

  local max_width = 80
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, #line)
  end
  width = math.min(width + 2, max_width)
  local height = math.min(#lines, 20)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_buf_set_option(buf, "modifiable", false)
  vim.api.nvim_buf_set_option(buf, "bufhidden", "wipe")

  local win_opts = {
    relative = "cursor",
    row = 1,
    col = 0,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " " .. title .. " ",
    title_pos = "center",
  }

  local win = vim.api.nvim_open_win(buf, true, win_opts)
  vim.api.nvim_win_set_option(win, "winhl", "Normal:DiagnosticError,FloatBorder:DiagnosticError")

  local close_keys = { "q", "<Esc>", "<CR>" }
  for _, key in ipairs(close_keys) do
    vim.keymap.set("n", key, function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end, { buffer = buf, nowait = true })
  end

  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = buf,
    once = true,
    callback = function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end,
  })
end

---@param auto? boolean If true, only show on first line and only once per test
function M.show_nearest_test_error(auto)
  local file_path = vim.fn.expand("%:p")
  local cursor_line = vim.fn.line(".") - 1

  for id, pos in pairs(M._failed_positions) do
    if pos.path == file_path and pos.range then
      local start_line = pos.range[1]
      local end_line = pos.range[3] or start_line

      local match = false
      if auto then
        match = cursor_line == start_line and not M._shown_errors[id]
      else
        match = cursor_line >= start_line and cursor_line <= end_line
      end

      if match then
        local error_text = M._test_errors[id]
        if error_text then
          M._shown_errors[id] = true
          M.show_error_float(error_text, { title = "Test Failed" })
          return
        end
      end
    end
  end

  if not auto then
    vim.notify("No error details for this test", vim.log.levels.INFO)
  end
end

function M.debug_failed_positions()
  local count = 0
  for id, pos in pairs(M._failed_positions) do
    count = count + 1
    print(string.format("ID: %s, path: %s, range: %s", id, pos.path, vim.inspect(pos.range)))
  end
  if count == 0 then
    print("No failed positions stored")
  end
end

return M
