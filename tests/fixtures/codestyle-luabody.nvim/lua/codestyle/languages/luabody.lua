-- A fake Language Plugin on the bundled `lua` parser whose Blocks give the
-- indent of a body to each statement, not to the body.

---@type codestyle.Spec
return {
  api = 1,
  id = 'luabody',
  name = 'Lua (indented statements)',
  filetypes = { 'luabody' },
  parsers = { default = { 'lua' } },
  options = {},
  formatter = 'codestyle.languages.luabody.formatter',
}
