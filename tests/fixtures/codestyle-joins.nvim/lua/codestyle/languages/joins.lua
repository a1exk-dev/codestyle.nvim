-- A fake Language Plugin on the `lua` parser whose Options are the fields of
-- one Spacing that joins line breaks (`keep_line_breaks = false`).

---@type codestyle.Spec
return {
  api = 1,
  id = 'joins',
  name = 'Joins line breaks',
  filetypes = { 'joins' },
  parsers = { default = { 'lua' } },
  options = {
    { key = 'gap.min_line_feeds', type = 'integer', min = 0, max = 9, default = 0, label = 'Minimum line feeds' },
    -- -1 stands for a Spacing with no `keep_blank_lines`.
    { key = 'gap.keep_blank_lines', type = 'integer', min = -1, max = 9, default = -1, label = 'Keep blank lines' },
  },
  formatter = 'codestyle.languages.joins.formatter',
}
