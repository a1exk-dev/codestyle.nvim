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
  { name = 'the first parser reads the text', lines = { 'x=1' }, output = { 'x = 1' } },
  { name = 'both parsers read the text', lines = { 'x=1;' }, output = { 'x = 1;' } },
  { name = 'only the second parser reads the text', lines = { 'int x=1;' }, output = { 'int x  =  1;' } },
  {
    name = 'no parser reads the text',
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
    lines = { 'int b=1;', 'int a=2;' },
    output = { 'int a  =  2;', 'int b  =  1;' },
  },
}) do
  T['real buffer'][row.name] = function()
    expect.equality(format(row.filetype or 'twoparsers', row.lines), row.output)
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

T['real buffer']['a next parser that does not load leaves the first one in use'] = function()
  local dir = child.paths.root .. '/bad'
  child:write_file(dir .. '/parser/bad_parser.so', 'not a library')
  child.lua('vim.opt.runtimepath:append(...)', { dir })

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
      return vim.iter({ '```twoparsers', part, '```', '' }):flatten():totable()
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

T['codestyle.testing formats each case with the parser that reads its input'] = function()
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
