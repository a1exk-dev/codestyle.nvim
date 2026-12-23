-- The columns that backward-shift Alignments move to. After each pass, a group
-- shifts right to its member furthest right, and the next pass uses the new
-- column.
--
-- The shifts end, whatever breaks the passes choose. Each leaf knows the
-- backward-shift groups that its column moves with. A member can shift its
-- group only when the group is recorded as counting from these groups, and a
-- record that would close a cycle is refused (ADR-0021). So a group that counts
-- from no other has columns that only the breaks decide. The sets of breaks are
-- finite, so these columns have a largest value. The same is then true for each
-- group that counts only from such groups, and so on for all. A shift only goes
-- right, by whole columns, so each group shifts a finite number of times. The
-- first member alone starts no shift, as in `AbstractBlockAlignmentProcessor`,
-- so a lone member never moves.
--
-- This is true between two calls of `drop`, so the caller must drop the shifts
-- a finite number of times.

local M = {}

---@class codestyle.AlignmentShifts
---@field column fun(alignment: codestyle.Alignment): integer? the column of a group that shifted
---@field shift fun(places: codestyle.Place[]): boolean shifts each group to its member furthest right in a finished pass; whether a group moved
---@field drop fun(): boolean forgets all shifts; whether there was one

---@param tree codestyle.LeafTree
---@return codestyle.AlignmentShifts
function M.new(tree)
  local columns = {} ---@type table<codestyle.Alignment, integer>
  local counts_from = {} ---@type table<codestyle.Alignment, codestyle.AlignmentSet> the groups that each group counts from

  --- Whether a leaf that moves with these groups may shift `alignment`: none of
  --- them is the group itself or counts from it.
  ---@param alignment codestyle.Alignment
  ---@param groups codestyle.AlignmentSet
  ---@param seen? codestyle.AlignmentSet
  ---@return boolean
  local function may_shift(alignment, groups, seen)
    seen = seen or {}
    for group in pairs(groups) do
      if group == alignment then
        return false
      elseif not seen[group] then
        seen[group] = true
        if not may_shift(alignment, counts_from[group] or {}, seen) then
          return false
        end
      end
    end
    return true
  end

  ---@type codestyle.AlignmentShifts
  return {
    column = function(alignment)
      return columns[alignment]
    end,
    shift = function(places)
      local shifted = false
      for index, place in ipairs(places) do
        local alignment = tree.leaves[index].alignment
        if alignment and alignment.backward_shift and place.shifts and may_shift(alignment, place.natural_groups) then
          counts_from[alignment] = vim.tbl_extend('force', counts_from[alignment] or {}, place.natural_groups)
          local first = places[tree.first_aligned[alignment]]
          if place.natural_col > (columns[alignment] or first.natural_col) then
            columns[alignment] = place.natural_col
            shifted = true
          end
        end
      end
      return shifted
    end,
    drop = function()
      local any = next(columns) ~= nil
      columns, counts_from = {}, {}
      return any
    end,
  }
end

return M
