-- The fake `tables` Language Plugin (ADR-0017), on Neovim's bundled `lua`
-- parser: Lua tables as nested containers, for the Wraps and the dependent
-- line breaks of the layout, comments whose inner lines can move with them, and
-- fields whose `=` can align.

---@type codestyle.Spec
return {
  api = 1,
  id = 'tables',
  name = 'Tables',
  filetypes = { 'tables' },
  parsers = { default = { 'lua' } },
  keep_indents_on_empty_lines = 'indent.keep_on_empty_lines',
  on_marker_in_region = true,
  options = {
    { key = 'align.fields', type = 'boolean', default = false, label = 'Align fields' },
    { key = 'comments.move_inner_lines', type = 'boolean', default = false, label = 'Move inner lines' },
    { key = 'indent.use_tab', type = 'boolean', default = false, label = 'Use tab character' },
    { key = 'indent.keep_on_empty_lines', type = 'boolean', default = false, label = 'Keep indents on empty lines' },
    -- The least blank lines; -1 asks for no line break.
    { key = 'blank_lines.after_comma', type = 'integer', min = -1, max = 9, default = -1, label = 'After comma' },
    { key = 'spaces.within_braces', type = 'boolean', default = false, label = 'Within braces' },
    {
      key = 'wrap.items',
      type = 'choice',
      choices = {
        { id = 'off', label = 'Do not wrap' },
        { id = 'if_long', label = 'Wrap if long' },
        { id = 'chop_down', label = 'Chop down if long' },
        { id = 'always', label = 'Wrap always' },
      },
      default = 'off',
      label = 'Items',
    },
    {
      key = 'wrap.nested_items',
      type = 'choice',
      choices = {
        { id = 'same', label = 'As the items' },
        { id = 'off', label = 'Do not wrap' },
        { id = 'if_long', label = 'Wrap if long' },
        { id = 'chop_down', label = 'Chop down if long' },
        { id = 'always', label = 'Wrap always' },
      },
      default = 'same',
      label = 'Items of a nested table',
    },
    { key = 'wrap.first_item', type = 'boolean', default = false, label = 'Wrap the first item' },
    { key = 'wrap.braces', type = 'boolean', default = true, label = 'Break inside the braces of a multi-line table' },
    { key = 'wrap.keep_line_breaks', type = 'boolean', default = true, label = 'Keep line breaks' },
    {
      key = 'wrap.hard_wrap_at',
      type = 'integer',
      min = 1,
      max = 1000,
      inherit = 'hard_wrap_at',
      label = 'Hard wrap at',
    },
  },
  tabs = {
    {
      name = 'Wrapping',
      rows = {
        'align.fields',
        'spaces.within_braces',
        'wrap.items',
        'wrap.nested_items',
        'wrap.first_item',
        'wrap.braces',
        'wrap.keep_line_breaks',
        'wrap.hard_wrap_at',
        'blank_lines.after_comma',
        'indent.keep_on_empty_lines',
        'indent.use_tab',
        'comments.move_inner_lines',
      },
      sample = { 'x = {1, {2}}' },
    },
  },
  syntax = 'lua',
  formatter = 'codestyle.languages.tables.formatter',
}
