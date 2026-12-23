-- The Engine's layout of one language (ADR-0002, ADR-0007): Spacing through
-- `SpacingBuilder`, Indent, continuation indent, Wrap and Alignment, on the
-- fake `lua` and `luabody` plugins, a Spacing that joins line breaks on the fake `joins`
-- plugin, and the line breaks that depend on a container on the fake `tables`
-- plugin, with the inner lines that move with their Block, through real
-- buffers.

local H = dofile('tests/helpers.lua')
local expect = MiniTest.expect

local child = H.new_child()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child:setup({
        plugins = {
          'codestyle-lua.nvim',
          'codestyle-luabody.nvim',
          'codestyle-joins.nvim',
          'codestyle-tables.nvim',
          'codestyle-luanext.nvim',
          'codestyle-markdown.nvim',
        },
      })
    end,
    post_case = function()
      child:teardown()
    end,
  },
})

--- Formats a `lua` buffer with these `lua` values in the Global file.
---@param lua table
---@param lines string[]
---@param general? table
---@return string[]
local function format(lua, lines, general)
  -- An empty table would be written as a JSON array.
  local languages = { lua = next(lua) and lua or vim.empty_dict(), general = general }
  child:write_global({ version = 1, languages = languages })
  local buf = child:open_buffer({ filetype = 'lua', lines = lines })
  child:format({ buf = buf })
  expect.equality(child:notices(), {})
  return child:lines(buf)
end

T['Spacing'] = MiniTest.new_set()

T['Spacing']['a rule written with SpacingBuilder applies'] = function()
  expect.equality(format({}, { 'f(a,b,  c)' }), { 'f(a, b, c)' })
end

T['Spacing']['a rule follows its Option'] = function()
  expect.equality(format({ spaces = { after_comma = false } }, { 'f(a, b,  c)' }), { 'f(a,b,c)' })
end

T['Spacing']['blank lines are kept up to their Option'] = function()
  local lines = { 'x=1', '', '', '', '', 'y=2', '', 'z=3' }

  expect.equality(format({}, lines), { 'x=1', '', '', 'y=2', '', 'z=3' })
  expect.equality(format({ blank_lines = { keep_in_code = 0 } }, lines), { 'x=1', 'y=2', 'z=3' })
end

for _, row in ipairs({
  {
    name = 'keeps its blank lines',
    gap = { keep_blank_lines = 2 },
    lines = { 't={1,', '', '2}' },
    expected = { 't={1,', '', '2}' },
  },
  {
    name = 'keeps no more blank lines than keep_blank_lines',
    gap = { keep_blank_lines = 1 },
    lines = { 't={1,', '', '', '', '2}' },
    expected = { 't={1,', '', '2}' },
  },
  {
    name = 'gets min_line_feeds when that is more than its blank lines',
    gap = { keep_blank_lines = 1, min_line_feeds = 3 },
    lines = { 't={1,', '', '2}' },
    expected = { 't={1,', '', '', '2}' },
  },
  {
    name = 'joins one line break',
    gap = { keep_blank_lines = 1 },
    lines = { 't={1,', '2}' },
    expected = { 't={1, 2}' },
  },
  {
    name = 'gets min_line_feeds for one line break',
    gap = { keep_blank_lines = 2, min_line_feeds = 2 },
    lines = { 't={1,', '2}' },
    expected = { 't={1,', '', '2}' },
  },
  {
    name = 'joins blank lines when keep_blank_lines is 0',
    gap = { keep_blank_lines = 0 },
    lines = { 't={1,', '', '', '2}' },
    expected = { 't={1, 2}' },
  },
  {
    name = 'joins blank lines down to min_line_feeds when keep_blank_lines is 0',
    gap = { keep_blank_lines = 0, min_line_feeds = 1 },
    lines = { 't={1,', '', '', '2}' },
    expected = { 't={1,', '2}' },
  },
  {
    name = 'joins blank lines when keep_blank_lines is nil',
    gap = { min_line_feeds = 0 },
    lines = { 't={1,', '', '', '2}' },
    expected = { 't={1, 2}' },
  },
}) do
  T['Spacing']['a Gap with keep_line_breaks = false ' .. row.name] = function()
    child:write_global({ version = 1, languages = { joins = { gap = row.gap } } })
    local buf = child:open_buffer({ filetype = 'joins', lines = row.lines })

    child:format({ buf = buf })
    expect.equality(child:lines(buf), row.expected)

    child:format({ buf = buf })
    expect.equality(child:lines(buf), row.expected)
    expect.equality(child:notices(), {})
  end
end

T['Indent'] = MiniTest.new_set()

T['Indent']['nested Blocks get their indent'] = function()
  local lines = {
    'function f(a)',
    'if a then',
    '        return 1',
    '  end',
    'end',
    'local t = {',
    'x = 1,',
    '}',
  }

  expect.equality(format({ spaces = { around_assignment = true }, indent = { size = 2 } }, lines), {
    'function f(a)',
    '  if a then',
    '    return 1',
    '  end',
    'end',
    'local t = {',
    '  x = 1,',
    '}',
  })
end

T['Indent']['continuation lines get the continuation indent'] = function()
  local lines = { 'local x = 1 +', '2', 'f(a,', '  b)' }

  expect.equality(format({ spaces = { around_assignment = true }, indent = { continuation = 6 } }, lines), {
    'local x = 1 +',
    '      2',
    'f(a,',
    '      b)',
  })
end

-- The indent of a line in a container counts from the nearest parent Block that
-- starts its own line, as IntelliJ's `getChildOffset` does. Each second format
-- changes nothing.

T['Indent']['of a container'] = MiniTest.new_set()

for _, row in ipairs({
  {
    name = 'that opens after a sibling on the same line counts from the parent that starts the line',
    lua = {},
    lines = { 'f(', '{', 'a=1, b={', '1,', '2', '}', '})' },
    expected = {
      'f(',
      '        {',
      '            a=1, b={',
      '            1,',
      '            2',
      '        }',
      '        })',
    },
  },
  {
    name = 'inside another such container counts from the same parent',
    lua = {},
    lines = { 'f(', '{', 'a=1, b={ c=2, d={', '1,', '}', '}', '})' },
    expected = {
      'f(',
      '        {',
      '            a=1, b={ c=2, d={',
      '            1,',
      '        }',
      '        }',
      '        })',
    },
  },
  {
    name = 'that starts its own line counts from that line',
    lua = {},
    lines = { 'f(', '{', 'a=1,', '})' },
    expected = { 'f(', '        {', '            a=1,', '        })' },
  },
  {
    name = 'that opens after a sibling on an indented line counts the indent of that line too',
    lua = {},
    lines = { 'f(a,', 'b, {', 'x=1,', '})' },
    expected = { 'f(a,', '        b, {', '            x=1,', '        })' },
  },
  {
    name = 'that is an aligned Block counts from the column of the Block',
    lua = { align = { call_arguments = true } },
    lines = { 'foo({', 'x=1,', '})' },
    expected = { 'foo({', '        x=1,', '    })' },
  },
  {
    name = 'behind an aligned Block on the same line counts from the start of the line',
    lua = { align = { call_arguments = true } },
    lines = { 'foo(aa, {', 'x=1,', '})' },
    expected = { 'foo(aa, {', '    x=1,', '})' },
  },
  {
    name = 'behind an aligned Block on a later line counts from the column of the alignment',
    lua = { align = { call_arguments = true }, indent = { continuation = 2 } },
    lines = { 'foo(aa,', 'b, {', 'x=1,', '})' },
    expected = { 'foo(aa,', '    b, {', '        x=1,', '    })' },
  },
}) do
  T['Indent']['of a container'][row.name] = function()
    local once = format(row.lua, row.lines)

    expect.equality(once, row.expected)
    expect.equality(format(row.lua, once), once)
  end
end

T['Indent']['a Block does not count the Indent of its first child for the next ones'] = function()
  local lines = { 'if a then', 'if b then', 'f()', 'g()', 'end', 'h()', 'end' }
  local expected = { 'if a then', '    if b then', '        f()', '        g()', '    end', '    h()', 'end' }
  local buf = child:open_buffer({ filetype = 'luabody', lines = lines })

  child:format({ buf = buf })
  expect.equality(child:lines(buf), expected)

  child:format({ buf = buf })
  expect.equality(child:lines(buf), expected)
  expect.equality(child:notices(), {})
end

T['Wrap'] = MiniTest.new_set()

T['Wrap']['call arguments do not wrap by default'] = function()
  local lines = { 'foo(aaaa, bbbb, cccc, dddd)' }

  expect.equality(format({ wrap = { hard_wrap_at = 20 } }, lines), lines)
end

T['Wrap']['wrap if long breaks before the last argument that fits'] = function()
  local lines = { 'foo(aaaa, bbbb, cccc, dddd, eeee, ffff)' }

  expect.equality(format({ wrap = { call_arguments = 'if_long', hard_wrap_at = 20 } }, lines), {
    'foo(aaaa, bbbb,',
    '        cccc, dddd,',
    '        eeee, ffff)',
  })
end

T['Wrap']['wrap if long uses hard_wrap_at of general'] = function()
  local lines = { 'foo(aaaa, bbbb, cccc, dddd)' }

  expect.equality(format({ wrap = { call_arguments = 'if_long' } }, lines, { hard_wrap_at = 20 }), {
    'foo(aaaa, bbbb,',
    '        cccc, dddd)',
  })
end

T['Wrap']['chop down if long puts every argument on its own line'] = function()
  local lines = { 'foo(aaaa, bbbb, cccc, dddd)', 'foo(a, b)' }

  expect.equality(format({ wrap = { call_arguments = 'chop_down', hard_wrap_at = 20 } }, lines), {
    'foo(aaaa,',
    '        bbbb,',
    '        cccc,',
    '        dddd)',
    'foo(a, b)',
  })
end

T['Wrap']['a line that fits is not wrapped, and kept line breaks stay'] = function()
  local lines = { 'foo(aaaa,', '        bbbb, cccc)' }

  expect.equality(format({ wrap = { call_arguments = 'chop_down', hard_wrap_at = 20 } }, lines), lines)
end

T['Wrap types'] = MiniTest.new_set()

local too_long = { 'x = {aaaa, {bbbb, cccc, dddd, eeee}}' }
local all_on_own_lines =
  { 'x = {', '    aaaa,', '    {', '        bbbb,', '        cccc,', '        dddd,', '        eeee', '    }', '}' }
local nested_on_own_lines =
  { 'x = {', '    aaaa, {', '        bbbb,', '        cccc,', '        dddd,', '        eeee', '    }', '}' }
local nested_filled = { 'x = {', '    aaaa,', '    {', '        bbbb, cccc,', '        dddd, eeee', '    }', '}' }

for _, row in ipairs({
  {
    name = 'wrap always starts a line at each member but the first',
    wrap = { items = 'always', braces = false },
    lines = { 'x = {a, b, c}' },
    expected = { 'x = {a,', '    b,', '    c}' },
  },
  {
    name = 'wrap always starts a line at the first member with wrap_first',
    wrap = { items = 'always', first_item = true, braces = false },
    lines = { 'x = {a, b, c}' },
    expected = { 'x = {', '    a,', '    b,', '    c}' },
  },
  {
    name = 'wrap always breaks a Gap with no Spacing',
    wrap = { items = 'always' },
    lines = { 'x = {a, --[[c]] b}' },
    expected = { 'x = {', '    a,', '    --[[c]]', '    b', '}' },
  },
  {
    name = 'wrap if long breaks a Gap with no Spacing',
    wrap = { items = 'if_long', braces = false },
    lines = { 'x = {aaaa, --[[c]] bbbb}' },
    expected = { 'x = {aaaa, --[[c]]', '    bbbb}' },
  },
  {
    name = 'a Gap with no Spacing keeps its line breaks and blank lines',
    wrap = { items = 'always', keep_line_breaks = false },
    lines = { 'x = {a, --[[c]]', '', '', 'b}' },
    expected = { 'x = {', '    a,', '    --[[c]]', '', '', '    b', '}' },
  },
  {
    name = 'a nested break from a Wrap chops the outer group',
    wrap = { items = 'chop_down', nested_items = 'always', hard_wrap_at = 120 },
    lines = { 'x = {a, {b, c}, d}' },
    expected = { 'x = {', '    a,', '    {', '        b,', '        c', '    },', '    d', '}' },
  },
  {
    name = 'a nested break from the input does not chop the outer group',
    wrap = { items = 'chop_down', nested_items = 'always', hard_wrap_at = 120 },
    lines = { 'x = {a, {b,', 'c}, d}' },
    expected = { 'x = {', '    a, {', '        b,', '        c', '    }, d', '}' },
  },
  {
    name = 'a nested break from a Wrap does not break an outer wrap if long',
    wrap = { items = 'if_long', nested_items = 'always', braces = false, hard_wrap_at = 120 },
    lines = { 'x = {a, {b, c}, d}' },
    expected = { 'x = {a, {b,', '    c}, d}' },
  },
  {
    name = 'the outer container breaks first',
    wrap = { items = 'if_long', hard_wrap_at = 27 },
    lines = { 'x = {{aaaa, bbbb}, {cccc, dddd}}' },
    expected = { 'x = {', '    {aaaa, bbbb},', '    {cccc, dddd}', '}' },
  },
  {
    name = 'the nested container also breaks when it is too long for its own line',
    wrap = { items = 'if_long', braces = false },
    lines = too_long,
    expected = { 'x = {aaaa,', '    {bbbb, cccc,', '        dddd, eeee}}' },
  },
  {
    name = 'a member that is too long for its own line chops its group',
    wrap = { items = 'chop_down' },
    lines = { 'x = {a, b,', 'cccccccccccccccccccc}' },
    expected = { 'x = {', '    a,', '    b,', '    cccccccccccccccccccc', '}' },
  },
  {
    name = 'wrap if long in wrap if long',
    wrap = { items = 'if_long', nested_items = 'if_long' },
    lines = too_long,
    expected = { 'x = {', '    aaaa, {', '        bbbb, cccc,', '        dddd, eeee', '    }', '}' },
  },
  {
    name = 'chop down if long in wrap if long',
    wrap = { items = 'if_long', nested_items = 'chop_down' },
    lines = too_long,
    expected = nested_on_own_lines,
  },
  {
    name = 'wrap always in wrap if long',
    wrap = { items = 'if_long', nested_items = 'always' },
    lines = too_long,
    expected = nested_on_own_lines,
  },
  {
    name = 'wrap if long in chop down if long',
    wrap = { items = 'chop_down', nested_items = 'if_long' },
    lines = too_long,
    expected = nested_filled,
  },
  {
    name = 'chop down if long in chop down if long',
    wrap = { items = 'chop_down', nested_items = 'chop_down' },
    lines = too_long,
    expected = all_on_own_lines,
  },
  {
    name = 'wrap always in chop down if long',
    wrap = { items = 'chop_down', nested_items = 'always' },
    lines = too_long,
    expected = all_on_own_lines,
  },
  {
    name = 'wrap if long in wrap always',
    wrap = { items = 'always', nested_items = 'if_long' },
    lines = too_long,
    expected = nested_filled,
  },
  {
    name = 'chop down if long in wrap always',
    wrap = { items = 'always', nested_items = 'chop_down' },
    lines = too_long,
    expected = all_on_own_lines,
  },
  {
    name = 'wrap always in wrap always',
    wrap = { items = 'always', nested_items = 'always' },
    lines = too_long,
    expected = all_on_own_lines,
  },
}) do
  T['Wrap types'][row.name] = function()
    local wrap = vim.tbl_extend('force', { hard_wrap_at = 20 }, row.wrap)
    child:write_global({ version = 1, languages = { tables = { wrap = wrap } } })
    local buf = child:open_buffer({ filetype = 'tables', lines = row.lines })

    child:format({ buf = buf })
    expect.equality(child:lines(buf), row.expected)
    child:format({ buf = buf })
    expect.equality(child:lines(buf), row.expected)
    expect.equality(child:notices(), {})
  end
end

T['Dependent line break'] = MiniTest.new_set()

for _, row in ipairs({
  {
    name = 'a kept line break in the container adds the breaks at its ends',
    lines = { 'x = {a,', 'b}' },
    expected = { 'x = {', '    a,', '    b', '}' },
  },
  {
    name = 'a wrap if long adds them, and the items then fill the new lines',
    wrap = { items = 'if_long' },
    lines = { 'x = {aaaa, bbbb, cccc}' },
    expected = { 'x = {', '    aaaa, bbbb, cccc', '}' },
  },
  {
    name = 'a chop down if long adds them',
    wrap = { items = 'chop_down' },
    lines = { 'x = {aaaa, bbbb, cccc}' },
    expected = { 'x = {', '    aaaa,', '    bbbb,', '    cccc', '}' },
  },
  {
    name = 'the breaks from the text come before a chop down if long',
    wrap = { items = 'chop_down' },
    lines = { 'x = {aaaa, bbbb, ccc,', 'd}' },
    expected = { 'x = {', '    aaaa, bbbb, ccc,', '    d', '}' },
  },
  {
    name = 'a break in a nested container counts for each container around it, not for its siblings',
    lines = { 'x = {{a}, {b,', 'c}}' },
    expected = { 'x = {', '    {a}, {', '        b,', '        c', '    }', '}' },
  },
  {
    name = 'a wrap in a nested container counts for the container around it',
    wrap = { items = 'if_long' },
    lines = { 'x = {{aaaaaa, bbbbbb, cccc}}' },
    expected = { 'x = {', '    {', '        aaaaaa,', '        bbbbbb, cccc', '    }', '}' },
  },
  {
    name = 'a Block on 2 lines counts',
    lines = { 'x = {--[[a', ']] b}' },
    expected = { 'x = {', '    --[[a', ']] b', '}' },
  },
  {
    name = 'a container on one line gets the spaces only',
    spaces = { within_braces = true },
    lines = { 'x = {a,b}' },
    expected = { 'x = { a, b }' },
  },
  {
    name = 'a line break that the Spacing joins does not count',
    wrap = { keep_line_breaks = false },
    lines = { 'x = {', 'a,', 'b', '}' },
    expected = { 'x = {a, b}' },
  },
  {
    name = 'an empty container on one line stays there',
    lines = { 'x = { }' },
    expected = { 'x = {}' },
  },
  {
    name = 'a container past the right margin with no Wrap stays on one line',
    lines = { 'x = {aaaa, bbbb, cccc}' },
    expected = { 'x = {aaaa, bbbb, cccc}' },
  },
  {
    name = 'the blank lines that a one-line Gap gets have the indent of the next line, with that Option on',
    indent = { keep_on_empty_lines = true },
    blank_lines = { after_comma = 2 },
    lines = { 'x = {a,b}' },
    expected = { 'x = {', '    a,', '    ', '    ', '    b', '}' },
  },
  {
    name = 'a container that is too long for any right margin counts',
    lines = { 'x = {' .. ('a'):rep(1000) .. ', b}' },
    expected = { 'x = {', '    ' .. ('a'):rep(1000) .. ', b', '}' },
  },
}) do
  T['Dependent line break'][row.name] = function()
    local wrap = vim.tbl_extend('force', { hard_wrap_at = 20 }, row.wrap or {})
    local values = { wrap = wrap, spaces = row.spaces, indent = row.indent, blank_lines = row.blank_lines }
    child:write_global({ version = 1, languages = { tables = values } })
    local buf = child:open_buffer({ filetype = 'tables', lines = row.lines })

    child:format({ buf = buf })
    expect.equality(child:lines(buf), row.expected)
    child:format({ buf = buf })
    expect.equality(child:lines(buf), row.expected)
    expect.equality(child:notices(), {})
  end
end

T['Alignment'] = MiniTest.new_set()

T['Alignment']['table fields align when the Option is on'] = function()
  local lines = { 'local t = {', '    a = 1,', '    bbb = 2,', '    cc = 3,', '}' }
  local lua = { spaces = { around_assignment = true }, align = { table_fields = true } }

  expect.equality(format(lua, lines), { 'local t = {', '    a   = 1,', '    bbb = 2,', '    cc  = 3,', '}' })
end

T['Alignment']['table fields keep one space when the Option is off'] = function()
  local lines = { 'local t = {', '    a   = 1,', '    bbb = 2,', '}' }

  expect.equality(format({ spaces = { around_assignment = true } }, lines), {
    'local t = {',
    '    a = 1,',
    '    bbb = 2,',
    '}',
  })
end

T['Alignment']['multiline call arguments align with the first one'] = function()
  local lines = { 'foo(a,', 'b,', '  c)' }

  expect.equality(format({ align = { call_arguments = true } }, lines), { 'foo(a,', '    b,', '    c)' })
end

T['Indent']['a range reindents only its own lines, from the kept lines around it'] = function()
  child:write_global({ version = 1, languages = { lua = { indent = { size = 2 } } } })
  local lines = { 'if a then', '      f()', 'g()', '      h()', 'end' }
  local buf = child:open_buffer({ filetype = 'lua', lines = lines })

  child:format({ buf = buf, range = { 3, 3 } })

  expect.equality(child:lines(buf), { 'if a then', '      f()', '      g()', '      h()', 'end' })
end

T['blank lines'] = MiniTest.new_set()

--- Formats two times and checks that the second run changes nothing.
---@param row { filetype: string, languages: table, lines: string[], range?: integer[], expected: string[] }
local function expect_stable(row)
  child:write_global({ version = 1, languages = next(row.languages) and row.languages or vim.empty_dict() })
  local buf = child:open_buffer({ filetype = row.filetype, lines = row.lines })
  child:format({ buf = buf, range = row.range })
  expect.equality(child:lines(buf), row.expected)
  child:format({ buf = buf, range = row.range })
  expect.equality(child:lines(buf), row.expected)
end

for _, row in ipairs({
  {
    name = 'with the Option on, a blank line gets the indent of the next line',
    filetype = 'lua',
    languages = { lua = { indent = { keep_on_empty_lines = true } } },
    lines = { 'do', 'f()', '', 'g()', '', 'end' },
    expected = { 'do', '    f()', '    ', '    g()', '', 'end' },
  },
  {
    name = 'with the Option on, stray blanks become the indent of the next line',
    filetype = 'lua',
    languages = { lua = { indent = { keep_on_empty_lines = true } } },
    lines = { 'do', '    f()', ' \t   ', '    g()', '  ', 'end' },
    expected = { 'do', '    f()', '    ', '    g()', '', 'end' },
  },
  {
    name = 'with the Option off, stray blanks go away in a text that is formatted already',
    filetype = 'lua',
    languages = { lua = { indent = { keep_on_empty_lines = false } } },
    lines = { ' ', 'do', '   ', '    f()', '    ', '\t', '    g()', 'end' },
    expected = { '', 'do', '', '    f()', '', '', '    g()', 'end' },
  },
  {
    name = 'with no such Option, stray blanks go away',
    filetype = 'luanext',
    languages = {},
    lines = { 'f()', '    ', 'g()' },
    expected = { 'f()', '', 'g()' },
  },
  {
    name = 'each blank line of a Gap gets the indent, also when its Spacing removes some',
    filetype = 'lua',
    languages = { lua = { indent = { keep_on_empty_lines = true } } },
    lines = { 'do', 'f()', '', ' ', 'g()', '', '', '', '', 'h()', 'end' },
    expected = { 'do', '    f()', '    ', '    ', '    g()', '    ', '    ', '    h()', 'end' },
  },
  {
    name = 'a Gap with no Spacing gets the indent too',
    filetype = 'lua',
    languages = { lua = { indent = { keep_on_empty_lines = true } } },
    lines = { 'do', '', '', '', '', 'f()', 'end', 'g(', '', 'a)' },
    expected = { 'do', '    ', '    ', '    ', '    ', '    f()', 'end', 'g(', '        ', '        a)' },
  },
  {
    name = 'the indent is written with the tab Options',
    filetype = 'markdown',
    languages = { markdown = { indent = { keep_on_empty_lines = true, use_tab = true } } },
    lines = { '- a', '', '  b' },
    expected = { '- a', '\t', '\tb' },
  },
  {
    name = 'a range changes only its own blank lines',
    filetype = 'lua',
    languages = { lua = { indent = { keep_on_empty_lines = true } } },
    range = { 4, 6 },
    lines = { 'do', '    f()', ' ', '', '    g()', ' ', '  ', '    h()', 'end' },
    expected = { 'do', '    f()', ' ', '    ', '    g()', '    ', '  ', '    h()', 'end' },
  },
  {
    name = 'a marker region keeps its blank lines',
    filetype = 'lua',
    languages = { lua = { indent = { keep_on_empty_lines = true } } },
    lines = { 'do', '', '-- @formatter:off', ' ', ' f()', '', '-- @formatter:on', '', 'g()', 'end' },
    expected = {
      'do',
      '    ',
      '    -- @formatter:off',
      ' ',
      ' f()',
      '',
      '    -- @formatter:on',
      '    ',
      '    g()',
      'end',
    },
  },
  {
    name = 'broken code keeps its blank lines',
    filetype = 'lua',
    languages = {},
    lines = { 'x=1', ' ', 'y={a=1,', '  ', 'z=3' },
    expected = { 'x=1', '', 'y={a=1,', '  ', 'z=3' },
  },
}) do
  T['blank lines'][row.name] = function()
    expect_stable(row)
  end
end

T['Alignment']['a member behind an aligned container does not shift the column that it counts from'] = function()
  -- The values of `a` and `b` share a backward-shift Alignment. The line of
  -- `b` counts from the value of `a`, so a shift to `b` would never end.
  local lines = { 't={', 'a={', '1,', '}, b=2', '}' }
  local expected = { 't={', '    a={', '          1,', '      }, b=2', '}' }
  local buf = child:open_buffer({ filetype = 'luabody', lines = lines })

  child:format({ buf = buf })
  expect.equality(child:lines(buf), expected)

  child:format({ buf = buf })
  expect.equality(child:lines(buf), expected)
end

T['Alignment']['two groups that shift each other end'] = function()
  -- The comment in the value of `a` counts from the column of the values, and
  -- the value of `b` is behind a comment, so each shift asks for the next one.
  expect_stable({
    filetype = 'luabody',
    languages = {},
    lines = { 't={', 'a={', '1, --[[x]]', '},', 'b=--[[y]] 2', '}' },
    expected = { 't={', '    a={', '          1, --[[x]]', '      },', '    b=       --[[y]] 2', '}' },
  })
end

T['Alignment']['a member behind a moved comment does not shift the column that the comment counts from'] = function()
  -- The value of `b` is on the last line of the comment, which moves with the
  -- value of `a`, so a shift to `b` would never end.
  expect_stable({
    filetype = 'luabody',
    languages = {},
    lines = { 't={', 'a={1, --[[ x', '          ]] 2}, b=3', '}' },
    expected = { 't={', '    a={1, --[[ x', '              ]] 2}, b=3', '}' },
  })
end

for _, row in ipairs({
  {
    name = 'a lone member does not keep a column from before its line break',
    lines = { 'x = {aa = {aaaa = 1}, bbb = 1}' },
    expected = { 'x = {', '    aa  = {', '        aaaa = 1', '    },', '    bbb = 1', '}' },
  },
  {
    name = 'a group that a Wrap chops does not keep the column of the line before the chop',
    lines = { 'x = {a = 1, bbb = {a = {},', 'bbbbb = 11}, cc = 111}' },
    expected = {
      'x = {',
      '    a   = 1,',
      '    bbb = {',
      '        a     = {},',
      '        bbbbb = 11',
      '    },',
      '    cc  = 111',
      '}',
    },
  },
}) do
  T['Alignment'][row.name] = function()
    local wrap = { items = 'chop_down', first_item = true, hard_wrap_at = 20 }
    expect_stable({
      filetype = 'tables',
      languages = { tables = { align = { fields = true }, wrap = wrap } },
      lines = row.lines,
      expected = row.expected,
    })
  end
end

T['inner lines'] = MiniTest.new_set()

for _, row in ipairs({
  {
    name = 'move with the first line of a marked Block',
    lines = { 'x = {', '--[[ a', '     b ]]', '}' },
    expected = { 'x = {', '    --[[ a', '         b ]]', '}' },
  },
  {
    name = 'keep their text in a Block with no mark',
    comments = { move_inner_lines = false },
    lines = { 'x = {', '--[[ a', '     b ]]', '}' },
    expected = { 'x = {', '    --[[ a', '     b ]]', '}' },
  },
  {
    name = 'stop at column 0 when they move to the left',
    lines = { 'x = {', '        --[[ a', '  b', '      c ]]', '}' },
    expected = { 'x = {', '    --[[ a', 'b', '  c ]]', '}' },
  },
  {
    name = 'move with a Block that is not first on its line',
    lines = { 'x = {', '    a,   --[[ a', '           b ]]', '}' },
    expected = { 'x = {', '    a, --[[ a', '         b ]]', '}' },
  },
  {
    name = 'get their blanks with the tab Options',
    indent = { use_tab = true },
    lines = { 'x = {', '--[[ a', '  b', '    c ]]', '}' },
    expected = { 'x = {', '\t--[[ a', '\t  b', '\t\tc ]]', '}' },
  },
  {
    name = 'get tabs when the first line gets them and keeps its column',
    indent = { use_tab = true },
    lines = { 'x = {', '    --[[ a', '      b ]]', '}' },
    expected = { 'x = {', '\t--[[ a', '\t  b ]]', '}' },
  },
  {
    name = 'keep their text when the Block does not move, also after a tab in the line',
    lines = { 'x = {', '    "\ta", --[[ a', '\t', '  \tb ]]', '}' },
    expected = { 'x = {', '    "\ta", --[[ a', '\t', '  \tb ]]', '}' },
  },
  {
    name = 'give their new column to the text after the Block',
    wrap = { items = 'if_long' },
    lines = { 'x = {', '--[[ a', '         b ]] y, zz', '}' },
    expected = { 'x = {', '    --[[ a', '             b ]] y,', '    zz', '}' },
  },
  {
    name = 'keep their text outside the range',
    range = { 1, 3 },
    lines = { 'x = {', '--[[ a', '  b', '  c ]]', '}' },
    expected = { 'x = {', '    --[[ a', '      b', '  c ]]', '}' },
  },
  {
    name = 'keep their text when the range starts inside the Block',
    range = { 3, 5 },
    lines = { 'x = {', '--[[ a', '  b', '  c ]]', '}' },
    expected = { 'x = {', '--[[ a', '  b', '  c ]]', '}' },
  },
  {
    name = 'keep their text in a marker region',
    lines = { 'x = {', '--[[ a', 'b @formatter:off', '  c', 'd @formatter:on', 'e ]]', '}' },
    expected = { 'x = {', '    --[[ a', '    b @formatter:off', '  c', 'd @formatter:on', '    e ]]', '}' },
  },
  {
    name = 'keep their text when a marker region keeps the first line',
    lines = { 'x = {', '-- @formatter:off', '  a,', '--[[ @formatter:on', '  b ]]', '}' },
    expected = { 'x = {', '    -- @formatter:off', '  a,', '--[[ @formatter:on', '  b ]]', '}' },
  },
  {
    name = 'are empty when they are blank',
    lines = { 'x = {', '--[[ a', '', '  ', '  b ]]', '}' },
    expected = { 'x = {', '    --[[ a', '', '', '      b ]]', '}' },
  },
  {
    name = 'move also when they are blank, with "Keep indents on empty lines" on',
    indent = { keep_on_empty_lines = true },
    lines = { 'x = {', '--[[ a', '', '  ', '  b ]]', '}' },
    expected = { 'x = {', '    --[[ a', '    ', '      ', '      b ]]', '}' },
  },
}) do
  T['inner lines'][row.name] = function()
    local tables = {
      comments = row.comments or { move_inner_lines = true },
      indent = row.indent,
      wrap = vim.tbl_extend('force', { hard_wrap_at = 20 }, row.wrap or {}),
    }
    expect_stable({
      filetype = 'tables',
      languages = { tables = tables },
      lines = row.lines,
      range = row.range,
      expected = row.expected,
    })
  end
end

T["the user's layout is kept where no Option asks for a change"] = function()
  local lines = {
    '-- a comment',
    'local x = f( a, b )   -- trailing',
    '',
    'if x then',
    '    return { x = 1,',
    '        "s",',
    '    }',
    'end',
    'g(a,',
    '        b)',
  }

  expect.equality(format({ spaces = { around_assignment = true } }, lines), lines)
end

return T
