-- The fake `tables` Language Plugin (ADR-0017), on Neovim's bundled `lua`
-- parser: Lua tables as nested containers, for the Wraps and the dependent
-- line breaks of the layout.

---@type codestyle.Spec
return {
  api = 1,
  id = 'tables',
  name = 'Tables',
  filetypes = { 'tables' },
  parsers = { default = { 'lua' } },
  options = {
    { key = 'spaces.within_braces', type = 'boolean', default = false, label = 'Within braces' },
    {
      key = 'wrap.items',
      type = 'choice',
      choices = {
        { id = 'off', label = 'Do not wrap' },
        { id = 'if_long', label = 'Wrap if long' },
        { id = 'chop_down', label = 'Chop down if long' },
      },
      default = 'off',
      label = 'Items',
    },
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
      rows = { 'spaces.within_braces', 'wrap.items', 'wrap.keep_line_breaks', 'wrap.hard_wrap_at' },
      sample = { 'x = {1, {2}}' },
    },
  },
  syntax = 'lua',
  formatter = 'codestyle.languages.tables.formatter',
}
