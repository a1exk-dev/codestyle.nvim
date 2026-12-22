-- `codestyle.testing` (home ADR-0011, ADR-0016): the run that Language Plugin
-- repos call over their hand-written cases. The fake `lua` plugin has its cases
-- in `tests/fixtures/codestyle-lua.nvim/test/`. Tests call the public `run{}` in
-- a child and read its report; the exit status and the bench script are checked
-- on a real `nvim -l` process.

local H = dofile('tests/helpers.lua')
local expect = MiniTest.expect

local root = vim.fs.normalize(vim.fn.fnamemodify('.', ':p')):gsub('/$', '')
local lua_test = root .. '/tests/fixtures/codestyle-lua.nvim/test'

local child = H.new_child()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child:setup({ plugins = { 'codestyle-lua.nvim', 'codestyle-stateful.nvim' } })
    end,
    post_case = function()
      child:teardown()
    end,
  },
})

--- Runs `codestyle.testing` in the child; default: the fake `lua` cases, nothing expected to fail.
---@param opts? table
---@return table report
local function run(opts)
  opts = vim.tbl_extend('force', {
    language = 'lua',
    cases_dir = lua_test .. '/cases',
    expected_failures = {},
  }, opts or {})
  return child.lua("return require('codestyle.testing').run(...)", { opts })
end

--- The result of one case id.
---@param report table
---@param id string
---@return table
local function result(report, id)
  ---@param each table
  return vim.iter(report.results):find(function(each)
    return each.id == id
  end) or error('no result ' .. id .. ' in ' .. vim.inspect(report.results))
end

---@param report table
---@param id string
---@return string
local function verdict(report, id)
  return result(report, id).verdict
end

--- Writes case folders of the fake `lua` and returns their parent folder.
---@param cases table<string, { codestyle: table, input: string, output: string }> name → files
---@return string
local function temp_cases(cases)
  local dir = child.paths.root .. '/cases'
  for name, case in pairs(cases) do
    child:write_file(('%s/%s/codestyle.json'):format(dir, name), case.codestyle)
    child:write_file(('%s/%s/input.lua'):format(dir, name), case.input)
    child:write_file(('%s/%s/output.lua'):format(dir, name), case.output)
  end
  return dir
end

T['expected failures'] = MiniTest.new_set()

T['expected failures']['a listed failure passes the run; a listed pass fails it'] = function()
  local report = run({ expected_failures = { ['case/todo_marker'] = 'the fake ignores TODO markers' } })
  expect.equality(verdict(report, 'case/todo_marker'), 'expected_failure')
  expect.equality(result(report, 'case/todo_marker').reason, 'the fake ignores TODO markers')
  expect.equality(report.ok, true)

  report = run({
    expected_failures = {
      ['case/todo_marker'] = 'the fake ignores TODO markers',
      ['case/assign'] = 'listed by mistake',
    },
  })
  local passed = result(report, 'case/assign')
  expect.equality(passed.verdict, 'unexpected_pass')
  expect.equality(passed.message, 'passes, but expected_failures lists it: listed by mistake')
  expect.equality(report.ok, false)
end

T['expected failures']['a listed id that no case has fails the run'] = function()
  local report = run({
    expected_failures = {
      ['case/todo_marker'] = 'the fake ignores TODO markers',
      ['case/gone'] = 'an old case',
    },
  })

  expect.equality(result(report, 'case/gone').verdict, 'unexpected_pass')
  expect.equality(result(report, 'case/gone').message, 'no such case, but expected_failures lists it: an old case')
  expect.equality(report.ok, false)
end

T['Flagged Option'] = MiniTest.new_set()

-- `conversion.double_quotes` of the fake is flagged: it keeps the escape of `\'`.
local flagged = { conversion = { double_quotes = true } }
local matching = { codestyle = flagged, input = "x='a'\n", output = 'x="a"\n' }
local differing = { codestyle = flagged, input = "x='it\\'s'\n", output = 'x="it\'s"\n' }

for _, row in ipairs({
  {
    name = 'a failing case fails the run',
    cases = { matching = matching, differing = differing },
    verdicts = { ['case/differing'] = 'fail', ['case/matching'] = 'pass' },
    ok = false,
  },
  {
    name = 'a run whose cases all pass is correct',
    cases = { matching = matching },
    verdicts = { ['case/matching'] = 'pass' },
    ok = true,
  },
  {
    name = 'a listed failing case is an expected failure',
    cases = { differing = differing },
    expected_failures = { ['case/differing'] = 'escaped quotes' },
    verdicts = { ['case/differing'] = 'expected_failure' },
    ok = true,
  },
}) do
  T['Flagged Option'][row.name] = function()
    local report = run({ cases_dir = temp_cases(row.cases), expected_failures = row.expected_failures })

    local verdicts = {}
    for _, each in ipairs(report.results) do
      verdicts[each.id] = each.verdict
    end
    expect.equality(verdicts, row.verdicts)
    expect.equality(report.ok, row.ok)
  end
end

T['cases'] = MiniTest.new_set()

T['cases']['case folders run with their codestyle.json and an optional range'] = function()
  local report = run()

  expect.equality(verdict(report, 'case/assign'), 'pass')
  expect.equality(verdict(report, 'case/range'), 'pass')
end

T['cases']['a case whose output differs fails'] = function()
  local cases = temp_cases({ wrong = { codestyle = {}, input = 'x=1\n', output = 'x = 1\n' } })

  local report = run({ cases_dir = cases })

  expect.equality(result(report, 'case/wrong').message, 'the output differs:\n@@ -1 +1 @@\n-x = 1\n+x=1\n')
end

T['run twice'] = MiniTest.new_set()

T['run twice']['a plugin that keeps state between calls fails'] = function()
  local stateful = root .. '/tests/fixtures/codestyle-stateful.nvim/test'

  local report = run({ language = 'stateful', cases_dir = stateful .. '/cases' })

  local failed = result(report, 'case/count')
  expect.equality(failed.verdict, 'fail')
  expect.equality(
    failed.message,
    'a second run gave another output, so the Language Plugin keeps state between runs:\n@@ -1 +1 @@\n--- run 1\n+-- run 2\n'
  )
end

T['exit status'] = MiniTest.new_set()

--- Runs a Lua script with `nvim -l`, with the Core and the fake plugins on the runtimepath.
---@param script string
---@param args? string[]
---@return vim.SystemCompleted
local function nvim_l(script, args)
  local env = {}
  for _, dir in ipairs({ 'config', 'data', 'state', 'cache' }) do
    env['XDG_' .. dir:upper() .. '_HOME'] = child.paths.root .. '/xdg/' .. dir
  end
  local cmd = { vim.v.progpath, '--headless', '-u', root .. '/tests/minimal_init.lua', '-l', script }
  return vim.system(vim.list_extend(cmd, args or {}), { env = env, text = true, cwd = root }):wait()
end

T['exit status']['is zero when every result is expected, and non-zero on any unexpected one'] = function()
  local done = nvim_l(lua_test .. '/run.lua')
  expect.equality(done.code, 0)
  expect.equality(done.stdout:find('codestyle.testing lua: ', 1, true) ~= nil, true)

  local script = child.paths.root .. '/run.lua'
  child:write_file(
    script,
    ([[
      vim.opt.runtimepath:append(%q)
      require('codestyle.testing').main({ language = 'lua', cases_dir = %q, expected_failures = {} })
    ]]):format(root .. '/tests/fixtures/codestyle-lua.nvim', lua_test .. '/cases')
  )
  done = nvim_l(script)
  expect.equality(done.code, 1)
  expect.equality(done.stdout:find('FAIL case/todo_marker', 1, true) ~= nil, true)
end

T['bench'] = MiniTest.new_set()

T['bench']['prints a time per step for each installed plugin sample'] = function()
  local done = nvim_l(root .. '/bench/run.lua', { root .. '/tests/fixtures/codestyle-lua.nvim' })

  expect.equality(done.code, 0)
  -- A smoke test: the lines are there, the numbers are not checked.
  expect.equality(done.stdout:match('lua Spaces%s+engine%s+[%d.]+ ms') ~= nil, true)
  expect.equality(done.stdout:match('lua Wrapping%s+total%s+[%d.]+ ms') ~= nil, true)
end

return T
