-- The hand-written cases of a Language Plugin's tests (home ADR-0003, home
-- ADR-0011): the folders `test/cases/<name>/`. A folder with a `scheme.xml` is
-- an import case, each other folder with an `input.*` a format case. A missing
-- folder means nothing to run.

local M = {}

--- A hand-written case folder.
---@class codestyle.testing.HandCase
---@field name string
---@field dir string
---@field codestyle? string the text of `codestyle.json`; nil without one
---@field scheme_path? string the path of `scheme.xml`; nil for a format case

--- A case that formats `input.*` with the values of `codestyle.json`.
---@class codestyle.testing.FormatCase: codestyle.testing.HandCase
---@field codestyle string the text of `codestyle.json`, or `{}` without one
---@field input string
---@field input_path string
---@field output? string nil when the folder has no `output.*`
---@field range? string the text of `range`

--- A case that imports `scheme.xml`, which must give the values of `codestyle.json`.
---@class codestyle.testing.ImportCase: codestyle.testing.HandCase
---@field scheme_path string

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

---@param dir string
---@return codestyle.testing.HandCase
local function hand_case(dir)
  return {
    name = vim.fs.basename(dir),
    dir = dir,
    codestyle = read(vim.fs.joinpath(dir, 'codestyle.json')),
  }
end

--- The hand-written cases, by name.
---@param cases_dir string
---@return codestyle.testing.HandCase[]
function M.read(cases_dir)
  local cases = {} ---@type codestyle.testing.HandCase[]
  local imports = {} ---@type table<string, true> the folders of the import cases
  for _, path in ipairs(glob(cases_dir, '*/scheme.xml')) do
    local case = hand_case(vim.fs.dirname(path))
    case.scheme_path = path
    imports[case.dir] = true
    table.insert(cases, case)
  end
  for _, input in ipairs(glob(cases_dir, '*/input.*')) do
    local dir = vim.fs.dirname(input)
    if not imports[dir] then
      local case = hand_case(dir) --[[@as codestyle.testing.FormatCase]]
      local output = glob(dir, 'output.*')[1]
      case.codestyle = case.codestyle or '{}'
      case.input = read(input) or ''
      case.input_path = input
      case.output = output and read(output)
      case.range = read(vim.fs.joinpath(dir, 'range'))
      table.insert(cases, case)
    end
  end
  table.sort(cases, function(a, b)
    return a.name < b.name
  end)
  return cases
end

return M
