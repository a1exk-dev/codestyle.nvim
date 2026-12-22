-- The `luabody` formatter: the Blocks of the fake `lua`, but each statement of
-- a body has the `normal` Indent and the body has none. The first statement
-- starts where its body starts, so the body's column contains its Indent.

local indent = require('codestyle.indent')
local lua = require('codestyle.languages.lua.formatter')

---@param block codestyle.Block
---@return codestyle.Block
local function indent_statements(block)
  for _, child in ipairs(block.children) do
    if child.type == 'block' then
      child.indent = indent.none()
    elseif block.type == 'block' then
      child.indent = indent.normal()
    end
    indent_statements(child)
  end
  return block
end

---@type codestyle.Formatter
return {
  build = function(ctx)
    return indent_statements(lua.build(ctx))
  end,
  indent_options = lua.indent_options,
  rules = {},
}
