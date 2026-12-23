-- The choice of the parser by the text (ADR-0015): the first installed parser
-- of the list whose tree has no error, else the first installed one. The fake
-- `twoparsers` writes one space around `=` with `lua` and two with `c`.

local H = dofile('tests/helpers.lua')
local M = dofile('tests/menu_helpers.lua')
local expect = MiniTest.expect

local child = H.new_child()

local plugins = { 'codestyle-twoparsers.nvim', 'codestyle-c.nvim', 'codestyle-markdown.nvim' }

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      M.setup(child, plugins)
    end,
    post_case = function()
      child:teardown()
    end,
  },
})

---@param values table the values of `twoparsers`
local function global(values)
  child:write_global({ version = 1, languages = { twoparsers = values } })
end

---@param filetype string
---@param lines string[]
---@return string[]
local function format(filetype, lines)
  local buf = child:open_buffer({ filetype = filetype, lines = lines })
  child:format({ buf = buf })
  return child:lines(buf)
end

T['real buffer'] = MiniTest.new_set()

for _, row in ipairs({
  { name = 'the first parser reads the text', filetype = 'twoparsers', lines = { 'x=1' }, output = { 'x = 1' } },
  { name = 'both parsers read the text', filetype = 'twoparsers', lines = { 'x=1;' }, output = { 'x = 1;' } },
  {
    name = 'only the second parser reads the text',
    filetype = 'twoparsers',
    lines = { 'int x=1;' },
    output = { 'int x  =  1;' },
  },
  {
    name = 'no parser reads the text',
    filetype = 'twoparsers',
    lines = { 'x=1;', ')', 'y=2;' },
    output = { 'x = 1;', ')', 'y = 2;' },
  },
  {
    name = 'only one parser is installed and reads the text',
    filetype = 'oneparser',
    lines = { 'x=1;' },
    output = { 'x  =  1;' },
  },
  {
    name = 'only one parser is installed and does not read the text',
    filetype = 'oneparser',
    lines = { 'x=1;', ')', 'y=2;' },
    output = { 'x  =  1;', ')', 'y  =  2;' },
  },
  {
    name = 'Arrangement uses the parser that reads the text',
    filetype = 'twoparsers',
    lines = { 'int b=1;', 'int a=2;' },
    output = { 'int a  =  2;', 'int b  =  1;' },
  },
}) do
  T['real buffer'][row.name] = function()
    expect.equality(format(row.filetype, row.lines), row.output)
  end
end

T['real buffer']['a later step parses its own text again, so its parser can differ'] = function()
  global({ conversion = { drop_types = true } })

  expect.equality(format('twoparsers', { 'int x=1;' }), { 'x = 1;' })
end

T['real buffer']['the warning of a skipped rule names the parser that reads the text'] = function()
  format('twoparsers', { 'int x=1;' })

  expect.equality(child:notices(), {
    {
      level = H.levels.WARN,
      message = 'codestyle: Language Plugin "twoparsers" has a rule that needs the node type "variable_list",'
        .. ' which the "c" parser lacks; the rule is skipped',
    },
  })
end

T['real buffer']['a text that the first parser reads costs no second parse'] = function()
  child.lua([[
    _G.used = {}
    local get_string_parser = vim.treesitter.get_string_parser
    vim.treesitter.get_string_parser = function(source, lang, ...)
      _G.used[lang] = true
      return get_string_parser(source, lang, ...)
    end
  ]])

  format('twoparsers', { 'x=1;' })

  expect.equality(child.lua_get('_G.used'), { lua = true })
end

--- Puts a `bad_parser` that does not load on the runtimepath.
local function add_bad_parser()
  local dir = child.paths.root .. '/bad'
  child:write_file(dir .. '/parser/bad_parser.so', 'not a library')
  child.lua('vim.opt.runtimepath:append(...)', { dir })
end

T['real buffer']['a next parser that does not load counts as not installed after a missing one'] = function()
  add_bad_parser()

  expect.equality(format('badonly', { 'x=1' }), { 'x=1' })
  expect.equality(child:notices(), {
    {
      level = H.levels.WARN,
      message = 'codestyle: codestyle-twoparsers.nvim has no Tree-sitter parser for this buffer;'
        .. ' install one of: no_such_parser, bad_parser',
    },
  })
end

T['real buffer']['a next parser that does not load leaves the first one in use'] = function()
  add_bad_parser()

  expect.equality(format('badfallback', { 'x=1' }), { 'x = 1' })
  expect.equality(#child:notices(), 1)
end

T['Embed Point'] = MiniTest.new_set()

for _, row in ipairs({
  { name = 'the first parser reads the part', part = { 'x=1' }, output = { 'x = 1' } },
  { name = 'only the second parser reads the part', part = { 'int x=1;' }, output = { 'int x  =  1;' } },
  { name = 'no parser reads the part', part = { 'x=1;', ')', 'y=2;' }, output = { 'x = 1;', ')', 'y = 2;' } },
  {
    name = 'Arrangement uses the parser that reads the part',
    part = { 'int b=1;', 'int a=2;' },
    output = { 'int a  =  2;', 'int b  =  1;' },
  },
}) do
  T['Embed Point'][row.name] = function()
    ---@param part string[]
    local function fenced(part)
      return vim.list_extend(vim.list_extend({ '```twoparsers' }, part), { '```', '' })
    end

    expect.equality(format('markdown', fenced(row.part)), fenced(row.output))
  end
end

T['Embed Point']['each part has its own parser'] = function()
  local lines = { '```twoparsers', 'int x=1;', '```', '```twoparsers', 'x=1', '```', '' }

  expect.equality(
    format('markdown', lines),
    { '```twoparsers', 'int x  =  1;', '```', '```twoparsers', 'x = 1', '```', '' }
  )
end

T['the Preview formats with the parser that reads the sample, and highlights with the first'] = function()
  child:open_buffer({ filetype = 'twoparsers', lines = { 'x=1' } })
  M.open_menu(child)

  expect.equality(M.pane_lines(child, 'preview'), { 'int x  =  1;' })
  local buf = child.api.nvim_win_get_buf(assert(M.pane_win(child, 'preview')))
  expect.equality(child.lua_get("require('vim.treesitter.highlighter').active[...].tree:lang()", { buf }), 'lua')
end

T['ctx.filetype'] = MiniTest.new_set()

--- Runs `codestyle.testing` over one case `x=1;` of `twoparsers`.
---@param input string the name of its input file
---@param output string
---@return table report
local function run_case(input, output)
  local dir = child.paths.root .. '/cases'
  child:write_file(dir .. '/one/codestyle.json', '{}')
  child:write_file(dir .. '/one/' .. input, 'x=1;\n')
  child:write_file(dir .. '/one/output.txt', output)
  child.lua("vim.filetype.add({ extension = { one = 'oneparser', none = 'nosuchparser' } })")
  return child.lua("return require('codestyle.testing').run(...)", { { language = 'twoparsers', cases_dir = dir } })
end

for _, row in ipairs({
  {
    name = 'is the filetype of a real buffer',
    run = function()
      format('oneparser', { 'x=1;' })
    end,
    filetype = 'oneparser',
  },
  {
    name = 'is nil in a buffer with no filetype',
    run = function()
      local buf = child:open_buffer({ lines = { 'x=1;' } })
      child.b.codestyle_language = 'twoparsers'
      child:format({ buf = buf })
    end,
  },
  {
    name = 'is nil in an embedded part',
    run = function()
      format('markdown', { '```twoparsers', 'x=1;', '```', '' })
    end,
  },
  {
    name = 'is nil in the Preview',
    run = function()
      child:open_buffer({ filetype = 'twoparsers', lines = { 'x=1' } })
      M.open_menu(child)
    end,
  },
  {
    name = 'is the filetype of the input file of a hand-written case',
    run = function()
      run_case('input.one', 'x  =  1;\n')
    end,
    filetype = 'oneparser',
  },
  {
    name = 'is nil in a hand-written case whose input file has no filetype',
    run = function()
      run_case('input.unknown_name', 'x = 1;\n')
    end,
  },
}) do
  T['ctx.filetype'][row.name] = function()
    row.run()

    local expected = { language = 'twoparsers', filetype = row.filetype }
    expect.equality(child.lua_get('_G.codestyle_test_build'), expected)
    expect.equality(child.lua_get('_G.codestyle_test_entries'), expected)
  end
end

T['codestyle.testing'] = MiniTest.new_set()

for _, row in ipairs({
  { name = 'the list of the filetype of the input file', input = 'input.one', output = 'x  =  1;\n' },
  { name = 'the default list for a filetype with no list', input = 'input.txt', output = 'x = 1;\n' },
  { name = 'the default list for a file with no filetype', input = 'input.unknown_name', output = 'x = 1;\n' },
}) do
  T['codestyle.testing']['takes the parsers of a case from ' .. row.name] = function()
    expect.equality(run_case(row.input, row.output).results, { { id = 'case/one', verdict = 'pass' } })
  end
end

T['codestyle.testing']['fails a case when no parser of its filetype is installed'] = function()
  expect.equality(run_case('input.none', 'x = 1;\n').results, {
    { id = 'case/one', verdict = 'fail', message = 'no parser of "twoparsers" is installed: no_such_parser' },
  })
end

--- Runs `codestyle.testing` over two cases, one of the filetype `oneparser` and one with no
--- parser list, for a new language `listed` with these parsers.
---@param parsers table<string, string[]>
---@return table report
local function run_listed(parsers)
  local plugin, dir = child.paths.root .. '/listed.nvim', child.paths.root .. '/cases'
  local spec = {
    api = 1,
    id = 'listed',
    name = 'Listed',
    filetypes = { 'listed' },
    parsers = parsers,
    options = { { key = 'conversion.drop_types', type = 'boolean', default = false, label = 'Drop types' } },
    formatter = 'codestyle.languages.twoparsers.formatter',
  }
  child:write_file(plugin .. '/lua/codestyle/languages/listed.lua', 'return ' .. vim.inspect(spec))
  for name, input in pairs({ default = 'input.txt', oneparser = 'input.one' }) do
    child:write_file(('%s/%s/codestyle.json'):format(dir, name), '{}')
    child:write_file(('%s/%s/%s'):format(dir, name, input), 'x=1;\n')
    child:write_file(('%s/%s/output.txt'):format(dir, name), 'x = 1;\n')
  end
  child.lua(
    [[
      vim.opt.runtimepath:append(...)
      vim.filetype.add({ extension = { one = 'oneparser' } })
    ]],
    { plugin }
  )
  return child.lua("return require('codestyle.testing').run(...)", { { language = 'listed', cases_dir = dir } })
end

T['codestyle.testing']['formats the cases of a filetype whose parser is installed without a `default` one'] = function()
  local report = run_listed({ default = { 'no_such_parser' }, oneparser = { 'lua' } })

  expect.equality(report.error, nil)
  expect.equality(report.results, {
    { id = 'case/default', verdict = 'fail', message = 'no parser of "listed" is installed: no_such_parser' },
    { id = 'case/oneparser', verdict = 'pass' },
  })
end

T['codestyle.testing']['does not start when no parser of any list is installed'] = function()
  local report = run_listed({ default = { 'no_such_b', 'no_such_a' }, oneparser = { 'no_such_a', 'no_such_c' } })

  expect.equality(report.error, 'no parser of "listed" is installed: no_such_b, no_such_a, no_such_c')
  expect.equality(report.ok, false)
end

T['codestyle.testing']['formats each case with the parser that reads its input'] = function()
  local dir = child.paths.root .. '/cases'
  for name, case in pairs({
    first = { input = 'x=1\n', output = 'x = 1\n' },
    second = { input = 'int x=1;\n', output = 'int x  =  1;\n' },
  }) do
    child:write_file(('%s/%s/codestyle.json'):format(dir, name), '{}')
    child:write_file(('%s/%s/input.txt'):format(dir, name), case.input)
    child:write_file(('%s/%s/output.txt'):format(dir, name), case.output)
  end

  local report =
    child.lua("return require('codestyle.testing').run(...)", { { language = 'twoparsers', cases_dir = dir } })

  expect.equality(report.counts, { pass = 2, fail = 0, expected_failure = 0, unexpected_pass = 0 })
end

return T
