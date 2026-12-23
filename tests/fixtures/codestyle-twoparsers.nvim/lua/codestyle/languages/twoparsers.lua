-- A fake (ADR-0017) with two installed parsers, for the choice of the parser
-- by the text (ADR-0015): `x=1` is only `lua`, `int x=1;` only `c`, and `x=1;`
-- both. Its Arrangement is the fake `c` plugin's, so that plugin must be on
-- the runtimepath too.

---@type codestyle.Spec
return {
  api = 1,
  id = 'twoparsers',
  name = 'Two Parsers',
  filetypes = { 'twoparsers', 'oneparser', 'badfallback', 'badonly' },
  parsers = {
    default = { 'lua', 'c' },
    oneparser = { 'no_such_parser', 'c' },
    nosuchparser = { 'no_such_parser' },
    -- A test writes a `bad_parser` file that does not load.
    badfallback = { 'lua', 'bad_parser' },
    badonly = { 'no_such_parser', 'bad_parser' },
  },
  options = {
    { key = 'conversion.drop_types', type = 'boolean', default = false, label = 'Drop types' },
  },
  tabs = { { name = 'Other', rows = { 'conversion.drop_types' }, sample = { 'int x=1;' } } },
  formatter = 'codestyle.languages.twoparsers.formatter',
  -- Sorts the top-level declarations, which only the `c` tree has.
  arrangement = {
    module = 'codestyle.languages.c.arrangement',
    panel = 'sort',
    types = { 'declaration' },
    name = true,
    default = {
      enabled = true,
      aliases = {},
      keep_together = {},
      slots = { { { is = { 'declaration' }, order = 'by_name' } } },
    },
  },
}
