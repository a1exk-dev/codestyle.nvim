-- The hand-written cases of a Language Plugin's tests (home ADR-0003, home
-- ADR-0011): the folders `test/cases/<name>/`. A missing folder means nothing
-- to run.

local M = {}

--- A hand-written case folder.
---@class codestyle.testing.HandCase
---@field name string
---@field dir string
---@field input string
---@field input_path string
---@field output? string nil when the folder has no `output.*`
---@field codestyle string the text of `codestyle.json`, or `{}` without one
---@field range? string the text of `range`

---@param path string
---@return string?
local function read(path)
  local file = io.open(path, 'rb')
  if not file then
    return nil
  end
  local text = file:read('*a')
  file:close()
  return text
end

---@param dir string
---@param pattern string
---@return string[]
local function glob(dir, pattern)
  local found = vim.fn.globpath(dir, pattern, false, true)
  table.sort(found)
  return found
end

--- The hand-written cases, by name.
---@param cases_dir string
---@return codestyle.testing.HandCase[]
function M.read(cases_dir)
  local cases = {}
  for _, input in ipairs(glob(cases_dir, '*/input.*')) do
    local dir = vim.fs.dirname(input)
    local output = glob(dir, 'output.*')[1]
    table.insert(cases, {
      name = vim.fs.basename(dir),
      dir = dir,
      input = read(input) or '',
      input_path = input,
      output = output and read(output),
      codestyle = read(vim.fs.joinpath(dir, 'codestyle.json')) or '{}',
      range = read(vim.fs.joinpath(dir, 'range')),
    })
  end
  return cases
end

return M
