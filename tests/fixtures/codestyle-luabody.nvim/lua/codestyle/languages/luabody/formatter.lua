-- The `luabody` formatter: the Blocks of the fake `lua`, but each statement of
-- a body has the `normal` Indent and the body has none. The first statement
-- starts where its body starts, so the body's column contains its Indent. The
-- values of a table's fields, also tables, share one backward-shift Alignment,
-- and so do all comments of the file. The inner lines of a comment
-- move with it.

local alignment = require('codestyle.alignment')
local indent = require('codestyle.indent')
local lua = require('codestyle.languages.lua.formatter')

---@param block codestyle.Block
---@param comments codestyle.Alignment
---@return codestyle.Block
local function restyle(block, comments)
  local values = block.type == 'table_constructor' and alignment.new({ backward_shift = true }) or nil
  for _, child in ipairs(block.children) do
    if child.type == 'block' then
      child.indent = indent.none()
    elseif block.type == 'block' then
      child.indent = indent.normal()
    end
    if child.type == 'field' and #child.children >= 3 then
      child.children[#child.children].alignment = values
    end
    child.move_inner_lines = child.type == 'comment'
    if child.type == 'comment' then
      child.alignment = comments
    end
    restyle(child, comments)
  end
  return block
end

---@type codestyle.Formatter
return {
  build = function(ctx)
    return restyle(
      assert(lua.build(ctx), 'the fake `lua` builds a whole file'),
      alignment.new({ backward_shift = true })
    )
  end,
  indent_options = lua.indent_options,
  rules = {},
}
