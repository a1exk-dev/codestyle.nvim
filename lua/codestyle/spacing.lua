-- Spacing constructors for the `spacing` rule of Language Plugins (ADR-0007),
-- a port of IntelliJ's `Spacing.createSpacing`.

--- What the Gap between two adjacent Blocks may hold. When the Gap gets line
--- feeds, the spaces do not count: the line starts at the Block's indent.
---@class codestyle.Spacing
---@field min_spaces integer
---@field max_spaces integer
---@field min_line_feeds integer the line feeds the Gap gets at least
---@field keep_line_breaks boolean false joins the lines, down to `min_line_feeds`, but not blank lines that `keep_blank_lines` keeps
---@field keep_blank_lines? integer the most blank lines that the Gap keeps; nil keeps all, or none when `keep_line_breaks` is false
---@field depends_on_parent? boolean true gives the Gap at least one line feed when its parent Block is on 2 or more lines in the output

local M = {}

---@param min_spaces integer
---@param max_spaces integer the greater of the two counts is used
---@param min_line_feeds integer
---@param keep_line_breaks boolean
---@param keep_blank_lines? integer nil keeps all blank lines, or none when `keep_line_breaks` is false
---@param depends_on_parent? boolean a line break when the parent Block is on 2 or more lines (upstream's `createDependentLFSpacing`)
---@return codestyle.Spacing
function M.create(min_spaces, max_spaces, min_line_feeds, keep_line_breaks, keep_blank_lines, depends_on_parent)
  return {
    min_spaces = min_spaces,
    max_spaces = math.max(min_spaces, max_spaces),
    min_line_feeds = min_line_feeds,
    keep_line_breaks = keep_line_breaks,
    keep_blank_lines = keep_blank_lines,
    depends_on_parent = depends_on_parent,
  }
end

--- Exactly `count` spaces on one line; line breaks and blank lines are kept.
---@param count integer
---@return codestyle.Spacing
function M.spaces(count)
  return M.create(count, count, 0, true)
end

return M
