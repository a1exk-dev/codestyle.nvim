-- The whitespace pass of the Engine: a port of IntelliJ's block model
-- (`FormatProcessor`, `WrapProcessor`, `AlignmentHelper`). It changes only the
-- Gaps between leaf Blocks, and the leading blanks of the inner lines of a leaf
-- that its plugin marks. The Gap before a leaf is owned by the lowest Block
-- that holds both sides, and that Block's rules give its Spacing.
--
-- One pass places the leaves in text order: the line feeds of each Gap, the
-- indent of each line from the parent chain, the spaces of each Gap on a line,
-- and Alignment. A Wrap can break the line before a leaf, or send the pass back
-- to an earlier leaf (`engine/wrap_processor.lua`, which tells why each pass
-- ends). A finished pass can ask for another one, for the 2 reasons below.
--
-- First, a Gap whose Spacing depends on its parent gets a line break when a
-- pass puts the parent on 2 or more lines (`DependentSpacingEngine`). These
-- breaks are never dropped, so they ask for at most one pass for each such Gap.
-- When there are such Gaps, the first passes use no Wraps, so the breaks that
-- the text and the Spacing give come before the right margin. Each later pass
-- chooses the breaks of the Wraps again for its lines, but keeps the facts of
-- the Wrap processor: a chopped group stays chopped, as upstream.
--
-- Second, a backward-shift Alignment whose later member is further right shifts
-- its group. `engine/alignment_shifts.lua` tells why these shifts end between
-- two drops of all shifts.
--
-- A pass that chops a group, or that asks for a new dependent break, drops all
-- shifts: they come from lines that the new breaks split. Each Wrap is chopped
-- once and each dependent break is new once, so this happens a finite number of
-- times.
--
-- A Gap that touches a read-only part keeps its line feeds and spaces, and a
-- line whose leading indent touches one keeps its indent; the pass places the
-- leaves after them from where they are. A line's indent change is its own
-- edit from column 0, so a range can free the indent of its first line.
--
-- Each Block has its own indent Options (ADR-0008): an Indent counts with the
-- Options of its Block, and a line's indent is written with the tab Options
-- of the line's first leaf. The blank lines of the Gap before that leaf get
-- the same indent, or none, as its Block asks (ADR-0018). Each is its own
-- edit when the Gap keeps its line feeds, so a read-only part or a range
-- keeps only its own lines.
--
-- The parts of a pass have modules of their own: `engine/line_indent.lua` gives
-- the column of a line, and `engine/inner_lines.lua` moves the inner lines of a
-- marked leaf.

local alignment_shifts = require('codestyle.engine.alignment_shifts')
local columns = require('codestyle.engine.columns')
local inner_lines = require('codestyle.engine.inner_lines')
local line_indent = require('codestyle.engine.line_indent')
local read_only = require('codestyle.read_only')
local wrap_processor = require('codestyle.engine.wrap_processor')

local M = {}

--- The widest a Block on one line may be before the line breaks that depend on
--- it apply: IntelliJ's `CodeStyleConstraints.MAX_RIGHT_MARGIN`, not the
--- right margin of the Code Style (`BlockRangesMap.containsLineFeedsOrTooLong`).
local MAX_ONE_LINE_WIDTH = 1000

---@class codestyle.LayoutOptions
---@field spacing fun(parent: codestyle.Block, left: codestyle.Block, right: codestyle.Block): codestyle.Spacing?
---@field indent fun(block: codestyle.Block): codestyle.IndentOptions the indent Options of the Block (ADR-0008)
---@field keep_indents fun(block: codestyle.Block): boolean whether the blank lines before the Block get its indent (ADR-0018)
---@field right_margin fun(block: codestyle.Block): integer the widest a line of the Block may be, in display columns
---@field read_only codestyle.ReadOnly the text that must not change
---@field marker_regions codestyle.ReadOnly the text whose edits the Format Run drops after the layout (ADR-0018)

--- One leaf and the Gap before it.
---@class (private) codestyle.Leaf
---@field block codestyle.Block
---@field owner? codestyle.Block the Block that owns the Gap before the leaf, nil for the first leaf
---@field left? codestyle.Block the child of `owner` before the Gap
---@field chain codestyle.Block[] the Blocks that start at the leaf, outermost first, the leaf last
---@field spacing? codestyle.Spacing
---@field wraps codestyle.Wrap[] the wrap groups whose line break may go before the leaf, outermost first
---@field alignment? codestyle.Alignment the outermost alignment group that starts at the leaf
---@field old_col integer the display column of the leaf in the text, counted as a pass counts it
---@field old_line_feeds integer the line feeds of the Gap before the leaf in the text
---@field fixed_gap boolean the Gap before the leaf keeps its line feeds, and its spaces on one line
---@field fixed_indent boolean the leaf keeps its column when it starts a line

--- A set of Alignments. Leaves share it, so it is never changed.
---@alias codestyle.AlignmentSet table<codestyle.Alignment, true>

--- Where one pass puts a leaf.
---@class (private) codestyle.Place
---@field line_feeds integer the line feeds of the Gap before the leaf
---@field starts_line boolean
---@field col integer the display column of the leaf
---@field line integer the new line of the leaf's start
---@field keep boolean the Gap before the leaf keeps its text
---@field spaces integer the spaces of the Gap before the leaf, when it has no line feed
---@field natural_col integer the column before Alignment moved the leaf
---@field moves_with codestyle.AlignmentSet the backward-shift groups that `natural_col` moves with
---@field fixed boolean Alignment does not move the leaf
---@field shifts boolean the leaf is the first of its group on the line, so it can shift the group

--- The state of a pass before a leaf, to go back to it.
---@class (private) codestyle.PassState
---@field line integer
---@field col integer
---@field line_moves_with codestyle.AlignmentSet
---@field aligned_line? integer of the leaf's Alignment
---@field first_col? integer of the leaf's Alignment
---@field first_moves_with? codestyle.AlignmentSet of the leaf's Alignment

--- The leaves of the Block tree, and what the modules look up about it.
---@class (private) codestyle.LeafTree
---@field leaves codestyle.Leaf[] in text order
---@field first_leaf table<codestyle.Block, integer> the index of each Block's first leaf
---@field last_leaf table<codestyle.Block, integer>
---@field parent_of table<codestyle.Block, codestyle.Block>
---@field first_aligned table<codestyle.Alignment, integer> the first leaf of each alignment group

---@param root codestyle.Block
---@return codestyle.LeafTree
local function collect(root)
  local leaves, first_leaf, last_leaf, parent_of, first_aligned = {}, {}, {}, {}, {}

  ---@param block codestyle.Block
  ---@param owner? codestyle.Block
  ---@param left? codestyle.Block
  ---@param chain codestyle.Block[]
  local function walk(block, owner, left, chain)
    table.insert(chain, block)
    first_leaf[block] = #leaves + 1
    if block.alignment then
      first_aligned[block.alignment] = first_aligned[block.alignment] or #leaves + 1
    end
    if #block.children == 0 then
      local leaf = { block = block, owner = owner, left = left, chain = chain }
      for _, starting in ipairs(chain) do
        leaf.alignment = leaf.alignment or starting.alignment
      end
      table.insert(leaves, leaf)
      last_leaf[block] = #leaves
      return
    end
    for index, child in ipairs(block.children) do
      parent_of[child] = block
      if index == 1 then
        walk(child, owner, left, chain)
      else
        walk(child, block, block.children[index - 1], {})
      end
    end
    last_leaf[block] = #leaves
  end

  walk(root, nil, nil, {})
  return {
    leaves = leaves,
    first_leaf = first_leaf,
    last_leaf = last_leaf,
    parent_of = parent_of,
    first_aligned = first_aligned,
  }
end

--- The edits that give each Gap the layout that its Spacing, the Indents,
--- the Wraps and the Alignments ask for. A Gap that no rule covers keeps its
--- line breaks, and its spaces on one line. Only a Wrap can break it, only an
--- Alignment can widen it, and its blank lines and the indent of the line that
--- it starts are written as for each other Gap.
---@param root codestyle.Block
---@param lines string[]
---@param options codestyle.LayoutOptions
---@return codestyle.Edit[]
function M.edits(root, lines, options)
  local tree = collect(root)
  local leaves = tree.leaves
  local inner = inner_lines.new(leaves, lines, options)

  ---@param leaf codestyle.Leaf
  ---@return integer start_row, integer start_col, integer end_row, integer end_col
  local function range(leaf)
    local block_range = leaf.block.range
    return block_range[1], block_range[2], block_range[3], block_range[4]
  end

  ---@return boolean
  local function touches(start_row, start_col, end_row, end_col)
    return read_only.span_touches(options.read_only, start_row, start_col, end_row, end_col)
  end

  -- What does not change between passes.
  local first_member = {} ---@type table<codestyle.Wrap, integer>
  local dependents = {} ---@type integer[] leaves whose Gap depends on its parent
  for index, leaf in ipairs(leaves) do
    local start_row, start_col = range(leaf)
    leaf.fixed_indent = touches(start_row, 0, start_row, start_col)
    if index == 1 then
      leaf.old_line_feeds, leaf.fixed_gap = start_row, true
    else
      local _, _, prev_end_row, prev_end_col = range(leaves[index - 1])
      leaf.old_line_feeds = start_row - prev_end_row
      if leaf.old_line_feeds > 0 then
        leaf.fixed_gap = leaf.fixed_indent or touches(prev_end_row, prev_end_col, start_row, 0)
      else
        leaf.fixed_gap = touches(prev_end_row, prev_end_col, start_row, start_col)
      end
      if not leaf.fixed_gap then
        leaf.spacing = options.spacing(leaf.owner, leaf.left, leaf.chain[1])
        if leaf.spacing and leaf.spacing.depends_on_parent then
          table.insert(dependents, index)
        end
      end
    end
    if index == 1 or leaf.old_line_feeds > 0 then
      leaf.old_col = columns.width(lines[start_row + 1]:sub(1, start_col), options.indent(leaf.block).tab_size)
    else
      local _, _, _, prev_end_col = range(leaves[index - 1])
      leaf.old_col = inner.column_after(index - 1, leaves[index - 1].old_col, 0)
        + columns.width(lines[start_row + 1]:sub(prev_end_col + 1, start_col))
    end
    leaf.wraps = {}
    for _, block in ipairs(leaf.chain) do
      if block.wrap then
        first_member[block.wrap] = first_member[block.wrap] or index
        local may_wrap = index ~= first_member[block.wrap] or block.wrap.wrap_first
        if may_wrap and not leaf.fixed_gap then
          table.insert(leaf.wraps, block.wrap)
        end
      end
    end
  end

  local wraps = wrap_processor.new(root, leaves)
  local shifts = alignment_shifts.new(tree)
  local indents = line_indent.new(tree, options.indent)
  local dependent_breaks = {} ---@type table<integer, true> leaves on a new line because their parent has 2 or more lines
  local wrapping = #dependents == 0 -- whether the pass uses the Wraps

  --- The line feeds of the Gap before a leaf without its Wraps.
  ---@param index integer
  ---@param leaf codestyle.Leaf
  ---@return integer
  local function line_feeds_of(index, leaf)
    local old, spacing = leaf.old_line_feeds, leaf.spacing
    if leaf.fixed_gap or not spacing then
      return old
    end
    local line_feeds = 0
    -- A Spacing that joins line breaks still keeps blank lines when it has a
    -- `keep_blank_lines` of 1 or more (`WhiteSpace.arrangeLineFeeds`).
    local keeps_blank_lines = old > 1 and (spacing.keep_blank_lines or 0) > 0
    if old > 0 and spacing.keep_line_breaks or keeps_blank_lines then
      line_feeds = math.min(old, (spacing.keep_blank_lines or math.huge) + 1)
    end
    line_feeds = math.max(line_feeds, spacing.min_line_feeds)
    return line_feeds == 0 and dependent_breaks[index] and 1 or line_feeds
  end

  --- The spaces of a Gap that stays on one line, and whether it keeps its text.
  ---@param index integer
  ---@param leaf codestyle.Leaf
  ---@return integer, boolean
  local function spaces_of(index, leaf)
    local spacing = leaf.spacing
    if spacing and leaf.old_line_feeds > 0 then
      -- The Spacing joins the lines.
      return spacing.min_spaces, false
    end
    local start_row, start_col = range(leaf)
    local _, _, _, prev_end_col = range(leaves[index - 1])
    local spaces = columns.width(lines[start_row + 1]:sub(prev_end_col + 1, start_col))
    if not spacing then
      return spaces, true
    end
    return math.min(math.max(spaces, spacing.min_spaces), spacing.max_spaces), false
  end

  --- One pass.
  ---@return codestyle.Place[]
  local function pass()
    local places = {} ---@type codestyle.Place[]
    local states = {} ---@type codestyle.PassState[]
    local line, col = 0, 0
    local aligned_line = {} ---@type table<codestyle.Alignment, integer>
    local first_col = {} ---@type table<codestyle.Alignment, integer>
    local moves_with = {} ---@type table<integer, codestyle.AlignmentSet> the groups that the column of each leaf moves with
    local first_moves_with = {} ---@type table<codestyle.Alignment, codestyle.AlignmentSet> the same for the leaf of `first_col`
    local line_moves_with = {} ---@type codestyle.AlignmentSet

    --- Where the leaf goes with these line feeds before it.
    ---@param index integer
    ---@param line_feeds integer
    ---@return codestyle.Place
    local function locate(index, line_feeds)
      local leaf = leaves[index]
      local start_row, start_col = range(leaf)
      local starts_line = index == 1 or line_feeds > 0
      local new_line, new_col, groups = line + line_feeds, col, line_moves_with
      local keep, fixed = false, false
      if starts_line then
        groups = {}
        fixed = leaf.fixed_indent
        if fixed then
          new_col = columns.width(lines[start_row + 1]:sub(1, start_col), options.indent(leaf.block).tab_size)
        else
          local source
          new_col, source = indents.column(index, places)
          groups = source and moves_with[source] or {}
        end
      else
        local spaces
        spaces, keep = spaces_of(index, leaf)
        fixed = leaf.fixed_gap
        new_col = col + spaces
      end

      local natural_col = new_col
      local alignment = leaf.alignment
      if alignment and aligned_line[alignment] ~= new_line then
        local target = shifts.column(alignment) or first_col[alignment]
        if target and not fixed and (starts_line or new_col < target) then
          keep = keep and new_col == target
          new_col = target
        end
      end
      return {
        line_feeds = line_feeds,
        starts_line = starts_line,
        col = new_col,
        line = new_line,
        keep = keep,
        spaces = new_col - col,
        natural_col = natural_col,
        moves_with = groups,
        fixed = fixed,
        shifts = false,
      }
    end

    --- Puts the leaf at its place, and moves to the end of the leaf.
    ---@param index integer
    ---@param place codestyle.Place
    local function put(index, place)
      local leaf = leaves[index]
      local start_row, _, end_row = range(leaf)
      local alignment = leaf.alignment
      states[index] = {
        line = line,
        col = col,
        line_moves_with = line_moves_with,
        aligned_line = alignment and aligned_line[alignment],
        first_col = alignment and first_col[alignment],
        first_moves_with = alignment and first_moves_with[alignment],
      }
      places[index] = place
      line, line_moves_with = place.line, place.moves_with

      if alignment and aligned_line[alignment] ~= line then
        aligned_line[alignment] = line
        place.shifts = true
        if not (shifts.column(alignment) or first_col[alignment]) then
          first_col[alignment] = place.natural_col
          first_moves_with[alignment] = place.moves_with
        end
        if not place.fixed then
          local group = alignment.backward_shift and { [alignment] = true } or {}
          line_moves_with = vim.tbl_extend('force', line_moves_with, first_moves_with[alignment] or {}, group)
        end
      end

      moves_with[index] = line_moves_with

      col = inner.column_after(index, place.col, place.line_feeds)
      if start_row ~= end_row then
        line = line + end_row - start_row
        -- The text after moved inner lines moves with the leaf that moves them.
        line_moves_with = leaf.block.move_inner_lines and line_moves_with or {}
      end
    end

    --- Takes back the leaves from `target` on, which end before `index`.
    ---@param target integer
    ---@param index integer
    local function go_back(target, index)
      for placed = index - 1, target, -1 do
        local state, alignment = states[placed], leaves[placed].alignment
        line, col, line_moves_with = state.line, state.col, state.line_moves_with
        if alignment then
          aligned_line[alignment] = state.aligned_line
          first_col[alignment] = state.first_col
          first_moves_with[alignment] = state.first_moves_with
        end
      end
    end

    wraps.start_pass()
    local index = 1
    while index <= #leaves do
      local leaf = leaves[index]
      local start_row, start_col, end_row, end_col = range(leaf)
      local place = locate(index, index == 1 and start_row or line_feeds_of(index, leaf))
      local target ---@type integer?
      if wrapping then
        local too_long = start_row == end_row
          and place.col + columns.width(lines[start_row + 1]:sub(start_col + 1, end_col))
            > options.right_margin(leaf.block)
        local breaks
        breaks, target = wraps.visit(index, place.starts_line, too_long)
        if breaks then
          place = locate(index, 1)
        end
      end
      if target then
        go_back(target, index)
        index = target
      else
        put(index, place)
        index = index + 1
      end
    end
    return places
  end

  --- Records the dependent line breaks that the places of a finished pass ask
  --- for. Returns whether there is a new one.
  ---@param places codestyle.Place[]
  ---@return boolean
  local function add_dependent_breaks(places)
    local added = false
    for _, index in ipairs(dependents) do
      if not dependent_breaks[index] then
        local parent = leaves[index].owner --[[@as codestyle.Block]]
        local first, last = places[tree.first_leaf[parent]], tree.last_leaf[parent]
        local start_row, _, end_row = range(leaves[last])
        local multiline = places[last].line + end_row - start_row > first.line
        if multiline or places[last - 1].col - first.col > MAX_ONE_LINE_WIDTH then
          dependent_breaks[index] = true
          added = true
        end
      end
    end
    return added
  end

  local places ---@type codestyle.Place[]?
  repeat
    local chops = wraps.chops()
    places = pass()
    local restart = add_dependent_breaks(places)
    if restart or wraps.chops() > chops then
      restart = shifts.drop() or restart
    end
    if restart then
      places = nil
    elseif not wrapping then
      wrapping = true
      places = nil
    elseif shifts.shift(places) then
      places = nil
    end
  until places
  ---@cast places codestyle.Place[]

  local edits = {}

  --- Adds the edit unless the text is already there.
  local function edit(start_row, start_col, end_row, end_col, text)
    local rows = vim.list_slice(lines, start_row + 1, end_row + 1)
    rows[#rows] = rows[#rows]:sub(1, end_col)
    rows[1] = rows[1]:sub(start_col + 1)
    if table.concat(rows, '\n') ~= text then
      table.insert(
        edits,
        { start_row = start_row, start_col = start_col, end_row = end_row, end_col = end_col, text = text }
      )
    end
  end

  for index, leaf in ipairs(leaves) do
    local place = places[index]
    local start_row, start_col, end_row = range(leaf)
    local prev_end_row, prev_end_col = 0, 0
    if index > 1 then
      local _
      _, _, prev_end_row, prev_end_col = range(leaves[index - 1])
    end
    local old = leaf.old_line_feeds
    local indent = columns.render(place.col, options.indent(leaf.block))
    local blank = options.keep_indents(leaf.block) and indent or ''
    local line_feeds = '\n' .. (blank .. '\n'):rep(place.line_feeds - 1)
    if place.line_feeds > 0 and old > 0 or index == 1 then
      if place.line_feeds ~= old then
        edit(prev_end_row, prev_end_col, start_row, 0, line_feeds)
      else
        for row = index == 1 and 0 or prev_end_row + 1, start_row - 1 do
          local line = lines[row + 1]
          if line:match('^%s*$') and not touches(row, 0, row, #line) then
            edit(row, 0, row, #line, blank)
          end
        end
      end
      if not leaf.fixed_indent then
        edit(start_row, 0, start_row, start_col, indent)
      end
    elseif place.line_feeds > 0 then
      -- A new line in a Gap that had none.
      edit(prev_end_row, prev_end_col, start_row, start_col, line_feeds .. indent)
    elseif not place.keep then
      edit(prev_end_row, prev_end_col, start_row, start_col, (' '):rep(place.spaces))
    end

    local starts_line = index == 1 or place.line_feeds > 0 and old > 0
    local reindented = starts_line and not leaf.fixed_indent and lines[start_row + 1]:sub(1, start_col) ~= indent
    for _, line in ipairs(inner.blanks(index, place, reindented)) do
      edit(line.row, 0, line.row, line.old_length, line.text)
    end
  end
  return edits
end

return M
