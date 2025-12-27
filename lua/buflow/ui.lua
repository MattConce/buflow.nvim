local M = {}

local has_devicons, devicons = pcall(require, "nvim-web-devicons")

function M.build_screen_lines(bufs)
  local rows = {}
  local widths = {
    id = 0,
    icon = 0,
    name = 0,
    lnum = 0
  }

  for _, buf in ipairs(bufs) do
    if vim.api.nvim_buf_is_valid(buf) then
      local s_id = tostring(buf)
      widths.id = math.max(widths.id, #s_id)

      local name = vim.api.nvim_buf_get_name(buf)
      name = name == "" and "[No Name]" or vim.fn.fnamemodify(name, ":.")
      widths.name = math.max(widths.name, #name)

      local s_icon = ""
      if has_devicons then
        local ext = vim.fn.fnamemodify(name, ":e")
        s_icon, _ = devicons.get_icon(name, ext, { default = true })
        s_icon = (s_icon or "") .. " "
      end
      widths.icon = math.max(widths.icon, #s_icon)

      local mark = vim.api.nvim_buf_get_mark(buf, '"')
      local lnum = mark[1]
      if lnum == 0 then lnum = 1 end
      local s_lnum = tostring(lnum)
      widths.lnum = math.max(widths.lnum, #s_lnum)

      local is_modified = vim.bo[buf].modified
      local s_flag = is_modified and "[+]" or ""

      table.insert(rows, {
        id = s_id,
        icon = s_icon,
        name = name,
        lnum = s_lnum,
        flag = s_flag
      })
    end
  end

  local lines = {}
  for _, row in ipairs(rows) do
    local pad_id = string.rep(" ", widths.id - #row.id)
    local pad_icon = string.rep(" ", widths.icon - #row.icon)
    local pad_name = string.rep(" ", widths.name - #row.name)
    local pad_lnum = string.rep(" ", widths.lnum - #row.lnum)

    local line = string.format(
      "%s%s │ %s%s%s%s %s line %s%s",
      row.id,
      pad_id,
      row.icon,
      pad_icon,
      row.name,
      pad_name,
      row.flag,
      pad_lnum,
      row.lnum
    )
    table.insert(lines, line)
  end

  return lines
end

function M.get_buf_from_line()
  local line = vim.api.nvim_get_current_line()
  local bufnr_str = string.match(line, "(%d+)%s*│")

  if bufnr_str then
    return tonumber(bufnr_str)
  end
  return nil
end

function M.create_centered_window(config)
  local screen_width = vim.o.columns
  local screen_height = vim.o.lines
  local col = math.floor(screen_width - config.width) / 2
  local row = math.floor(screen_height - config.height) / 2

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false

  local opts = {
    relative = "editor",
    width = config.width,
    height = config.height,
    col = col,
    row = row,
    style = "minimal",
    border = config.border,
  }

  if config.title then
    opts.title = config.title
    opts.title_pos = "center"
  end

  local win = vim.api.nvim_open_win(buf, true, opts)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].cursorline = true
  vim.wo[win].wrap = false
  vim.wo[win].spell = false
  vim.wo[win].winfixbuf = true

  return win, buf
end

return M
