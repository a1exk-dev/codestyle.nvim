-- The line breaks that Wraps give: a port of IntelliJ's `WrapProcessor`. The
-- layout visits the leaves in text order and asks here whether a line break
-- goes before each. The answer can also be an earlier leaf to go back to:
--
-- - A line that is too long goes back to its wrap candidate, the last leaf of
--   the line that a Wrap may break. A leaf of a nested Wrap never replaces a
--   candidate of a Wrap around it, so the outer container breaks first.
-- - The first break of a nested Wrap on a line goes back to an outer candidate
--   too. An outer chop down if long then chops its whole group. An outer wrap
--   if long breaks, and when the nested Wrap still breaks on the new line, it
--   goes back once more and drops that outer break.
-- - A chop down if long that does not fit goes back to the first leaf of its
--   group.
--
-- The visits end. Two kinds of going back happen a finite number of times,
-- because each one records a fact that is never dropped: a group is chopped
-- (once for each Wrap), and a nested Wrap ignores an outer one at a leaf (once
-- for each pair of Wraps and leaf). Each other going back is to a candidate,
-- which has no line break; the next visit gives it one, or records one of
-- those facts. Between two facts the breaks before the candidate stay, so
-- the row of "break or no break" of all leaves, read in text order, only grows
-- as a number does when a 0 becomes a 1 and only the digits after it change.
-- It has a largest value, so no endless series of candidates exists. A Gap
-- that has a line break without a Wrap is never a candidate, so dependent
-- line breaks only take candidates away.

local M = {}

---@class codestyle.WrapProcessor
---@field start_pass fun() forgets the current line, but no fact and no break, before a pass from the first leaf
---@field visit fun(index: integer, has_line_feed: boolean, too_long: boolean): boolean, integer? whether a Wrap breaks the line before the leaf, or the leaf to go back to
---@field chops fun(): integer how many chop-down groups are chopped, a number that only grows

--- The Wraps around each Wrap (`WrapImpl.registerParent`).
---@param root codestyle.Block
---@return table<codestyle.Wrap, table<codestyle.Wrap, true>>
local function outer_wraps(root)
  local outer = {} ---@type table<codestyle.Wrap, table<codestyle.Wrap, true>>

  ---@param block codestyle.Block
  ---@param around? codestyle.Wrap
  local function walk(block, around)
    local wrap = block.wrap
    if wrap then
      outer[wrap] = outer[wrap] or {}
      if around and around ~= wrap and not outer[wrap][around] and not outer[around][wrap] then
        outer[wrap][around] = true
        for above in pairs(outer[around]) do
          outer[wrap][above] = true
        end
      end
    end
    for _, child in ipairs(block.children) do
      walk(child, wrap or around)
    end
  end

  walk(root, nil)
  return outer
end

---@param root codestyle.Block
---@param leaves codestyle.Leaf[]
---@return codestyle.WrapProcessor
function M.new(root, leaves)
  local outer = outer_wraps(root)

  -- Facts that stay, also between passes.
  local chopped = {} ---@type table<codestyle.Wrap, true> chop-down groups that do not fit
  local chops = 0 -- the size of `chopped`
  local ignored = {} ---@type table<integer, table<codestyle.Wrap, table<codestyle.Wrap, true>>> by leaf and nested Wrap, the outer Wraps that do not count

  -- These 2 stay between passes too, as the line feeds of a `WhiteSpace` and the
  -- chop start of a `WrapImpl` do upstream. They only help to choose where a
  -- visit goes back to, so the visits end with any values of them.
  local broken = {} ---@type table<integer, true> leaves that a Wrap put on a new line at their last visit
  local chop_start = {} ---@type table<codestyle.Wrap, integer> the first leaf of a group that is not chopped
  local candidate ---@type integer? the leaf that breaks when the line is too long
  local first_wrapped ---@type integer? the leaf that a Wrap put at the start of the line

  --- Whether `wrap` is inside the outermost Wrap of leaf `other`.
  ---@param wrap codestyle.Wrap
  ---@param other integer
  ---@param index integer the leaf of `wrap`
  ---@return boolean
  local function is_inside(wrap, other, index)
    local around = leaves[other].wraps[1]
    local ignores = ignored[index] and ignored[index][wrap]
    return outer[wrap][around] == true and not (ignores and ignores[around])
  end

  ---@param wrap codestyle.Wrap
  ---@param index integer
  ---@return boolean
  local function can_replace_candidate(wrap, index)
    return not candidate or chopped[wrap] == true or not is_inside(wrap, candidate, index)
  end

  --- The Wrap that breaks before the leaf, the outermost first.
  ---@param index integer
  ---@param too_long boolean
  ---@return codestyle.Wrap?
  local function wrap_to_use(index, too_long)
    local wraps = leaves[index].wraps
    if candidate == index then
      return wraps[1]
    end
    for _, wrap in ipairs(wraps) do
      if too_long or wrap.type == 'always' or chopped[wrap] then
        return wrap
      end
    end
  end

  ---@param index integer
  ---@return boolean, integer
  local function go_back(index)
    if candidate and candidate > index then
      candidate = nil
    end
    if first_wrapped and first_wrapped > index then
      first_wrapped = nil
    end
    return false, index
  end

  local processor = {}

  function processor.start_pass()
    candidate, first_wrapped = nil, nil
  end

  function processor.chops()
    return chops
  end

  function processor.visit(index, has_line_feed, too_long)
    local leaf = leaves[index]
    local was_broken = has_line_feed or broken[index]
    broken[index] = nil
    if was_broken then
      first_wrapped = nil
    end

    local wrap = wrap_to_use(index, too_long)
    if not wrap and not has_line_feed then
      for _, other in ipairs(leaf.wraps) do
        if can_replace_candidate(other, index) then
          candidate = index
        end
        if other.type == 'chop_down' then
          chop_start[other] = math.min(chop_start[other] or index, index)
        end
      end
      if too_long and candidate then
        return go_back(candidate)
      end
      if leaf.block.range[1] ~= leaf.block.range[3] then
        candidate = nil
      end
      return false
    end

    if wrap and not has_line_feed and not can_replace_candidate(wrap, index) then
      return go_back(candidate --[[@as integer]])
    end
    if wrap and wrap.type == 'chop_down' and not chopped[wrap] then
      chopped[wrap] = true
      chops = chops + 1
      if chop_start[wrap] and chop_start[wrap] < index then
        return go_back(chop_start[wrap])
      end
    end
    candidate = nil
    if not wrap or has_line_feed then
      return false
    end

    broken[index] = true
    if not was_broken then
      if first_wrapped and is_inside(wrap, first_wrapped, index) then
        ignored[index] = ignored[index] or {}
        ignored[index][wrap] = ignored[index][wrap] or {}
        ignored[index][wrap][leaves[first_wrapped].wraps[1]] = true
        return go_back(first_wrapped)
      end
      first_wrapped = index
    end
    return true
  end

  return processor
end

return M
