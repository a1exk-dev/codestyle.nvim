-- The fake `tables` formatter: the items of each table have a normal Indent
-- and share one Wrap, and the Gaps inside its braces get a line break when the
-- table is on 2 or more lines.

local block = require('codestyle.block')
local indent = require('codestyle.indent')
local spacing_builder = require('codestyle.spacing_builder')
local wrap = require('codestyle.wrap')

local wrap_types = { if_long = 'normal', chop_down = 'chop_down' }
local punctuation = { ['{'] = true, ['}'] = true, [','] = true }

---@param node TSNode
---@param values codestyle.Values
---@return codestyle.Block
local function build_node(node, values)
  local children = {}
  if node:type() ~= 'comment' then
    for child in node:iter_children() do
      table.insert(children, build_node(child, values))
    end
  end
  if node:type() == 'table_constructor' then
    local wrap_type = wrap_types[values.wrap.items]
    local items = wrap_type and wrap.new(wrap_type) or nil
    for _, child in ipairs(children) do
      if not punctuation[child.type] then
        child.indent = indent.normal()
        child.wrap = items
      end
    end
  end
  return block.new({
    node = node,
    children = children,
    move_inner_lines = node:type() == 'comment' and values.comments.move_inner_lines,
  })
end

---@param values codestyle.Values
---@return boolean
local function within_braces(values)
  return values.spaces.within_braces
end

---@type codestyle.Formatter
return {
  build = function(ctx)
    return build_node(ctx.root, ctx.values)
  end,
  indent_options = function(values)
    return { size = 4, continuation = 8, use_tab = values.indent.use_tab, tab_size = 4 }
  end,
  right_margin = function(values)
    return values.wrap.hard_wrap_at
  end,
  rules = spacing_builder
    .new({
      keep_line_breaks = function(values)
        return values.wrap.keep_line_breaks
      end,
    })
    .after_inside('{', 'table_constructor')
    .space_if(within_braces, true)
    .before_inside('}', 'table_constructor')
    .spaces(function(values)
      return within_braces(values) and 1 or 0
    end, true)
    .before(',')
    .none()
    .after(',')
    .spacing(1, 1, function(values)
      return values.blank_lines.after_comma + 1
    end, function(values)
      return values.wrap.keep_line_breaks
    end)
    .rules(),
}
