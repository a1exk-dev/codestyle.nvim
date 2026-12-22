-- The `joins` formatter: one Block per parser node, and one rule that joins
-- the Gap after each `,` of a table by the Options.

local block = require('codestyle.block')
local spacing = require('codestyle.spacing')

---@param node TSNode
---@return codestyle.Block
local function build_node(node)
  local children = {}
  for child in node:iter_children() do
    table.insert(children, build_node(child))
  end
  return block.new({ node = node, children = children })
end

---@type codestyle.Formatter
return {
  build = function(ctx)
    return build_node(ctx.root)
  end,
  rules = {
    {
      nodes = { 'table_constructor', ',' },
      spacing = function(parent, left, _, values)
        if parent.type == 'table_constructor' and left.type == ',' then
          local keep = values.gap.keep_blank_lines
          return spacing.create(1, 1, values.gap.min_line_feeds, false, keep >= 0 and keep or nil)
        end
      end,
    },
  },
}
