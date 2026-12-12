-- Presentation cache only. Neither cursor movement nor painting invokes the runtime.
local api = vim.api
local source = require('tessera_review.source')
local viewed = require('tessera_review.viewed')
local M = { button = api.nvim_create_namespace('TesseraReviewCompose'),
  marks = api.nvim_create_namespace('TesseraReviewDrafts') }
local drafts, group, current, pending = {}, nil, nil, nil
local rows = {}
function M.at(buf, line, root)
  if current ~= buf then return {} end
  local ids = {}
  for _, id in ipairs(rows[line] or {}) do
    if drafts[root] and drafts[root][id] then ids[#ids + 1] = id end
  end
  return ids
end
function M.count(root)
  return vim.tbl_count(drafts[root] or {})
end
function M.remove(root, id)
  if drafts[root] then drafts[root][id] = nil end
  M.refresh()
end

local function clear()
  if current and api.nvim_buf_is_valid(current) then
    api.nvim_buf_clear_namespace(current, M.button, 0, -1)
    api.nvim_buf_clear_namespace(current, M.marks, 0, -1)
    viewed.paint(current)
  end
  current, rows = nil, {}
end

local function paint(rebuild)
  local host = require('tessera_review.host').registry()
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  if not host or host.inline_actions ~= 1 or not host.active or not host.active() or vim.bo[buf].modified
    or not require('tessera_review.registration').handle
    or not require('tessera_review.presentation').available()
    or not require('tessera_review.ui_core').available() then clear(); return end
  local context = host.capture_context(win)
  if not context or context.win ~= win then clear(); return end
  local snapshot, _, missing = source.cached(context)
  local file = context.buftype == '' and context.name ~= '' and not context.name:match('^%a[%w+.-]*://')
  if not (snapshot and snapshot.comparison or file and (snapshot or missing == 'cold_file')) then clear(); return end
  if current ~= buf then clear(); current, rebuild = buf, true end
  api.nvim_buf_clear_namespace(buf, M.button, 0, -1)
  local kit = require('tessera_review.presentation').kit
  local runtime = require('tessera_review.runtime')
  local info = vim.fn.getwininfo(win)[1]
  local width = vim.wo[win].wrap and info and info.width - info.textoff or 0
  -- Keep the entire action together on a continuation row. Padding belongs
  -- to virtual text only, never to the file or the captured excerpt.
  local function gap(row, line, label)
    if width < 8 then return '' end
    local pos = vim.fn.screenpos(win, row, #line + 1)
    local left = pos.row == 0 and width - vim.fn.strdisplaywidth(line) % width
      or info.wincol + info.width - pos.col
    return left > 0 and left < vim.fn.strdisplaywidth(label) and string.rep(' ', left) or ''
  end
  local function compose()
    if not vim.fn.mode():match('^[ni]') or (snapshot and snapshot.anchor_error)
      or not (runtime.capabilities.notes or not runtime.probed and runtime.wrapper and runtime.runtime) then return end
    local row = context.cursor[1] - 1
    local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
    local prefix = rows[row + 1] and '' or gap(row + 1, line, ' [+]')
    api.nvim_buf_set_extmark(buf, M.button, row, #line, {
      virt_text = { { prefix .. ' [+]', kit and 'TesseraUIFocus' or 'Special' } }, priority = 150, virt_text_pos = 'inline' })
  end
  if not rebuild then compose(); return end
  viewed.paint(buf, snapshot and snapshot.comparison and host.change_index and host.change_index(win, buf) or nil)
  api.nvim_buf_clear_namespace(buf, M.marks, 0, -1)
  rows = {}
  local root, locate
  if snapshot and snapshot.comparison and source.adapter.locations then
    root, locate = source.adapter.locations(win, buf)
  end
  for worktree, items in pairs(drafts) do
    for _, d in pairs(items) do
      local endpoint = d.revision[d.side == 'old' and 'left' or 'right']
      local row
      if locate and root == worktree then
        row = locate(d.path, d.side, endpoint, d.line_start, d.line_end, d.excerpt)
      elseif file and endpoint and endpoint.source == 'working' and context.name == vim.fs.joinpath(worktree, d.path)
        and d.line_end <= api.nvim_buf_line_count(buf)
        and table.concat(api.nvim_buf_get_lines(buf, d.line_start - 1, d.line_end, false), '\n') == d.excerpt then
        row = d.line_start
      end
      if row then
        rows[row] = rows[row] or {}
        table.insert(rows[row], d.id)
      end
    end
  end
  for row, ids in pairs(rows) do
    local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
    local label = ' ◆ ' .. #ids
    api.nvim_buf_set_extmark(buf, M.marks, row - 1, #line, {
      virt_text = { { gap(row, line, label .. ' [+]') .. label, kit and 'TesseraUIActive' or 'DiagnosticInfo' } },
      priority = 100, virt_text_pos = 'inline' })
  end
  compose()
end

local function queue(rebuild)
  if not group then return end
  if pending then pending.rebuild = pending.rebuild or rebuild; return end
  local request = { rebuild = rebuild }
  pending = request
  vim.schedule(function()
    if pending ~= request then return end
    pending = nil
    paint(request.rebuild)
  end)
end

function M.refresh()
  queue(true)
  require('tessera_review.registration').changed()
end
function M.saved(root, draft, fallback)
  if not root or type(draft) ~= 'table' or not draft.id then return end
  drafts[root] = drafts[root] or {}
  local d = vim.tbl_extend('force', fallback or {}, draft.anchor or {}, draft)
  if d.changed or d.unavailable or d.status == 'sent' then drafts[root][draft.id] = nil
  elseif type(d.path) == 'string' and type(d.revision) == 'table' and type(d.excerpt) == 'string'
    and type(d.line_start) == 'number' and type(d.line_end) == 'number'
    and d.line_start >= 1 and d.line_end >= d.line_start and d.line_start % 1 == 0 and d.line_end % 1 == 0
    and (d.side == 'new' or d.side == 'old') then drafts[root][draft.id] = d end
  queue(true)
end
function M.replace(root, list)
  drafts[root] = {}
  for _, draft in ipairs(list) do M.saved(root, draft) end
  queue(true)
end
function M.setup()
  viewed.setup()
  group = api.nvim_create_augroup('TesseraReviewMarks', { clear = true })
  api.nvim_create_autocmd({ 'BufEnter', 'WinEnter', 'BufWinEnter', 'BufWritePost', 'TextChanged',
    'BufModifiedSet', 'ModeChanged', 'VimResized', 'CursorMoved', 'CursorMovedI' }, {
    group = group, callback = function(ev) queue(not ev.event:match('^CursorMoved')) end })
  queue(true)
end
function M.teardown()
  if group then api.nvim_del_augroup_by_id(group) end
  group, pending, drafts = nil, nil, {}
  clear()
end
return M
