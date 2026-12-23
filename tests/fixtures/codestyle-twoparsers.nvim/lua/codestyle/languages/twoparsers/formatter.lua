-- The formatter of the fake with two parsers. Each of its two rules needs a
-- node type that only one of the grammars has, so the output shows the parser
-- of the run: one space around `=` with `lua`, two with `c`. A `before` step
-- drops the type of each `c` declaration, so that `lua` reads the text after it.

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

---@param node_type string
---@param count integer
---@return codestyle.Rule
local function around_assignment(node_type, count)
  return {
    nodes = { node_type },
    spacing = function(_, left, right)
      if left.type == '=' or right.type == '=' then
        return spacing.spaces(count)
      end
    end,
  }
end

---@type codestyle.Formatter
return {
  before = {
    function(ctx)
      local edits = {}
      if not ctx.values.conversion.drop_types then
        return edits
      end
      for declaration in ctx.root:iter_children() do
        local type_node = declaration:field('type')[1]
        local declarator = declaration:field('declarator')[1]
        if type_node and declarator then
          local start_row, start_col = type_node:start()
          local end_row, end_col = declarator:start()
          table.insert(
            edits,
            { start_row = start_row, start_col = start_col, end_row = end_row, end_col = end_col, text = '' }
          )
        end
      end
      return edits
    end,
  },
  build = function(ctx)
    -- For the tests of `ctx.filetype`.
    _G.codestyle_test_build = { language = ctx.language, filetype = ctx.filetype }
    return build_node(ctx.root)
  end,
  rules = { around_assignment('variable_list', 1), around_assignment('translation_unit', 2) },
}
