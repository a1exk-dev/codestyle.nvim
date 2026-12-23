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
-- its group. These shifts end too, whatever breaks the passes choose. Each
-- leaf knows the backward-shift groups that its column moves with. A member can
-- shift its group only when the group is recorded as counting from these
-- groups, and a record that would close a cycle is refused (ADR-0021). So a
-- group that counts from no other has columns that only the breaks decide. The
-- sets of breaks are finite, so these columns have a largest value. The same is
-- then true for each group that counts only from such groups, and so on for
-- all. A shift only goes right, by whole columns, so each group shifts a finite
-- number of times. The first member alone starts no shift, as in
-- `AbstractBlockAlignmentProcessor`, so a lone member never moves.
--
-- A pass that chops a group, or that asks for a new dependent break, drops all
-- shifts: they come from lines that the new breaks split. Each Wrap is chopped
-- once and each dependent break is new once, so this happens a finite number of
-- times, and the text above is true for the passes between two drops.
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
-- The inner lines of a multi-line leaf that its plugin marks move by as many
-- columns as the leaf (`shiftIndentInside`). Each is its own edit too. A leaf
-- that keeps its place, so also each leaf of a second run, moves no line.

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

--- The leaves of the tree in text order, the indexes of each Block's first and
--- last leaf, and the parent of each Block.
---@param root codestyle.Block
---@return codestyle.Leaf[] leaves
---@return table<codestyle.Block, integer> first_leaf
---@return table<codestyle.Block, integer> last_leaf
---@return table<codestyle.Block, codestyle.Block> parent_of
local function collect(root)
  local leaves, first_leaf, last_leaf, parent_of = {}, {}, {}, {}

  ---@param block codestyle.Block
  ---@param owner? codestyle.Block
  ---@param left? codestyle.Block
  ---@param chain codestyle.Block[]
  local function walk(block, owner, left, chain)
    table.insert(chain, block)
    first_leaf[block] = #leaves + 1
    if #block.children == 0 then
      table.insert(leaves, { block = block, owner = owner, left = left, chain = chain })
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
  return leaves, first_leaf, last_leaf, parent_of
end

--- The display width of text that starts at column 0.
---@param text string
---@param tab_size? integer
---@return integer
local function width(text, tab_size)
  if not tab_size or not text:find('\t') then
    return vim.api.nvim_strwidth(text)
  end
  local col = 0
  for char in text:gmatch('[^\t]*\t?') do
    local tab = char:sub(-1) == '\t'
    col = col + vim.api.nvim_strwidth(tab and char:sub(1, -2) or char)
    if tab then
      col = col + tab_size - col % tab_size
    end
  end
  return col
end

--- The whitespace of a line's indent: tabs as far as whole tab stops go when
--- the Options use tabs, then spaces.
---@param col integer
---@param options codestyle.IndentOptions
---@return string
local function render(col, options)
  if not options.use_tab then
    return (' '):rep(col)
  end
  local tab_size = options.tab_size or 4
  local tabs = math.floor(col / tab_size)
  return ('\t'):rep(tabs) .. (' '):rep(col - tabs * tab_size)
end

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
  local leaves, first_leaf, last_leaf, parent_of = collect(root)

  ---@param leaf codestyle.Leaf
  ---@return integer start_row, integer start_col, integer end_row, integer end_col
  local function range(leaf)
    local block_range = leaf.block.range
    return block_range[1], block_range[2], block_range[3], block_range[4]
  end

  ---@return boolean
  local function touches(start_row, start_col, end_row, end_col)
    return options.read_only.touches({
      start_row = start_row,
      start_col = start_col,
      end_row = end_row,
      end_col = end_col,
      text = '',
    })
  end

  ---@return boolean
  local function in_marker_region(start_row, start_col, end_row, end_col)
    return options.marker_regions.touches({
      start_row = start_row,
      start_col = start_col,
      end_row = end_row,
      end_col = end_col,
      text = '',
    })
  end

  --- The new blanks at the start of an inner line of a leaf that moves by
  --- `shift` columns, and the length of the old ones. Nil when the line keeps
  --- its text.
  ---@param leaf codestyle.Leaf
  ---@param row integer
  ---@param shift integer
  ---@return string? blanks
  ---@return integer? old_length
  local function moved_blanks(leaf, row, shift)
    local _, _, end_row, end_col = range(leaf)
    local line = lines[row + 1]
    if row == end_row then
      line = line:sub(1, end_col)
    end
    local old = line:match('^[ \t]*')
    local blank = old == line
    -- Blanks before the end of the Block with no text are the next leaf's indent.
    if blank and row == end_row or touches(row, 0, row, #old) or in_marker_region(row, 0, row, #old) then
      return nil
    end
    if blank and not options.keep_indents(leaf.block) then
      return '', #old
    end
    local indent = options.indent(leaf.block)
    return render(math.max(width(old, indent.tab_size) + shift, 0), indent), #old
  end

  --- How many columns the inner lines of a leaf move when the leaf goes to `col`.
  ---@param index integer
  ---@param leaf codestyle.Leaf
  ---@param col integer
  ---@param line_feeds integer the new line feeds of the Gap before the leaf
  ---@return integer
  local function shift_of(index, leaf, col, line_feeds)
    local start_row, start_col, end_row = range(leaf)
    if not leaf.block.move_inner_lines or start_row == end_row or col == leaf.old_col then
      return 0
    end
    -- The leaf stays where it is when the edit before it is dropped.
    local gap_row, gap_col = start_row, 0
    if index > 1 and line_feeds == 0 then
      local _
      _, _, gap_row, gap_col = range(leaves[index - 1])
    end
    return in_marker_region(gap_row, gap_col, start_row, start_col) and 0 or col - leaf.old_col
  end

  --- The display column after a leaf that starts at `col` and whose inner
  --- lines move by `shift` columns.
  ---@param leaf codestyle.Leaf
  ---@param col integer
  ---@param shift integer
  ---@return integer
  local function column_after(leaf, col, shift)
    local start_row, start_col, end_row, end_col = range(leaf)
    if start_row == end_row then
      return col + width(lines[start_row + 1]:sub(start_col + 1, end_col))
    end
    local line = lines[end_row + 1]:sub(1, end_col)
    if shift ~= 0 then
      local blanks, old_length = moved_blanks(leaf, end_row, shift)
      line = blanks and blanks .. line:sub(old_length + 1) or line
    end
    return width(line, options.indent(leaf.block).tab_size)
  end

  -- What does not change between passes.
  local first_member = {} ---@type table<codestyle.Wrap, integer>
  local first_aligned = {} ---@type table<codestyle.Alignment, integer>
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
      leaf.old_col = width(lines[start_row + 1]:sub(1, start_col), options.indent(leaf.block).tab_size)
    else
      local previous = leaves[index - 1]
      local _, _, _, prev_end_col = range(previous)
      leaf.old_col = column_after(previous, previous.old_col, 0)
        + width(lines[start_row + 1]:sub(prev_end_col + 1, start_col))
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
      leaf.alignment = leaf.alignment or block.alignment
      if block.alignment then
        first_aligned[block.alignment] = first_aligned[block.alignment] or index
      end
    end
  end

  local wraps = wrap_processor.new(root, leaves)
  local dependent_breaks = {} ---@type table<integer, true> leaves on a new line because their parent has 2 or more lines
  local wrapping = #dependents == 0 -- whether the pass uses the Wraps
  local anchors = {} ---@type table<codestyle.Alignment, integer> columns of backward-shift groups
  local counts_from = {} ---@type table<codestyle.Alignment, codestyle.AlignmentSet> the groups that each backward-shift group counts from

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
    local spaces = width(lines[start_row + 1]:sub(prev_end_col + 1, start_col))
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
    -- The Blocks whose column contains the Indent of a first child, so their
    -- other children count from a Block above (IntelliJ's
    -- `CAN_USE_FIRST_CHILD_INDENT_AS_BLOCK_INDENT`, inverted).
    local indented_first = {} ---@type table<codestyle.Block, true>

    local starts = {} ---@type table<integer, boolean> the leaves that start a line

    ---@param block codestyle.Block
    ---@return boolean
    local function starts_line_at(block)
      return starts[first_leaf[block]]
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
        elseif starts_line_at(sibling) then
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
        if starts[between] then
          return anchor
        end
      end
      return nil
    end

    --- The column of the line that leaf `index` starts: a port of IntelliJ's
    --- `AbstractBlockWrapper.getChildOffset`. It adds the Indent of each Block
    --- that starts a line to the column of the nearest parent that starts an
    --- earlier line. A Block in the middle of a line adds its Indent only when
    --- a sibling before it already used it.
    ---@param index integer
    ---@return integer column
    ---@return integer? source the leaf whose column the line counts from
    local function line_column(index)
      local column = 0
      local block = leaves[index].block
      local parent = parent_of[block]
      while parent do
        local block_starts, parent_starts = starts_line_at(block), starts_line_at(parent)
        if block_starts or (not parent_starts and used_before(parent, block)) then
          column = column + indent_columns(block.indent, options.indent(block))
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
    end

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
      starts[index] = starts_line
      local new_line, new_col, groups = line + line_feeds, col, line_moves_with
      local keep, fixed = false, false
      if starts_line then
        groups = {}
        fixed = leaf.fixed_indent
        if fixed then
          new_col = width(lines[start_row + 1]:sub(1, start_col), options.indent(leaf.block).tab_size)
        else
          local source
          new_col, source = line_column(index)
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
        local target = anchors[alignment] or first_col[alignment]
        if target and not fixed and (starts_line or new_col < target) then
          keep = keep and new_col == target
          new_col = target
        end
      end
      return {
        line_feeds = line_feeds,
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
        if not (anchors[alignment] or first_col[alignment]) then
          first_col[alignment] = place.natural_col
          first_moves_with[alignment] = place.moves_with
        end
        if not place.fixed then
          local group = alignment.backward_shift and { [alignment] = true } or {}
          line_moves_with = vim.tbl_extend('force', line_moves_with, first_moves_with[alignment] or {}, group)
        end
      end

      moves_with[index] = line_moves_with

      for _, block in ipairs(leaf.chain) do
        indented_first[block] = nil -- from a visit before the pass went back
      end
      if starts[index] and not (alignment and first_aligned[alignment] < index) then
        for depth = #leaf.chain, 2, -1 do
          local block, parent = leaf.chain[depth], leaf.chain[depth - 1]
          if indented_first[block] or indent_columns(block.indent, options.indent(block)) ~= 0 then
            indented_first[parent] = true
          end
        end
      end

      col = column_after(leaf, place.col, shift_of(index, leaf, place.col, place.line_feeds))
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
          and place.col + width(lines[start_row + 1]:sub(start_col + 1, end_col)) > options.right_margin(leaf.block)
        local breaks
        breaks, target = wraps.visit(index, starts[index], too_long)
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
        local first, last = places[first_leaf[parent]], last_leaf[parent]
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

  --- Shifts each backward-shift group to its member furthest right, when that is
  --- not the first one. Returns whether a group moved.
  ---@param places codestyle.Place[]
  ---@return boolean
  local function shift_groups(places)
    local shifted = false
    for index, place in ipairs(places) do
      local alignment = leaves[index].alignment
      if alignment and alignment.backward_shift and place.shifts and may_shift(alignment, place.moves_with) then
        counts_from[alignment] = vim.tbl_extend('force', counts_from[alignment] or {}, place.moves_with)
        if place.natural_col > (anchors[alignment] or places[first_aligned[alignment]].natural_col) then
          anchors[alignment] = place.natural_col
          shifted = true
        end
      end
    end
    return shifted
  end

  local places ---@type codestyle.Place[]?
  repeat
    local chops = wraps.chops()
    places = pass()
    local restart = add_dependent_breaks(places)
    if restart or wraps.chops() > chops then
      restart = restart or next(anchors) ~= nil
      anchors, counts_from = {}, {}
    end
    if restart then
      places = nil
    elseif not wrapping then
      wrapping = true
      places = nil
    elseif shift_groups(places) then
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
    local indent = render(place.col, options.indent(leaf.block))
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

    if leaf.block.move_inner_lines and start_row < end_row then
      local shift = shift_of(index, leaf, place.col, place.line_feeds)
      -- An indent of the same width with other tabs changes the inner lines too.
      local starts_line = index == 1 or place.line_feeds > 0 and old > 0
      local rewritten = starts_line
        and not leaf.fixed_indent
        and not in_marker_region(start_row, 0, start_row, start_col)
        and lines[start_row + 1]:sub(1, start_col) ~= indent
      if shift ~= 0 or rewritten then
        for row = start_row + 1, end_row do
          local blanks, old_length = moved_blanks(leaf, row, shift)
          if blanks then
            edit(row, 0, row, old_length, blanks)
          end
        end
      end
    end
  end
  return edits
end

return M
