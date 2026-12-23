-- The choice of the parser from a spec's list (ADR-0015): one text uses the
-- first installed parser whose tree has no error. When every tree has one, it
-- uses the first installed parser.

local M = {}

--- The installed parsers of the list, in its order. A fallback that does not
--- load counts as not installed. The first parser of the list raises its error.
---@param names string[]
---@return string[]
function M.installed(names)
  local found = {}
  for index, name in ipairs(names) do
    local ok, added = pcall(vim.treesitter.language.add, name)
    if ok and added then
      table.insert(found, name)
    elseif not ok and index == 1 then
      error(added, 0)
    end
  end
  return found
end

--- What `codestyle.testing` reports when no parser of a list is installed.
---@param language string
---@param names string[]
---@return string
function M.none_installed(language, names)
  return ('no parser of "%s" is installed: %s'):format(language, table.concat(names, ', '))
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
