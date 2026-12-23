-- The inner lines of a multi-line leaf that its plugin marks (ADR-0002). They
-- move by as many columns as the leaf (`shiftIndentInside`), each with its own
-- edit. A leaf that keeps its place, so also each leaf of a second run, moves
-- no line.

local columns = require('codestyle.engine.columns')
local read_only = require('codestyle.read_only')

local M = {}

---@class codestyle.InnerLines
---@field column_after fun(index: integer, col: integer, line_feeds: integer): integer the display column after a leaf that goes to `col`, with these line feeds before it
---@field blanks fun(index: integer, place: codestyle.Place, reindented: boolean): { row: integer, old_length: integer, text: string }[] the new blanks of each inner line, for a leaf whose line gets a new indent when `reindented`

---@param leaves codestyle.Leaf[]
---@param lines string[]
---@param options codestyle.LayoutOptions
---@return codestyle.InnerLines
function M.new(leaves, lines, options)
  --- How many columns the inner lines of a leaf move when the leaf goes to `col`.
  ---@param index integer
  ---@param col integer
  ---@param line_feeds integer the new line feeds of the Gap before the leaf
  ---@return integer
  local function shift_of(index, col, line_feeds)
    local leaf = leaves[index]
    local start_row, start_col, end_row = unpack(leaf.block.range)
    if not leaf.block.move_inner_lines or start_row == end_row or col == leaf.old_col then
      return 0
    end
    -- The leaf stays where it is when the edit before it is dropped.
    local gap_row, gap_col = start_row, 0
    if index > 1 and line_feeds == 0 then
      gap_row, gap_col = unpack(leaves[index - 1].block.range, 3)
    end
    local dropped = read_only.span_touches(options.marker_regions, gap_row, gap_col, start_row, start_col)
    return dropped and 0 or col - leaf.old_col
  end

  --- The new blanks at the start of an inner line of a leaf that moves by
  --- `shift` columns, and the length of the old ones. Nil when the line keeps
  --- its text.
  ---@param block codestyle.Block
  ---@param row integer
  ---@param shift integer
  ---@return string? blanks
  ---@return integer? old_length
  local function moved_blanks(block, row, shift)
    local _, _, end_row, end_col = unpack(block.range)
    local line = lines[row + 1]
    if row == end_row then
      line = line:sub(1, end_col)
    end
    local old = line:match('^[ \t]*')
    local blank = old == line
    -- Blanks before the end of the Block with no text are the next leaf's indent.
    if
      blank and row == end_row
      or read_only.span_touches(options.read_only, row, 0, row, #old)
      or read_only.span_touches(options.marker_regions, row, 0, row, #old)
    then
      return nil
    end
    if blank and not options.keep_indents(block) then
      return '', #old
    end
    local indent = options.indent(block)
    return columns.render(math.max(columns.width(old, indent.tab_size) + shift, 0), indent), #old
  end

  ---@type codestyle.InnerLines
  return {
    column_after = function(index, col, line_feeds)
      local block = leaves[index].block
      local start_row, start_col, end_row, end_col = unpack(block.range)
      if start_row == end_row then
        return col + columns.width(lines[start_row + 1]:sub(start_col + 1, end_col))
      end
      local line = lines[end_row + 1]:sub(1, end_col)
      local shift = shift_of(index, col, line_feeds)
      if shift ~= 0 then
        local blanks, old_length = moved_blanks(block, end_row, shift)
        line = blanks and blanks .. line:sub(old_length + 1) or line
      end
      return columns.width(line, options.indent(block).tab_size)
    end,
    blanks = function(index, place, reindented)
      local block = leaves[index].block
      local start_row, start_col, end_row = unpack(block.range)
      local moved = {}
      if not block.move_inner_lines or start_row == end_row then
        return moved
      end
      local shift = shift_of(index, place.col, place.line_feeds)
      -- An indent of the same width with other tabs changes the inner lines too.
      local kept = read_only.span_touches(options.marker_regions, start_row, 0, start_row, start_col)
      if shift ~= 0 or reindented and not kept then
        for row = start_row + 1, end_row do
          local blanks, old_length = moved_blanks(block, row, shift)
          if blanks then
            table.insert(moved, { row = row, old_length = old_length, text = blanks })
          end
        end
      end
      return moved
    end,
  }
end

return M
