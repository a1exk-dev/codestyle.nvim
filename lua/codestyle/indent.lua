-- Indent constructors for Blocks (ADR-0002, ADR-0007), a port of IntelliJ's
-- `Indent`. An Indent is relative to the parent Block, and the engine applies
-- it when the Block starts a line. The line then starts at the column of the
-- nearest parent Block that starts its own line, plus the Indents of the
-- Blocks below that parent that also start a line. A Block in the middle of a
-- line adds its Indent for the lines inside it only when a sibling before it
-- starts a line and its parent does not. The lines inside an aligned Block
-- count from the column of the alignment (IntelliJ's `getChildOffset`).

---@alias codestyle.IndentKind 'none'|'normal'|'continuation'

---@class codestyle.Indent
---@field kind codestyle.IndentKind

--- The sizes that the Indent kinds stand for, from a language's Options.
---@class codestyle.IndentOptions
---@field size integer the columns of a `normal` Indent
---@field continuation integer the columns of a `continuation` Indent
---@field use_tab? boolean write a line's indent with tabs, as far as whole tab stops go; default false
---@field tab_size? integer the columns of a tab; default 4

local M = {}

--- No indent: the Block adds no columns.
---@return codestyle.Indent
function M.none()
  return { kind = 'none' }
end

--- One indent level, `IndentOptions.size` columns.
---@return codestyle.Indent
function M.normal()
  return { kind = 'normal' }
end

--- The indent of a line that continues a statement or expression,
--- `IndentOptions.continuation` columns.
---@return codestyle.Indent
function M.continuation()
  return { kind = 'continuation' }
end

return M
