-- Embedded code (ADR-0008, ADR-0005, ADR-0007 `uses`, ADR-0015 `parser_key`):
-- fenced Lua in the fake `markdown` is grafted; the fake template host `tmpl`
-- on `markdown` merges its template layer, the fake `inl` on
-- `markdown_inline`. Every case formats a real buffer through `format{}`.

local H = dofile('tests/helpers.lua')
local expect = MiniTest.expect

local child = H.new_child()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child:setup({
        plugins = {
          'codestyle-lua.nvim',
          'codestyle-markdown.nvim',
          'codestyle-tmpl.nvim',
          'codestyle-inl.nvim',
          'codestyle-useslua.nvim',
        },
      })
    end,
    post_case = function()
      child:teardown()
    end,
  },
})

--- Formats a buffer with these languages in the Global file.
---@param languages table
---@param filetype string
---@param lines string[]
---@return string[]
local function format(languages, filetype, lines)
  child:write_global({ version = 1, languages = languages })
  local buf = child:open_buffer({ filetype = filetype, lines = lines })
  child:format({ buf = buf })
  return child:lines(buf)
end

local lua = { spaces = { around_assignment = true }, indent = { size = 2 } }

T['graft'] = MiniTest.new_set()

T['graft']['a fenced Lua body is formatted by fake lua with its own Code Style and indent Options'] = function()
  local lines = { '  # Title', '```lua', 'if a then', 'x=1', '      end', '```', '' }

  expect.equality(format({ lua = lua }, 'markdown', lines), {
    '# Title',
    '```lua',
    'if a then',
    '  x = 1',
    'end',
    '```',
    '',
  })
  expect.equality(child:notices(), {})
end

T['graft']['a closing fence on the last line ends the fenced body, and no final line is added'] = function()
  -- A buffer has an implicit final newline: `markdown` reads the last
  -- line's fence as a fence only when the parsed text ends with one.
  local lines = { '```lua', 'x=1', '  ```' }

  expect.equality(format({ lua = lua }, 'markdown', lines), { '```lua', 'x = 1', '```' })
  expect.equality(child:notices(), {})
end

T['graft']["the host's override flag switches the body to the file's indent Options"] = function()
  local lines = { '```lua', 'if a then', 'x=1', 'end', '```', '' }
  local markdown = { indent = { same_in_whole_file = true, size = 3 } }

  expect.equality(format({ lua = lua, markdown = markdown }, 'markdown', lines), {
    '```lua',
    'if a then',
    '   x = 1',
    'end',
    '```',
    '',
  })
end

T['graft']["each line's whitespace uses the indent and tab Options of its first leaf Block"] = function()
  local lines = { '- item', '  ```lua', '  if a then', '  x=1', '  end', '  ```', '' }
  local markdown = { indent = { use_tab = true } }

  expect.equality(format({ lua = lua, markdown = markdown }, 'markdown', lines), {
    '- item',
    '\t```lua',
    '    if a then',
    '      x = 1',
    '    end',
    '\t```',
    '',
  })
end

for _, row in ipairs({
  { name = "the embedded language's own Option", embedded = true, body = '  f()', expected = { '  ', '' } },
  { name = "the host's Option for its own blank lines", host = true, body = '  f()', expected = { '', '    ' } },
  {
    name = "the host's Option everywhere with its override flag",
    host = true,
    override = true,
    body = '    f()',
    expected = { '    ', '    ' },
  },
}) do
  T['graft']['blank lines get their indent by ' .. row.name] = function()
    local languages = {
      lua = { indent = { size = 2, keep_on_empty_lines = row.embedded } },
      markdown = { indent = { keep_on_empty_lines = row.host, same_in_whole_file = row.override } },
    }
    local expected =
      { '```lua', 'do', row.expected[1], row.body, 'end', '```', '', '- a', row.expected[2], '    b', '' }
    local lines = { '```lua', 'do', '', 'f()', 'end', '```', '', '- a', '', '  b', '' }

    expect.equality(format(languages, 'markdown', lines), expected)
    expect.equality(format(languages, 'markdown', expected), expected)
  end
end

T['graft']["an Embed Point with parser_key uses that key of the embedded spec's parsers"] = function()
  local lines = { '```lua parser=broken', '   x=1', '```', '```lua parser=broken', 'y=2', '```', '' }

  expect.equality(format({ lua = lua }, 'markdown', lines), {
    '```lua parser=broken',
    'x=1',
    '```',
    '```lua parser=broken',
    'y=2',
    '```',
    '',
  })
  expect.equality(child:notices(), {
    {
      level = H.levels.WARN,
      message = 'codestyle: codestyle-lua.nvim has no Tree-sitter parser for the embedded "lua" code,'
        .. ' which is kept as written; install one of: nosuchparser',
    },
  })
end

T['graft']['a part whose plugin is missing keeps its lines; only the Gap before it moves'] = function()
  local lines = { '```nope', '   a  =  1', '     b', '```', '' }

  expect.equality(format({ lua = lua }, 'markdown', lines), { '```nope', 'a  =  1', '     b', '```', '' })
  local buf = child:open_buffer({ filetype = 'markdown', lines = lines })
  child:format({ buf = buf })
  expect.equality(child:notices(), {
    {
      level = H.levels.WARN,
      message = 'codestyle: no Language Plugin for the embedded language "nope" is installed;'
        .. ' its code is kept as written',
    },
  })
end

T['graft']['a part whose builder returns nil is read-only, with one warning per buffer and language'] = function()
  local lines = { '```lua fragment=expression', '  x=1', '   y=2', '```', '' }

  expect.equality(
    format({ lua = lua }, 'markdown', lines),
    { '```lua fragment=expression', 'x=1', '   y=2', '```', '' }
  )
  child:format({ buf = 0 })
  local other = child:open_buffer({ filetype = 'markdown', lines = lines })
  child:format({ buf = other })
  local warning = {
    level = H.levels.WARN,
    message = 'codestyle: Language Plugin "lua" builds no Blocks for "expression" code; it is kept as written',
  }
  expect.equality(child:notices(), { warning, warning })
end

T['graft']['an ERROR node inside a part keeps only its own text'] = function()
  local lines = { '```lua', 'x=1', 'y==2', 'z=3', '```', '' }

  expect.equality(format({ lua = lua }, 'markdown', lines), { '```lua', 'x = 1', 'y==2', 'z = 3', '```', '' })
end

T['graft']["the right margin of a grafted part is the host file's (temporary default of the named seam)"] = function()
  local lines = { '```lua', 'f(aaaa, bbbb, cccc)', '```', '' }
  local wrapping = vim.tbl_extend('force', lua, { wrap = { call_arguments = 'if_long', hard_wrap_at = 10 } })

  -- The fake markdown's margin is `general.hard_wrap_at` (120); lua's own is 10.
  expect.equality(format({ lua = wrapping }, 'markdown', lines), lines)
  -- The same lines in a lua file wrap at lua's 10.
  expect.equality(format({ lua = wrapping }, 'lua', { 'f(aaaa, bbbb, cccc)' }), {
    'f(aaaa,',
    '        bbbb,',
    '        cccc)',
  })
end

T['uses'] = MiniTest.new_set()

T['uses']['a plugin gets ctx.values.<used> and the ctx.uses.<used> handlers'] = function()
  expect.equality(format({ lua = lua }, 'useslua', { 'x=1' }), { 'x = 1' })
  expect.equality(child:plugin_values().lua.spaces.around_assignment, true)

  expect.equality(format({ lua = { spaces = { around_assignment = false } } }, 'useslua', { 'x = 1' }), { 'x=1' })
  expect.equality(child:notices(), {})
end

T['template merge'] = MiniTest.new_set()

-- The host chooses the template layers' indent Options: `tmpl`'s 3, never `inl`'s 8.
local template = { tmpl = { indent = { size = 3 } }, inl = { indent = { size = 8 } } }

T['template merge']['a host Block that crosses a markup Block is split into its children'] = function()
  -- The emphasis runs from the first fenced body into the paragraph after it,
  -- so that fenced block crosses it: its closing delimiter joins the emphasis,
  -- which indents it. The second fenced block stays whole.
  local lines = { '```x', '*a', '```', 'b*', '```y', '```', '' }

  expect.equality(format(template, 'tmpl', lines), { '```x', '*a', '   ```', '   b*', '```y', '```', '' })
  expect.equality(child:notices(), {})
end

T['template merge']['the lowest Block that holds both leaves owns the Gap'] = function()
  -- The markup words of a fenced body sit in the host's fenced block, so its
  -- rules give their Gap (two spaces) and their indent; in a paragraph the
  -- markup root owns the Gap (one space).
  local lines = { 'p   q', '', '```x', 'p   q', '```', '' }

  expect.equality(format(template, 'tmpl', lines), { 'p q', '', '```x', '   p  q', '```', '' })
  -- A list item crosses the emphasis, so its marker `-` joins the emphasis,
  -- which owns the Gap after it (one space; the item's own rule says two).
  expect.equality(format(template, 'tmpl', { '*a', '-    b*', '' }), { '*a', '   - b*', '' })
  expect.equality(child:notices(), {})
end

T['template merge']['the host chooses the indent Options of the template layers'] = function()
  local lines = { '*a', 'b*', '' }

  expect.equality(format(template, 'tmpl', lines), { '*a', '   b*', '' })
  expect.equality(format({ tmpl = { indent = { size = 2 } } }, 'tmpl', lines), { '*a', '  b*', '' })
end

T['template merge']['moved Blocks'] = MiniTest.new_set()

-- With no rule of the new parent's plugin, a child of a split host Block takes
-- the split Block's indent (IntelliJ's `TemplateFormatUtil.fillGap`), and any
-- other moved Block keeps its own (`TemplateXmlTagBlock.getIndent`).

T['template merge']['moved Blocks']["a child of a split Block takes the split Block's indent"] = function()
  -- The fenced block in the list item crosses the emphasis, so it is split.
  -- Its opening delimiter stays in the list item, which has no indent rule,
  -- and takes the fenced block's indent.
  local lines = { '- i', '', '  ```', '  *a', '  ```', '  b*', '', '  ```', '  ```', '' }

  expect.equality(
    format(template, 'tmpl', lines),
    { '- i', '', '   ```', '*a', '   ```', '   b*', '', '   ```', '   ```', '' }
  )
end

T['template merge']['moved Blocks']['a split inside a split hands down the inherited indent'] = function()
  -- The nested list, its item and its fenced block cross the emphasis. The
  -- nested item has no indent of its own, but inherits the nested list's when
  -- the list is split, and hands it to its marker.
  local lines = { '- i', '', '  - j', '', '    ```', '    *a', '    ```', '  b*', '', '  ```', '  ```', '' }

  expect.equality(
    format(template, 'tmpl', lines),
    { '- i', '', '   - j', '', '   ```', '*a', '   ```', '   b*', '', '   ```', '   ```', '' }
  )
end

T['template merge']['moved Blocks']['a markup Block under a host Block keeps its own indent'] = function()
  -- The list sits in the emphasis and takes its words; `d` keeps the indent
  -- that the emphasis gave it, since the list item has no indent rule.
  local lines = { '*a', '```', '```', '- c', '  d', '```', '```', 'b*', '' }

  expect.equality(
    format(template, 'tmpl', lines),
    { '*a', '   ```', '   ```', '   - c', '      d', '   ```', '   ```', '   b*', '' }
  )
end

T['template merge']['moved Blocks']['a host Block under a markup Block keeps its own indent'] = function()
  -- The list item ends with markup, so its fenced block joins the markup
  -- root, which has no indent rule, and keeps the list item's indent.
  local lines = { '- i', '  ```', '  ```', '  tail', '' }

  expect.equality(format(template, 'tmpl', lines), { '- i', '   ```', '   ```', 'tail', '' })
end

T['template merge']['moved Blocks']['a rule that gives an indent wins over each default'] = function()
  -- The closing delimiter of the split fenced block joins the emphasis,
  -- whose rule indents it, although the fenced block has no indent.
  expect.equality(format(template, 'tmpl', { '```', '*a', '```', 'b*', '' }), { '```', '*a', '   ```', '   b*', '' })
  -- The markup word in the fenced block: the fenced block's rule indents it.
  expect.equality(format(template, 'tmpl', { '```', 'p', '```', '' }), { '```', '   p', '```', '' })
  -- The fenced block in the emphasis: the emphasis rule indents it.
  expect.equality(format(template, 'tmpl', { '*a', '```', '```', 'b*', '' }), { '*a', '   ```', '   ```', '   b*', '' })
  expect.equality(child:notices(), {})
end

return T
