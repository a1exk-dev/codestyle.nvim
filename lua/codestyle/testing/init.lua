-- `codestyle.testing` (home ADR-0003, home ADR-0011, ADR-0016): the run that a
-- Language Plugin repo calls from `test/run.lua` over its hand-written cases.
-- It is public and versioned with `api`. An unexpected failure fails the run,
-- and so does an unexpected pass, so the list of expected failures only
-- shrinks. It ignores the flag of a Flagged Option.
--
-- Each folder of `cases_dir` is one case, with the id `case/<name>`:
--
--   A format case formats `input.*` with the stored values of `codestyle.json`,
--   over the lines of `range` when it has one, and must give `output.*`. It
--   runs twice (ADR-0016). `ctx.filetype` is the filetype that
--   `vim.filetype.match` finds for the name of `input.*`, and `spec.parsers`
--   gives the parsers of that filetype, else of `default`.
--
--   An import case has a hand-written `scheme.xml`, a `<code_scheme>` (ADR-0010),
--   and a `codestyle.json`. The check imports `scheme.xml` as the Menu does. The
--   import must give exactly the stored values of `codestyle.json` for the
--   tested language. The case also fails when the import reports an unknown
--   field, an invalid value, or a part that it cannot convert, in any language.
--   A field of `left_out` is correct. The check does not read an `input.*` in
--   the same folder.
--
--   An import case has two limits:
--
--   - The check compares all values that the import gives. Thus `codestyle.json`
--     must also list each value that is equal to its default. A save in the Menu
--     leaves out these values.
--   - The import skips each element and language block that no installed plugin
--     reads, and the case does not fail. Thus a wrong `element` or `language` in
--     the `scheme` module shows only as a missing value. Expect at least one
--     value from the element and one from the language block.
--
--   require('codestyle.testing').main({
--     language = 'php',
--     cases_dir = 'test/cases',
--     expected_failures = dofile('test/expected_failures.lua'),
--   })

local cases = require('codestyle.testing.cases')
local checks = require('codestyle.testing.checks')

---@alias codestyle.testing.Verdict
---| 'pass' the check passed and was not expected to fail
---| 'fail' an unexpected failure
---| 'expected_failure' a failure that `expected_failures` lists
---| 'unexpected_pass' a listed check that passes, or a listed id that no check has

--- The result of one case id.
---@class codestyle.testing.Result
---@field id string
---@field verdict codestyle.testing.Verdict
---@field message? string why it failed or passed unexpectedly
---@field reason? string why it is expected to fail

---@class codestyle.testing.Counts
---@field pass integer
---@field fail integer
---@field expected_failure integer
---@field unexpected_pass integer

---@class codestyle.testing.Report
---@field language string
---@field ok boolean true when no result is unexpected and the run could start
---@field error? string why the run could not start
---@field results codestyle.testing.Result[] the cases by name, then stale listed ids
---@field counts codestyle.testing.Counts
---@field notices string[] what the Core reported while it loaded the plugins

---@class codestyle.testing.Opts
---@field language string the language id of the tested plugin
---@field cases_dir? string the hand-written cases, `test/cases`
---@field expected_failures? table<string, string> case id → reason

local M = {}

---@param results codestyle.testing.Result[]
---@return codestyle.testing.Counts
local function count(results)
  local counts = { pass = 0, fail = 0, expected_failure = 0, unexpected_pass = 0 }
  for _, result in ipairs(results) do
    counts[result.verdict] = counts[result.verdict] + 1
  end
  return counts
end

--- The parsers of all lists of a spec, each once, `default` first.
---@param parsers table<string, string[]>
---@return string[]
local function all_parsers(parsers)
  local filetypes = vim.tbl_keys(parsers)
  table.sort(filetypes, function(a, b)
    return a ~= b and (a == 'default' or b ~= 'default' and a < b)
  end)
  local names = {} ---@type string[]
  for _, filetype in ipairs(filetypes) do
    for _, name in ipairs(parsers[filetype]) do
      if not vim.list_contains(names, name) then
        table.insert(names, name)
      end
    end
  end
  return names
end

--- A case whose own filetype has no installed parser fails alone, so only a
--- language with none at all stops the run.
---@param registry codestyle.Registry
---@param language string
---@return string? problem why the run cannot start
local function start_problem(registry, language)
  local status = registry.status(language)
  if not status then
    return ('no installed Language Plugin has the language id "%s"'):format(language)
  elseif status.kind == 'refused' or status.kind == 'formatting_off' then
    return ('the Language Plugin of "%s" is not used: %s'):format(language, status.reason)
  end
  local names = all_parsers((registry.get(language) --[[@as codestyle.Spec]]).parsers)
  if #require('codestyle.parsers').installed(names) == 0 then
    return ('no parser of "%s" is installed: %s'):format(language, table.concat(names, ', '))
  end
end

--- Runs the checks and returns the report. It changes no file.
---@param opts codestyle.testing.Opts
---@return codestyle.testing.Report
function M.run(opts)
  local messages = {} ---@type string[]
  -- The same wiring as the editor's, with no choices of `setup{}`, and the
  -- messages kept for the report.
  local core = require('codestyle.instance').new({
    notify = function(message)
      table.insert(messages, message)
    end,
  })
  local registry = core.registry
  ---@type codestyle.testing.Report
  local report = { language = opts.language, ok = false, results = {}, counts = count({}), notices = messages }

  local problem = start_problem(registry, opts.language)
  if problem then
    report.error = problem
    return report
  end
  local deps = {
    registry = registry,
    format_run = core.format_run,
    language = opts.language,
    draft = core.draft,
    -- The Menu's import, but without its notices: the outcome of a case tells what the import found.
    scheme_xml = require('codestyle.scheme_xml').new({
      importer = require('codestyle.scheme_xml.importer').new({ registry = registry }),
      notices = require('codestyle.notices').new({ notify = function() end }),
    }),
  }

  local listed = opts.expected_failures or {}
  local seen = {} ---@type table<string, true>
  local results = report.results
  for _, case in ipairs(opts.cases_dir and cases.read(opts.cases_dir) or {}) do
    local id = 'case/' .. case.name
    seen[id] = true
    local outcome = case.scheme_path and checks.import(case --[[@as codestyle.testing.ImportCase]], deps)
      or checks.format(case --[[@as codestyle.testing.FormatCase]], deps)
    ---@type codestyle.testing.Result
    local result = { id = id, verdict = outcome.status, message = outcome.message }
    local reason = listed[id] ---@type string?
    if reason and outcome.status == 'fail' then
      result.verdict, result.reason = 'expected_failure', reason
    elseif reason and outcome.status == 'pass' then
      result.verdict, result.reason = 'unexpected_pass', reason
      result.message = 'passes, but expected_failures lists it: ' .. reason
    end
    table.insert(results, result)
  end
  local stale = vim.tbl_keys(listed)
  table.sort(stale)
  for _, id in ipairs(stale) do
    if not seen[id] then
      table.insert(results, {
        id = id,
        verdict = 'unexpected_pass',
        reason = listed[id],
        message = 'no such case, but expected_failures lists it: ' .. listed[id],
      })
    end
  end

  report.counts = count(results)
  report.ok = report.counts.fail == 0 and report.counts.unexpected_pass == 0
  return report
end

--- The report as text: each unexpected result, then one line of totals.
---@param report codestyle.testing.Report
---@return string
function M.format(report)
  local lines = {} ---@type string[]
  for _, message in ipairs(report.notices) do
    table.insert(lines, message)
  end
  if report.error then
    table.insert(lines, ('ERROR codestyle.testing %s: %s'):format(report.language, report.error))
    return table.concat(lines, '\n') .. '\n'
  end
  for _, result in ipairs(report.results) do
    if result.verdict == 'fail' then
      table.insert(lines, ('FAIL %s: %s'):format(result.id, result.message))
    elseif result.verdict == 'unexpected_pass' then
      table.insert(lines, ('UNEXPECTED PASS %s: %s'):format(result.id, result.message))
    end
  end
  local counts = report.counts
  table.insert(
    lines,
    ('codestyle.testing %s: %d passed, %d failed, %d expected failures, %d unexpected passes'):format(
      report.language,
      counts.pass,
      counts.fail,
      counts.expected_failure,
      counts.unexpected_pass
    )
  )
  return table.concat(lines, '\n') .. '\n'
end

--- Runs the checks, prints the report and exits Neovim: status 0 when every result is
--- expected, else 1. For `nvim --headless -l test/run.lua`.
---@param opts codestyle.testing.Opts
function M.main(opts)
  local report = M.run(opts)
  io.stdout:write(M.format(report))
  io.stdout:flush()
  os.exit(report.ok and 0 or 1)
end

return M
