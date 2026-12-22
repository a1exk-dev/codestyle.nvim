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

T['import cases'] = MiniTest.new_set()

--- Runs one import case, `case/scheme_import`, next to what `opts` of `run` gives.
---@param xml string[] the lines inside `<code_scheme>`
---@param codestyle? table the stored values that the import must give; nil writes no `codestyle.json`
---@param opts? table
---@return table report
local function run_import(xml, codestyle, opts)
  local dir = child.paths.root .. '/cases'
  child:write_file(
    dir .. '/scheme_import/scheme.xml',
    '<code_scheme name="Project">\n' .. table.concat(xml, '\n') .. '\n</code_scheme>\n'
  )
  if codestyle then
    child:write_file(dir .. '/scheme_import/codestyle.json', codestyle)
  end
  return run(vim.tbl_extend('force', { cases_dir = dir }, opts or {}))
end

for _, row in ipairs({
  {
    name = 'an import that gives the stored values passes',
    xml = {
      '<LuaCodeStyleSettings><option name="KNOWN_GLOBALS" value="vim,jit"/></LuaCodeStyleSettings>',
      '<codeStyleSettings language="Lua">',
      '  <option name="SPACE_AROUND_ASSIGNMENT_OPERATORS" value="true"/>',
      '  <option name="CALL_PARAMETERS_WRAP" value="2"/>',
      '  <indentOptions><option name="INDENT_SIZE" value="2"/></indentOptions>',
      '  <arrangement><rules><section><rule><match><METHOD>true</METHOD></match></rule></section></rules></arrangement>',
      '</codeStyleSettings>',
    },
    codestyle = {
      spaces = { around_assignment = true },
      wrap = { call_arguments = 'chop_down' },
      indent = { size = 2 },
      names = { globals = { 'vim', 'jit' } },
      arrangement = { slots = { { { is = { 'method' } } } } },
    },
  },
  {
    name = 'a field of left_out is correct',
    xml = { '<LuaCodeStyleSettings><option name="SPACE_BEFORE_SEMICOLON" value="true"/></LuaCodeStyleSettings>' },
    codestyle = {},
  },
}) do
  T['import cases'][row.name] = function()
    -- The user's own Code Style must not reach the case.
    child:write_global({ version = 1, languages = { lua = { indent = { size = 7 } } } })

    local report = run_import(row.xml, row.codestyle)

    expect.equality(report.results, { { id = 'case/scheme_import', verdict = 'pass' } })
    expect.equality(report.notices, {})
    expect.equality(report.ok, true)
  end
end

for _, row in ipairs({
  {
    name = 'values that differ fail, each key with both values',
    xml = {
      '<LuaCodeStyleSettings><option name="KNOWN_GLOBALS" value="vim,jit"/></LuaCodeStyleSettings>',
      '<codeStyleSettings language="Lua">',
      '  <option name="SPACE_AROUND_ASSIGNMENT_OPERATORS" value="true"/>',
      '  <indentOptions><option name="INDENT_SIZE" value="2"/></indentOptions>',
      '</codeStyleSettings>',
    },
    codestyle = {
      indent = { size = 3 },
      names = { globals = { 'vim' } },
      spaces = { around_assignment = true },
      wrap = { call_arguments = 'chop_down' },
    },
    problems = {
      'indent.size: expected 3, got 2',
      'names.globals: expected [ "vim" ], got [ "vim", "jit" ]',
      'wrap.call_arguments: expected "chop_down", got no value',
    },
  },
  {
    name = 'a value that codestyle.json does not have fails',
    xml = {
      '<codeStyleSettings language="Lua">',
      '  <option name="SPACE_AROUND_ASSIGNMENT_OPERATORS" value="true"/>',
      '</codeStyleSettings>',
    },
    codestyle = {},
    problems = { 'spaces.around_assignment: expected no value, got true' },
  },
  {
    name = 'objects and lists that differ show as JSON with sorted keys',
    xml = {
      '<codeStyleSettings language="Lua"><arrangement>',
      '  <groups/>',
      '  <rules>',
      '    <rule><match><AND><METHOD>true</METHOD><PRIVATE>false</PRIVATE></AND></match><order>BY_NAME</order></rule>',
      '    <rule><match/></rule>',
      '  </rules>',
      '</arrangement></codeStyleSettings>',
    },
    codestyle = {},
    problems = {
      'arrangement.keep_together: expected no value, got []',
      'arrangement.slots: expected no value, got '
        .. '[ [ { "is": [ "method" ], "is_not": [ "private" ], "order": "by_name" } ], [ {} ] ]',
    },
  },
  {
    name = 'an empty object that differs shows as {}',
    xml = { '<codeStyleSettings language="Lua"><arrangement/></codeStyleSettings>' },
    codestyle = {},
    problems = { 'arrangement: expected no value, got {}' },
  },
  {
    name = 'a field that no Option reads fails',
    xml = { '<codeStyleSettings language="Lua"><option name="NO_SUCH_FIELD" value="1"/></codeStyleSettings>' },
    codestyle = {},
    problems = { 'lua: unknown field common:NO_SUCH_FIELD' },
  },
  {
    name = 'an unknown field outside the blocks of the language fails',
    xml = { '<option name="NO_SUCH_FIELD" value="1"/>' },
    codestyle = {},
    problems = { 'general: unknown field root:NO_SUCH_FIELD' },
  },
  {
    name = 'an invalid value fails',
    xml = {
      '<codeStyleSettings language="Lua">',
      '  <indentOptions><option name="INDENT_SIZE" value="wide"/></indentOptions>',
      '</codeStyleSettings>',
    },
    codestyle = {},
    problems = { 'lua: invalid value of indent:INDENT_SIZE for indent.size: expected an integer, got wide' },
  },
  {
    name = 'a part that the import cannot convert fails',
    xml = {
      '<codeStyleSettings language="Lua">',
      '  <arrangement><groups><group><type>NO_SUCH_KIND</type></group></groups></arrangement>',
      '</codeStyleSettings>',
    },
    codestyle = { arrangement = { keep_together = {} } },
    problems = {
      'lua: cannot convert arrangement: Keep-Together NO_SUCH_KIND: unknown Keep-Together kind',
    },
  },
}) do
  T['import cases'][row.name] = function()
    local report = run_import(row.xml, row.codestyle)

    local imported = result(report, 'case/scheme_import')
    expect.equality(imported.verdict, 'fail')
    expect.equality(imported.message, 'the import of scheme.xml is wrong:\n' .. table.concat(row.problems, '\n'))
    expect.equality(report.ok, false)
  end
end

T['import cases']['a language with no scheme module fails'] = function()
  local report = run_import({}, {}, { language = 'stateful' })

  expect.equality(report.results, {
    {
      id = 'case/scheme_import',
      verdict = 'fail',
      message = 'the Language Plugin has no `scheme` module, so it imports nothing',
    },
  })
end

T['import cases']['a case with no codestyle.json fails'] = function()
  local report = run_import({}, nil)

  expect.equality(report.results, {
    { id = 'case/scheme_import', verdict = 'fail', message = 'the case has no codestyle.json' },
  })
end

T['import cases']['a scheme.xml that is not well-formed fails with its line'] = function()
  local report = run_import({ '<option name="A"' }, {})

  local message = result(report, 'case/scheme_import').message
  expect.equality(message:find('^the import failed: .*/scheme_import/scheme%.xml:%d+: .*; nothing was imported$'), 1)
  expect.equality(report.notices, {})
end

T['import cases']['run next to format cases, and expected_failures can list them'] = function()
  temp_cases({ unchanged = { codestyle = {}, input = 'x=1\n', output = 'x=1\n' } })

  local report = run_import(
    {},
    { indent = { size = 2 } },
    { expected_failures = { ['case/scheme_import'] = 'no indent yet' } }
  )

  expect.equality(verdict(report, 'case/unchanged'), 'pass')
  expect.equality(verdict(report, 'case/scheme_import'), 'expected_failure')
  expect.equality(report.ok, true)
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
