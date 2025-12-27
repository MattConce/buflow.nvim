local utils = require("buflow.utils")
local ui = require("buflow.ui")

local M = {}

-- Default config
local config = {
  width = 80,
  height = 20,
  border = vim.o.winborder or "single",
  ui_keymaps = {
    open = "<CR>",
    delete = "dd",
    close = "q",
    close_esc = "<Esc>",
    toggle_group = "<Tab>",
  },
  commands = {
    groups = "<leader>bg",
    current = "<leader>bc",
    next = "<leader>bn",
    prev = "<leader>bp",
    make_root = "<leader>br",
  }
}

local Bgroups = {
  roots = {},
  counters = {},
  nodes = {},
  edges = {},
  parent = {},
  rank = {},
  collapsed = {},
  alt_buf = nil,
  cur_buf = nil,
  win_id = nil,
  win_buf = nil,
  line_map = {},
}

local function init_node(self, buf)
  self.parent[buf] = buf
  self.rank[buf] = 0
  self.edges[buf] = {}
end

local function remove_node(self, buf)
  self.parent[buf] = nil
  self.rank[buf] = nil
  self.edges[buf] = nil
end

local function swap_nodes(self, buf1, buf2)
  local tmp = self.parent[buf1]

  if self.parent[buf2] == buf2 then
    self.parent[buf1] = buf1
    table.insert(self.roots, buf1)
    self.counters[buf1] = self.counters[buf2]
  else
    self.parent[buf1] = self.parent[buf2]
  end

  if tmp == buf1 then
    self.parent[buf2] = buf2
    table.insert(self.roots, buf2)
    self.counters[buf2] = self.counters[buf1]
  else
    self.parent[buf2] = tmp
  end

  self.rank[buf1], self.rank[buf2] = self.rank[buf2], self.rank[buf1]
  self.edges[buf1], self.edges[buf2] = self.edges[buf2], self.edges[buf1]
  utils.remove_by_value_from_table(self.edges[buf1], buf1)
  utils.remove_by_value_from_table(self.edges[buf2], buf2)
end

function Bgroups:debug()
  utils.print_table(Bgroups)
end

function Bgroups:update_current_buffer(buf)
  self.cur_buf = buf
end

function Bgroups:add_group(buf)
  if not utils.table_includes(self.roots, buf) then
    table.insert(self.roots, buf)
    self.counters[buf] = 0
    self.collapsed[buf] = false
  end
end

function Bgroups:find(buf)
  if not self.parent[buf] then return nil end
  if buf ~= self.parent[buf] then return self:find(self.parent[buf]) end
  return self.parent[buf]
end

function Bgroups:union(buf1, buf2)
  if self.rank[buf1] > self.rank[buf2] then
    self.parent[buf2] = buf1
    utils.remove_by_value_from_table(self.roots, buf2)
    self.counters[buf2] = nil
    self.collapsed[buf2] = nil
    table.insert(self.edges[buf1], buf2)
  else
    self.parent[buf1] = buf2
    utils.remove_by_value_from_table(self.roots, buf1)
    self.counters[buf1] = nil
    self.collapsed[buf1] = nil
    table.insert(self.edges[buf2], buf1)
    if self.rank[buf1] == self.rank[buf2] then
      self.rank[buf2] = self.rank[buf1] + 1
    end
  end
end

function Bgroups:add_buffer_to_current_group(buf, parent)
  local bparent = parent or self.alt_buf
  local bgroup = self:find(buf)
  local pgroup = self:find(bparent)

  if pgroup == nil then
    init_node(self, buf)
    self:add_group(buf)
    return
  end

  if bgroup == nil then
    init_node(self, buf)
    bgroup = self.parent[buf]
    self:union(bgroup, pgroup)
  end
end

function Bgroups:delete_buffer(buf)
  print("delete this buffer", buf)
  local bparent = self:find(buf)
  if bparent == nil then
    return
  end

  local swap_node = nil
  if buf == bparent then
    local edges = self.edges[buf]
    if #edges > 0 then
      swap_node = edges[1]
      swap_nodes(self, buf, swap_node)
    end
    utils.remove_by_value_from_table(self.roots, buf)
    self.counters[buf] = nil
    self.collapsed[buf] = nil
  end

  for _, bnode in ipairs(self.edges[buf]) do
    self.parent[bnode] = bparent
  end

  utils.remove_by_value_from_table(self.edges[bparent], buf)
  remove_node(self, buf)

  print("delete", bparent, self.cur_buf, swap_node)

  if swap_node == nil and buf == self.cur_buf then
    self:update_current_buffer(bparent)
  else
    self:update_current_buffer(swap_node)
  end
end

function Bgroups:list_group_buffers(buf)
  local bufs = { buf }
  if self.edges[buf] then
    for _, bnode in ipairs(self.edges[buf]) do
      vim.list_extend(bufs, self:list_group_buffers(bnode))
    end
  end
  return bufs
end

function Bgroups:go_to_buffer_in_group(dir)
  local buf = vim.api.nvim_get_current_buf()
  local bgroup = self:find(buf)
  if not bgroup then return end

  local bufs = self:list_group_buffers(bgroup)
  if not bufs or #bufs == 0 then return end

  self.counters[bgroup] = self.counters[bgroup] or 0
  local count = self.counters[bgroup] + dir
  local len = #bufs
  local next_cnt = ((count - 1) % len) + 1

  local target_buf = bufs[next_cnt]
  if vim.api.nvim_buf_is_valid(target_buf) and vim.api.nvim_buf_is_loaded(target_buf) then
    vim.api.nvim_win_set_buf(0, target_buf)
    self.counters[bgroup] = next_cnt
  end
end

function Bgroups:list_current_group_buffers()
  local current_root_buf = self:find(self.cur_buf)
  local main_win = vim.api.nvim_get_current_win()
  if current_root_buf == nil then return end

  local ui_cfg = vim.tbl_deep_extend("force", config, { title = " Buffers " })
  local win, win_buf = ui.create_centered_window(ui_cfg)
  self.win_id = win
  self.win_buf = win_buf

  local function render_buffers()
    if not vim.api.nvim_buf_is_valid(win_buf) then return end
    local bufs = {}
    if vim.api.nvim_buf_is_valid(current_root_buf) then
      bufs = self:list_group_buffers(current_root_buf)
    elseif self.cur_buf and vim.api.nvim_buf_is_valid(self.cur_buf) then
      local new_root = self:find(self.cur_buf)
      if new_root then bufs = self:list_group_buffers(new_root) end
    end

    local lines = ui.build_screen_lines(bufs)
    vim.bo[win_buf].modifiable = true
    vim.api.nvim_buf_set_lines(win_buf, 0, -1, false, lines)
    vim.bo[win_buf].modifiable = false
  end

  render_buffers()

  local keys = config.ui_keymaps
  vim.keymap.set("n", keys.open, function()
    local bufnr = ui.get_buf_from_line()
    if bufnr then
      if vim.api.nvim_win_is_valid(main_win) then
        vim.api.nvim_set_current_win(main_win)
        vim.api.nvim_set_current_buf(bufnr)
      end
      if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
      self.win_buf = nil
      self.win_id = nil
    end
  end, { buffer = win_buf, silent = true })

  vim.keymap.set("n", keys.delete, function()
    local buf_to_delete = ui.get_buf_from_line()
    if buf_to_delete then
      local cursor = vim.api.nvim_win_get_cursor(win)
      local cur_row = cursor[1]
      vim.api.nvim_buf_delete(buf_to_delete, { force = true })
      render_buffers()
      local new_line_count = vim.api.nvim_buf_line_count(win_buf)
      if cur_row > new_line_count then cur_row = new_line_count end
      pcall(vim.api.nvim_win_set_cursor, win, { cur_row, 0 })
    end
  end, { buffer = win_buf, silent = true })

  vim.keymap.set("n", keys.close, function() vim.api.nvim_win_close(win, true) end, { buffer = win_buf })
  vim.keymap.set("n", keys.close_esc, function() vim.api.nvim_win_close(win, true) end, { buffer = win_buf })
end

function Bgroups:list_groups()
  local main_win = vim.api.nvim_get_current_win()

  local ui_cfg = vim.tbl_deep_extend("force", config, { title = " Groups " })
  local win, buf = ui.create_centered_window(ui_cfg)

  self.win_id = win
  self.win_buf = buf

  local function render_groups()
    local lines = {}
    local group_separator = string.rep("─", config.width)
    self.line_map = {}

    for i, root in ipairs(self.roots) do
      local is_folded = self.collapsed[root]
      local icon = is_folded and "▶" or "▼"

      table.insert(lines, string.format(" %s Group %d", icon, i))

      local current_line = #lines
      self.line_map[current_line] = root

      if not is_folded then
        local group_bufs = self:list_group_buffers(root)
        local group_lines = ui.build_screen_lines(group_bufs)
        vim.list_extend(lines, group_lines)
      end

      table.insert(lines, group_separator)
    end

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
  end

  render_groups()

  local keys = config.ui_keymaps
  vim.keymap.set("n", keys.open, function()
    local bufnr = ui.get_buf_from_line()
    if bufnr then
      if vim.api.nvim_win_is_valid(main_win) then
        vim.api.nvim_set_current_win(main_win)
        vim.api.nvim_set_current_buf(bufnr)
      end
      if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
      self.win_buf = nil
      self.win_id = nil
    end
  end, { buffer = buf, silent = true })

  vim.keymap.set("n", keys.toggle_group, function()
    local cursor = vim.api.nvim_win_get_cursor(win)
    local cur_line = cursor[1]

    local root = self.line_map[cur_line]
    if root then
      self.collapsed[root] = not self.collapsed[root]
      render_groups()
      pcall(vim.api.nvim_win_set_cursor, win, { cur_line, 0 })
    end
  end, { buffer = buf, silent = true })

  vim.keymap.set("n", keys.close, function() vim.api.nvim_win_close(win, true) end, { buffer = buf })
  vim.keymap.set("n", keys.close_esc, function() vim.api.nvim_win_close(win, true) end, { buffer = buf })
end

function Bgroups:make_current_buffer_root()
  local buf = vim.api.nvim_get_current_buf()
  local bparent = self.parent[buf]
  utils.remove_by_value_from_table(self.edges[bparent], buf)
  self:add_group(buf)
  self.parent[buf] = buf
end

-- ----------------------------------------------------------------------------
--  Plugin Setup
-- ----------------------------------------------------------------------------

function M.setup(opts)
  opts = opts or {}

  if opts.ui_keymaps then
    config.ui_keymaps = vim.tbl_deep_extend("force", config.ui_keymaps, opts.ui_keymaps)
  end
  if opts.width then config.width = opts.width end
  if opts.height then config.height = opts.height end
  if opts.border then config.border = opts.border end
  if opts.commands then config.commands = opts.commands end

  local grp = vim.api.nvim_create_augroup("Buflow", { clear = true })
  vim.api.nvim_create_autocmd("BufEnter", {
    group = grp,
    callback = function(args)
      if not utils.is_buffer_listed(args.buf) then return end
      local parent = Bgroups.cur_buf
      Bgroups:add_buffer_to_current_group(args.buf, parent)
      Bgroups:update_current_buffer(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd("WinClosed", {
    group = grp,
    callback = function(args)
      if tonumber(args.match) == Bgroups.win_id then
        if Bgroups.win_buf and vim.api.nvim_buf_is_valid(Bgroups.win_buf) then
          vim.api.nvim_buf_delete(Bgroups.win_buf, { force = true })
          Bgroups:delete_buffer(Bgroups.win_buf)
          Bgroups.win_buf = nil
          Bgroups.win_id = nil
        end
      end
    end,
  })

  vim.api.nvim_create_autocmd("BufUnload", {
    group = grp,
    callback = function(args)
      Bgroups:delete_buffer(args.buf)
    end,
  })

  vim.api.nvim_create_user_command("BuflowGroups", function() Bgroups:list_groups() end, {})
  vim.api.nvim_create_user_command("BuflowCurrent", function() Bgroups:list_current_group_buffers() end, {})
  vim.api.nvim_create_user_command("BuflowNext", function() Bgroups:go_to_buffer_in_group(1) end, {})
  vim.api.nvim_create_user_command("BuflowPrev", function() Bgroups:go_to_buffer_in_group(-1) end, {})
  vim.api.nvim_create_user_command("BuflowRoot", function() Bgroups:make_current_buffer_root() end, {})
  -- vim.api.nvim_create_user_command("BuflowDebug", function() Bgroups:debug() end, {})

  if config.commands then
    local map_opts = { silent = true, noremap = true }

    if config.commands.groups then
      vim.keymap.set("n", config.commands.groups, function() Bgroups:list_groups() end,
        vim.tbl_extend("keep", map_opts, { desc = "Buflow: List Groups of Buffers" }))
    end

    if config.commands.current then
      vim.keymap.set("n", config.commands.current, function() Bgroups:list_current_group_buffers() end,
        vim.tbl_extend("keep", map_opts, { desc = "Buflow: Current Group of Buffers" }))
    end

    if config.commands.next then
      vim.keymap.set("n", config.commands.next, function() Bgroups:go_to_buffer_in_group(1) end,
        vim.tbl_extend("keep", map_opts, { desc = "Buflow: Next Buffer in the Group" }))
    end

    if config.commands.prev then
      vim.keymap.set("n", config.commands.prev, function() Bgroups:go_to_buffer_in_group(-1) end,
        vim.tbl_extend("keep", map_opts, { desc = "Buflow: Prev Buffer in the Group" }))
    end

    if config.commands.make_root then
      vim.keymap.set("n", config.commands.make_root, function() Bgroups:make_current_buffer_root() end,
        vim.tbl_extend("keep", map_opts, { desc = "Buflow: The buffer Make Root of new Group" }))
    end
  end

  M.Bgroups = Bgroups
end

return M
