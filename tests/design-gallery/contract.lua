-- Assertions over actual native observations; no renderer or proposed kit API.
local M = { results = {} }
function M.check(id, condition, detail)
  M.results[#M.results+1] = { id=id, status=condition and 'PASS' or 'FAIL', detail=detail }
end
function M.unbound(id, detail)
  M.results[#M.results+1] = { id=id, status='UNBOUND', detail=detail }
end
function M.geometry(name, data, mode, height)
  local targets = data.targets or {}
  local in_bounds, nonoverlap, mapped, count = true, true, true, 0
  local occupied = {}
  for _, target in pairs(targets) do
    count = count+1
    local b = target.bounds
    in_bounds = in_bounds and b.first>=1 and b.last<=data.chrome_width
      and b.top>=1 and b.bottom<=data.chrome_rows and b.first<=b.last and b.top<=b.bottom
    for _, cell in ipairs(target.cells) do
      in_bounds = in_bounds and cell.screen_row>=1 and cell.screen_row<=data.lines
        and cell.screen_col>=1 and cell.screen_col<=data.columns
      local key = cell.row .. ':' .. cell.cell
      nonoverlap = nonoverlap and not occupied[key]
      occupied[key] = true
      mapped = mapped and cell.byte_boundary and cell.cell>=cell.mapped_cell_start
        and cell.cell<=cell.mapped_cell_end
    end
    local expected = mode=='desktop' and 1 or (height>=24 and 3 or nil)
    if expected then M.check(name .. '/density/' .. b.id, b.bottom-b.top+1==expected,
      ('explicit %s target height must be %d'):format(mode,expected)) end
  end
  M.check(name .. '/targets-present', count>0, 'real host target geometry required')
  M.check(name .. '/full-bounds', in_bounds, 'all target border/padding cells must fit')
  M.check(name .. '/nonoverlap', nonoverlap, 'target rectangles must not overlap')
  for _, span in ipairs(data.byte_spans or {}) do mapped = mapped and span.valid_utf8_boundaries end
  M.check(name .. '/cell-byte-mapping', mapped and count>0,
    'every cell maps into its UTF-8 character display range; extmark endpoints are byte boundaries')
  if height==24 then M.check(name .. '/reading-budget', data.reading_rows>=10, 'actual reader must retain >=10 rows') end
end
function M.paint(id, before, after, target_id)
  local a,b = before.targets[target_id], after.targets[target_id]
  local distinct, full = false, a and b and #a.cells==#b.cells
  if full then
    for i,cell in ipairs(a.cells) do
      local other = b.cells[i]
      local changed = cell.attr~=other.attr
      distinct = distinct or changed
      full = full and changed and cell.row==other.row and cell.cell==other.cell
    end
  end
  M.check(id .. '/distinct', distinct, 'native paint must differ, not just cursor/window focus')
  M.check(id .. '/full-target', full, 'additive state attributes must paint every target cell without moving geometry')
end
function M.selected(id, data)
  local module = data.targets['nav:module']
  M.check(id, module and module.bounds.selected==true, 'selected module must persist independently of focus/press')
end
function M.notice(id, before, after, label, details_action_id)
  local function visible(data)
    return table.concat(data.fixed_chrome_grid or {}, '\n'):find(label,1,true)~=nil
  end
  M.check(id .. '/persistent', visible(before) and visible(after),
    'published status summary must remain in fixed chrome after reader scroll')
  local target=(after.targets or {})[details_action_id]
  M.check(id .. '/discoverable',target and target.bounds.enabled and #target.cells>0,
    'the fixture-bound details action must remain enabled and visibly reachable')
end
function M.finish()
  local failed, unbound = 0,0
  for _, result in ipairs(M.results) do
    if result.status=='FAIL' then failed=failed+1 end
    if result.status=='UNBOUND' then unbound=unbound+1 end
  end
  return { results=M.results, failed=failed, unbound=unbound,
    passed=failed==0 and unbound==0, scope='host pilot target contract; not full design-system acceptance' }
end
return M
