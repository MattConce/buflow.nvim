M = {}

function M.print_table(t, indent)
  indent = indent or ""
  for k, v in pairs(t) do
    if type(v) == "table" then
      print(indent .. tostring(k) .. ": {")
      if v ~= nil then
        M.print_table(v, indent .. "  ")
      end
      print(indent .. "}")
    else
      print(indent .. tostring(k) .. ": " .. tostring(v))
    end
  end
end

function M.table_includes(list, value)
  for i = #list, 1, -1 do
    if list[i] == value then
      return true
    end
  end
  return false
end

function M.remove_by_value_from_table(list, value)
  for i = #list, 1, -1 do
    if list[i] == value then
      table.remove(list, i)
    end
  end
end

function M.build_buffer_lines(bufs)
  local lines = {}
  for _, buf in ipairs(bufs) do
    local buf_name = vim.api.nvim_buf_get_name(buf)
    if buf_name == "" then buf_name = "No Name" end
    lines[#lines + 1] = string.format(" %d - [%s]", buf, buf_name)
  end
  return lines
end

function M.get_all_ls_buffers()
  local loaded_buffers = {}
  local all = vim.api.nvim_list_bufs()
  for _, buf in ipairs(all) do
    if vim.api.nvim_buf_get_name(buf) ~= "" or vim.api.nvim_buf_is_loaded(buf) then
      table.insert(loaded_buffers, buf)
    end
  end
  return loaded_buffers
end

function M.is_buffer_listed(buf)
  if not vim.bo[buf].buflisted then return false end

  if vim.bo[buf].buftype == "terminal" then return true end

  local buf_name = vim.api.nvim_buf_get_name(buf)

  if buf_name:match("^[a-zA-Z0-9_]+://") then return false end

  return true
end

return M
