-- The choice of the parser from a spec's list (ADR-0015): one text uses the
-- first installed parser whose tree has no error. When every tree has one, it
-- uses the first installed parser.

local M = {}

--- The installed parsers of the list, in its order.
---@param names string[]
---@return string[]
function M.installed(names)
  local found = {}
  for _, name in ipairs(names) do
    local ok, added = pcall(vim.treesitter.language.add, name)
    if ok and added then
      table.insert(found, name)
    elseif not ok and #found == 0 then
      error(added, 0)
    end
    -- A fallback that does not load must not stop the parsers before it.
  end
  return found
end

--- Parses with each parser in turn, until a tree has no error.
---@param parsers string[] the installed parsers, one or more
---@param parse fun(parser: string): TSNode
---@return TSNode root
---@return string parser the parser of `root`
function M.parse(parsers, parse)
  local first ---@type TSNode?
  for _, parser in ipairs(parsers) do
    local root = parse(parser)
    if not root:has_error() then
      return root, parser
    end
    first = first or root
  end
  return first, --[[@as TSNode]]
    parsers[1]
end

return M
