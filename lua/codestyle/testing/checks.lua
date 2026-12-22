-- The checks of `codestyle.testing` (home ADR-0011) for one hand-written case.
-- A format case formats through the one Format Run, twice (ADR-0016). An import
-- case imports into a Draft, as the Menu does (ADR-0010).

local code_style = require('codestyle.code_style')
local json = require('codestyle.json')
local migrations = require('codestyle.migrations')
local parsers_of = require('codestyle.parsers')
local selector = require('codestyle.selector')
local tree = require('codestyle.tree')

--- What the check of one case found.
---@class codestyle.testing.Outcome
---@field status 'pass'|'fail'
---@field message? string why it failed

local M = {}

---@param message string
---@return codestyle.testing.Outcome
local function fail(message)
  return { status = 'fail', message = message }
end

--- The lines of a text, and whether it ends with a newline.
---@param text string
---@return string[]
---@return boolean
local function to_lines(text)
  local final = text:sub(-1) == '\n'
  return vim.split(final and text:sub(1, -2) or text, '\n', { plain = true }), final
end

--- The changes from one text to another, as unified hunks without context.
---@param from string
---@param to string
---@return string
local function diff(from, to)
  local text_diff = vim.text and vim.text.diff or vim.diff ---@diagnostic disable-line: deprecated
  return text_diff(from, to, { ctxlen = 0 }) --[[@as string]]
end

--- The language's stored values in the text of a `codestyle.json`, migrated as in a Code Style file.
---@param text string
---@param deps { registry: codestyle.Registry, language: string }
---@return table? stored
---@return string? problem
local function stored_values(text, deps)
  local ok, stored = pcall(vim.json.decode, text)
  if not ok or type(stored) ~= 'table' or vim.islist(stored) and next(stored) ~= nil then
    return nil, 'codestyle.json is not a JSON object: ' .. tostring(stored)
  end
  local spec = deps.registry.get(deps.language) --[[@as codestyle.Spec]]
  return migrations.apply(spec.migrations or {}, stored)
end

--- Formats a case twice and compares the first output with the expected text and the
--- second with the first.
---@param case codestyle.testing.FormatCase
---@param deps { registry: codestyle.Registry, format_run: codestyle.FormatRun, language: string }
---@return codestyle.testing.Outcome
function M.format(case, deps)
  if not case.output then
    return fail('the case has no output file')
  end
  local stored, problem = stored_values(case.codestyle, deps)
  if not stored then
    return fail(problem --[[@as string]])
  end
  -- The case formats as a buffer of its input file would (ADR-0015).
  local filetype = vim.filetype.match({ filename = vim.fs.basename(case.input_path) })
  local spec = deps.registry.get(deps.language) --[[@as codestyle.Spec]]
  local names = selector.parser_names(spec.parsers, filetype or '')
  local parsers = parsers_of.installed(names)
  if #parsers == 0 then
    return fail(('no parser of "%s" is installed: %s'):format(deps.language, table.concat(names, ', ')))
  end
  local range ---@type codestyle.Range?
  if case.range then
    local first, last = case.range:match('^%s*(%d+)[%s,]+(%d+)%s*$')
    if not first then
      return fail(('the range "%s" is not two line numbers'):format(vim.trim(case.range)))
    end
    range = { start_row = tonumber(first) - 1, end_row = tonumber(last) - 1 }
  end

  local style = code_style.new({ version = 1, languages = { [deps.language] = stored } }, deps.registry)
  local lines, final = to_lines(case.input)
  local outputs = {}
  for run = 1, 2 do
    local result, failure = deps.format_run.run({
      lines = vim.deepcopy(lines),
      language = deps.language,
      filetype = filetype,
      parsers = parsers,
      code_style = style,
      range = range,
      path = case.input_path,
      root = case.dir,
      arrangement = 'auto',
    })
    if not result then
      return fail('the Language Plugin failed: ' .. (failure --[[@as codestyle.FormatFailure]]).message)
    end
    local text = table.concat(result.lines, result.fileformat == 'dos' and '\r\n' or '\n')
    outputs[run] = final and text .. (result.fileformat == 'dos' and '\r\n' or '\n') or text
  end
  if outputs[1] ~= case.output then
    return fail('the output differs:\n' .. diff(case.output, outputs[1]))
  end
  if outputs[2] ~= outputs[1] then
    return fail(
      'a second run gave another output, so the Language Plugin keeps state between runs:\n'
        .. diff(outputs[1], outputs[2])
    )
  end
  return { status = 'pass' }
end

--- The values of a tree of stored values by dotted key. A list is one value, and so is an
--- empty object below the root.
---@param stored table
---@return table<string, any>
local function by_key(stored)
  local values = {} ---@type table<string, any>
  ---@param node table
  ---@param prefix string
  local function collect(node, prefix)
    for name, value in pairs(node) do
      if tree.is_object(value) and next(value) ~= nil then
        collect(value, prefix .. name .. '.')
      else
        values[prefix .. name] = value
      end
    end
  end
  collect(stored, '')
  return values
end

--- A stored value on one line, as `codestyle.json` has it.
---@param value any
---@return string
local function show(value)
  if value == nil then
    return 'no value'
  end
  -- JSON escapes the newlines inside strings, so each raw newline is layout.
  return (vim.trim(json.encode(value)):gsub('\n *', ' '))
end

--- One line for each key whose value differs, by key.
---@param expected table stored values
---@param actual table stored values
---@return string[]
local function value_differences(expected, actual)
  local wanted, given = by_key(expected), by_key(actual)
  local keys = vim.tbl_keys(vim.tbl_extend('keep', wanted, given))
  table.sort(keys)
  local lines = {} ---@type string[]
  for _, key in ipairs(keys) do
    if not vim.deep_equal(wanted[key], given[key]) then
      table.insert(lines, ('%s: expected %s, got %s'):format(key, show(wanted[key]), show(given[key])))
    end
  end
  return lines
end

--- One line for each unknown field, invalid value and part that the import cannot convert.
---@param languages codestyle.LanguageImport[]
---@return string[]
local function import_problems(languages)
  local lines = {} ---@type string[]
  for _, each in ipairs(languages) do
    for _, field in ipairs(each.unknown) do
      table.insert(lines, ('%s: unknown field %s'):format(each.id, field))
    end
    for _, invalid in ipairs(each.invalid) do
      local line = '%s: invalid value of %s for %s: %s'
      table.insert(lines, line:format(each.id, invalid.field, invalid.key, invalid.message))
    end
    for _, skipped in ipairs(each.not_converted) do
      table.insert(lines, ('%s: cannot convert %s: %s'):format(each.id, skipped.part, skipped.reason))
    end
  end
  return lines
end

--- Imports the Scheme XML of a case into an empty Draft and compares the stored values of the
--- tested language with `codestyle.json`.
---@param case codestyle.testing.ImportCase
---@param deps { registry: codestyle.Registry, language: string, draft: (fun(scope: codestyle.Scope, root?: string): codestyle.Draft?, codestyle.BrokenFile?), scheme_xml: codestyle.SchemeXml }
---@return codestyle.testing.Outcome
function M.import(case, deps)
  if not deps.registry.get(deps.language).scheme then
    return fail('the Language Plugin has no `scheme` module, so it imports nothing')
  end
  if not case.codestyle then
    return fail('the case has no codestyle.json')
  end
  local expected, problem = stored_values(case.codestyle, deps)
  if not expected then
    return fail(problem --[[@as string]])
  end
  -- The case folder has no `.codestyle.json`, so its Draft starts empty: the
  -- user's own Code Style does not reach the case.
  local draft = assert(deps.draft('project', case.dir))
  local report, failure = deps.scheme_xml.import(draft, { path = case.scheme_path })
  if not report then
    return fail('the import failed: ' .. failure)
  end
  local actual = (draft.code_style().raw().languages or {})[deps.language] or {}
  local problems = vim.list_extend(value_differences(expected, actual), import_problems(report.languages))
  if #problems > 0 then
    return fail('the import of scheme.xml is wrong:\n' .. table.concat(problems, '\n'))
  end
  return { status = 'pass' }
end

return M
