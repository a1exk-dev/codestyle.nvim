-- Display columns: how wide a text is, and the blanks that reach a column.

local M = {}

--- The display width of text that starts at column 0.
---@param text string
---@param tab_size? integer
---@return integer
function M.width(text, tab_size)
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
function M.render(col, options)
  if not options.use_tab then
    return (' '):rep(col)
  end
  local tab_size = options.tab_size or 4
  local tabs = math.floor(col / tab_size)
  return ('\t'):rep(tabs) .. (' '):rep(col - tabs * tab_size)
end

return M
