-- The checks of `codestyle.testing` (home ADR-0011): each hand-written case
-- becomes one check with a case id. A check formats through the one Format
-- Run, twice (ADR-0016).

local code_style = require('codestyle.code_style')
local migrations = require('codestyle.migrations')

--- What one check found.
---@class codestyle.testing.Outcome
---@field status 'pass'|'fail'
---@field message? string why it failed

--- One check with its case id.
---@class codestyle.testing.Check
---@field id string `case/<name>`
---@field run fun(): codestyle.testing.Outcome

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

--- The checks of the cases, in their order.
---@param cases codestyle.testing.HandCase[]
---@param deps { registry: codestyle.Registry, format_run: codestyle.FormatRun, language: string, parser: string }
---@return codestyle.testing.Check[]
function M.of(cases, deps)
  local registry = deps.registry
  local spec = registry.get(deps.language) --[[@as codestyle.Spec]]

  --- Formats a text twice through the Format Run and compares the first output with the
  --- expected text and the second with the first.
  ---@param request { input: string, expected: string, languages: table, path: string, root: string, range?: codestyle.Range }
  ---@return codestyle.testing.Outcome
  local function format(request)
    local lines, final = to_lines(request.input)
    local style = code_style.new({ version = 1, languages = request.languages }, registry)
    local outputs = {}
    for run = 1, 2 do
      local result, failure = deps.format_run.run({
        lines = vim.deepcopy(lines),
        language = deps.language,
        parser = deps.parser,
        code_style = style,
        range = request.range,
        path = request.path,
        root = request.root,
        arrangement = 'auto',
      })
      if not result then
        return fail('the Language Plugin failed: ' .. (failure --[[@as codestyle.FormatFailure]]).message)
      end
      local text = table.concat(result.lines, result.fileformat == 'dos' and '\r\n' or '\n')
      outputs[run] = final and text .. (result.fileformat == 'dos' and '\r\n' or '\n') or text
    end
    if outputs[1] ~= request.expected then
      return fail('the output differs:\n' .. diff(request.expected, outputs[1]))
    end
    if outputs[2] ~= outputs[1] then
      return fail(
        'a second run gave another output, so the Language Plugin keeps state between runs:\n'
          .. diff(outputs[1], outputs[2])
      )
    end
    return { status = 'pass' }
  end

  ---@param case codestyle.testing.HandCase
  ---@return codestyle.testing.Outcome
  local function check_case(case)
    if not case.output then
      return fail('the case has no output file')
    end
    local ok, stored = pcall(vim.json.decode, case.codestyle)
    if not ok or type(stored) ~= 'table' or vim.islist(stored) and next(stored) ~= nil then
      return fail('codestyle.json is not a JSON object: ' .. tostring(stored))
    end
    local range ---@type codestyle.Range?
    if case.range then
      local first, last = case.range:match('^%s*(%d+)[%s,]+(%d+)%s*$')
      if not first then
        return fail(('the range "%s" is not two line numbers'):format(vim.trim(case.range)))
      end
      range = { start_row = tonumber(first) - 1, end_row = tonumber(last) - 1 }
    end
    return format({
      input = case.input,
      expected = case.output,
      languages = { [deps.language] = migrations.apply(spec.migrations or {}, stored) },
      path = case.input_path,
      root = case.dir,
      range = range,
    })
  end

  return vim.tbl_map(function(case)
    return {
      id = 'case/' .. case.name,
      run = function()
        return check_case(case)
      end,
    }
  end, cases)
end

return M
