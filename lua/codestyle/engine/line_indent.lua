-- The column of a line: a port of IntelliJ's
-- `AbstractBlockWrapper.getChildOffset` (ADR-0021). It adds the Indent of each
-- Block that starts a line to the column of the nearest parent that starts an
-- earlier line. A Block in the middle of a line adds its Indent only when a
-- sibling before it already used it.

local M = {}

---@class codestyle.LineIndent
---@field column fun(index: integer, places: codestyle.Place[]): integer, integer? the column of the line that a leaf starts, from the places of the leaves before it, and the leaf whose column it counts from

---@param indent? codestyle.Indent
---@param options codestyle.IndentOptions
---@return integer
local function indent_columns(indent, options)
  local kind = indent and indent.kind
  if kind == 'normal' then
    return options.size
  elseif kind == 'continuation' then
    return options.continuation
  end
  return 0
end

---@param tree codestyle.LeafTree
---@param indent_options fun(block: codestyle.Block): codestyle.IndentOptions
---@return codestyle.LineIndent
function M.new(tree, indent_options)
  local first_leaf, parent_of, first_aligned = tree.first_leaf, tree.parent_of, tree.first_aligned

  -- The Blocks whose column contains the Indent of a first child when they start
  -- a line, so their other children count from a Block above (IntelliJ's
  -- `CAN_USE_FIRST_CHILD_INDENT_AS_BLOCK_INDENT`, inverted).
  local indented_first = {} ---@type table<codestyle.Block, true>
  for index, leaf in ipairs(tree.leaves) do
    if not (leaf.alignment and first_aligned[leaf.alignment] < index) then
      for depth = #leaf.chain, 2, -1 do
        local block, parent = leaf.chain[depth], leaf.chain[depth - 1]
        if indented_first[block] or indent_columns(block.indent, indent_options(block)) ~= 0 then
          indented_first[parent] = true
        end
      end
    end
  end

  ---@type codestyle.LineIndent
  return {
    column = function(index, places)
      ---@param block codestyle.Block
      ---@return boolean
      local function starts_line(block)
        local first = first_leaf[block]
        return first == index or places[first].starts_line
      end

      --- IntelliJ's `indentAlreadyUsedBefore`: a child of `parent` before `child`
      --- starts a line.
      ---@param parent codestyle.Block
      ---@param child codestyle.Block
      ---@return boolean
      local function used_before(parent, child)
        for _, sibling in ipairs(parent.children) do
          if sibling == child then
            return false
          elseif starts_line(sibling) then
            return true
          end
        end
        return false
      end

      --- IntelliJ's `createAlignmentIndent`: the leaf whose column a child counts
      --- from when `parent` is aligned, the first leaf of the group; nil when that
      --- leaf is before `parent` on the same line.
      ---@param parent codestyle.Block
      ---@param child codestyle.Block
      ---@return integer?
      local function alignment_anchor(parent, child)
        local first = first_leaf[parent]
        local block = parent ---@type codestyle.Block?
        while block and not block.alignment do
          local above = parent_of[block]
          block = above and first_leaf[above] == first and above or nil
        end
        local alignment = block and block.alignment
        if not alignment or alignment == child.alignment then
          return nil
        end
        local anchor = first_aligned[alignment]
        if anchor == first then
          return anchor
        end
        for between = anchor + 1, first - 1 do
          if places[between].starts_line then
            return anchor
          end
        end
        return nil
      end

      local column = 0
      local block = tree.leaves[index].block
      local parent = parent_of[block]
      while parent do
        local block_starts, parent_starts = starts_line(block), starts_line(parent)
        if block_starts or (not parent_starts and used_before(parent, block)) then
          column = column + indent_columns(block.indent, indent_options(block))
        end
        local above = parent_of[parent]
        if first_leaf[parent] ~= index and not (parent_starts and above and indented_first[parent]) then
          local source = block_starts and alignment_anchor(parent, block) or parent_starts and first_leaf[parent]
          if source then
            return column + places[source].col, source
          end
        end
        block, parent = parent, above
      end
      return column
    end,
  }
end

return M
