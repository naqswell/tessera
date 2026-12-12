local root = vim.env.TESSERA_GALLERY_HARNESS
local target_contract = vim.env.TESSERA_GALLERY_TARGET_CONTRACT=='1'
local contract = dofile(root .. '/contract.lua')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '-u', root .. '/init.lua' }, { rpc = true })
assert(child > 0)
local timer = vim.uv.new_timer()
timer:start(150000, 0, function() pcall(vim.uv.kill, vim.fn.jobpid(child), 15) end)
local function rpc(method, ...)
  vim.fn.writefile({ method .. ' ' .. (type(select(1, ...)) == 'string' and select(1, ...) or '') },
    vim.env.TESSERA_GALLERY_OUTPUT .. '/progress.txt', 'a')
  return vim.rpcrequest(child, method, ...)
end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function settle() vim.wait(100, function() return false end) end
local function keys(value) rpc('nvim_input', value); settle() end
local function focus_target(id)
  lua('vim.api.nvim_set_current_win(Gallery.win)')
  keys('<F6>')
  local count=lua("return #require('panel_chrome').current().targets")
  for _=1,count+1 do
    if lua([[
      local id=...;local r=require('panel_chrome').current()
      if vim.api.nvim_get_current_win()~=r.chrome then return false end
      local row=vim.api.nvim_win_get_cursor(r.chrome)[1]
      local cell=vim.fn.virtcol('.')
      for _,t in ipairs(r.targets) do
        if t.id==id then return row>=t.top and row<=t.bottom and cell>=t.first and cell<=t.last end
      end;return false
    ]],id) then return true end
    keys('<Tab>')
  end
  return false
end
local function capture(name)
  local data = lua('return Gallery.capture()')
  vim.fn.writefile({ vim.json.encode(data) }, vim.env.TESSERA_GALLERY_OUTPUT .. '/' .. name .. '.json')
  vim.fn.writefile(data.grid, vim.env.TESSERA_GALLERY_OUTPUT .. '/' .. name .. '.txt')
  return data
end
local observations = {}
local ok, err = xpcall(function()
  rpc('nvim_ui_attach', 80, 24, { rgb = true })
  rpc('nvim_input', '<CR>')
  settle()
  vim.fn.writefile(vim.split(lua('return vim.api.nvim_exec2("messages", {output=true}).output'), '\n'),
    vim.env.TESSERA_GALLERY_OUTPUT .. '/startup-messages.txt')
  lua('GalleryErrors.phase="matrix"')
  lua('Gallery.panel()')
  settle()
  if target_contract then
    local presentation = lua([[local p=require('presentation')
      local o=vim.g.tessera_host_options
      return {option=type(o)=='table' and type(o.presentation)=='table'
          and o.presentation.enabled==true,
        enabled=p.enabled(),
        api_version=package.loaded.tessera_nvim_presentation
          and package.loaded.tessera_nvim_presentation.api_version or 0}]])
    observations[#observations + 1] = {
      presentation = presentation,
      selected = vim.env.TESSERA_GALLERY_PRESENTATION and 'explicit kit' or 'not selected' }
    if vim.env.TESSERA_GALLERY_PRESENTATION then
      contract.check('bootstrap/presentation-option',presentation.option,
        'explicit kit must deliver host presentation={enabled=true} to the fixture bootstrap')
      contract.check('bootstrap/presentation-active',presentation.enabled,
        'fixture bootstrap must activate the selected API 1 presentation kit')
      contract.check('bootstrap/presentation-api',presentation.api_version==1,
        'fixture bootstrap must load presentation API 1')
    end
  end
  for _, bg in ipairs({ 'dark', 'light' }) do
    lua('vim.o.background=...; vim.cmd.colorscheme("terminal")', bg)
    for _, case in ipairs({
      { 'desktop', 80, 24 }, { 'mobile', 35, 24 }, { 'mobile', 80, 24 },
      { 'mobile', 120, 24 }, { 'mobile', 160, 24 }, { 'desktop', 35, 24 },
      { 'desktop', 120, 24 }, { 'desktop', 160, 24 },
      { 'mobile', 35, 16 }, { 'mobile', 35, 10 },
    }) do
      rpc('nvim_ui_try_resize', case[2], case[3])
      lua('AgentLayout.set_mode(...)', case[1])
      settle()
      local name = table.concat({ bg, case[1], case[2], case[3] }, '-')
      local data = capture(name)
      if target_contract then contract.geometry(name,data,case[1],case[3]) end
      observations[#observations + 1] = { case = name, reading_rows = data.reading_rows,
        budget = case[3] == 24 and (data.reading_rows >= 10 and 'observed >=10' or 'MISMATCH <10')
          or 'short-height capacity measured; no 10-row claim' }
      if target_contract then
        lua('vim.api.nvim_set_current_win(Gallery.win)')
        keys('gg')
        local details_before=lua('return Gallery.details_calls')
        lua('Gallery.publish_status()'); settle()
        local published=capture(name .. '-status')
        contract.check(name .. '/status/publication-inert',lua('return Gallery.details_calls')==details_before,
          'publication must not invoke the details action')
        contract.check(name .. '/status/publication-keeps-content-focus',
          published.current_window==published.content_window,'publication must not steal reader focus')
        contract.geometry(name .. '/status',published,case[1],case[3])
        keys('G')
        local scrolled=capture(name .. '-status-scrolled')
        contract.check(name .. '/status/reader-scrolled',scrolled.reader_view.topline>published.reader_view.topline,
          'native G must actually scroll the owned reader')
        if case[3]==24 then
          contract.notice(name .. '/status',published,scrolled,'Warning: demo','action:details')
          local details=assert(scrolled.targets['action:details'],'required visible details action missing')
          local cell=details.cells[math.ceil(#details.cells/2)]
          rpc('nvim_input_mouse','left','press','',0,cell.screen_row-1,cell.screen_col-1); settle()
          contract.check(name .. '/status/no-dispatch-on-press',lua('return Gallery.details_calls')==details_before,
            'details must await stationary release')
          rpc('nvim_input_mouse','left','release','',0,cell.screen_row-1,cell.screen_col-1); settle()
          local revealed=capture(name .. '-status-details')
          contract.check(name .. '/status/details-invoked-once',lua('return Gallery.details_calls')==details_before+1,
            'native stationary release must dispatch the real details action exactly once')
          contract.check(name .. '/status/details-revealed',revealed.reader_view.lnum==9
            and revealed.reader_view.topline<=9
            and revealed.reader_view.topline+revealed.reading_rows>9
            and revealed.current_window==revealed.content_window,
            'details must reveal its owned warning context in the real reader')
        end
        local prior=capture(name .. '-status-before-invalid')
        local before_invalid=lua('return Gallery.details_calls')
        lua('Gallery.reject_invalid_status()'); settle()
        local rejected=capture(name .. '-status-after-invalid')
        contract.check(name .. '/status/rejection-preserves-presentation',
          vim.deep_equal(prior.fixed_chrome_lines,rejected.fixed_chrome_lines)
          and vim.deep_equal(prior.hits,rejected.hits),
          'invalid status reference must leave current chrome and target authority unchanged')
        contract.check(name .. '/status/rejection-inert',lua('return Gallery.details_calls')==before_invalid,
          'rejected publication must not dispatch a details callback')
        lua('Gallery.clear_status()'); settle()
        local cleared=capture(name .. '-status-cleared')
        contract.check(name .. '/status/clear',not table.concat(cleared.fixed_chrome_lines,'\n'):find('Warning: demo',1,true),
          'omitting status must remove the fixed summary')
      end
    end
  end
  rpc('nvim_ui_try_resize', 80, 24)
  lua('AgentLayout.set_mode("mobile")')
  settle()
  -- Native input starts in content. Never call an action callback or dispatch.
  local pointer_cells = {}
  for _, position in ipairs({ 'border', 'padding', 'interior' }) do
    local before = lua('return #Gallery.calls')
    local resting = target_contract and capture('pointer-' .. position .. '-resting')
    local focused
    if target_contract then
      local reached=focus_target('action:demo-1')
      contract.check('keyboard/action-reachable/' .. position,reached,'native keyboard must reach enabled action')
      if reached then
        focused=capture('pointer-' .. position .. '-keyboard-focused')
        contract.paint('focused-action/' .. position,resting,focused,'action:demo-1')
      end
      keys('<Esc>')
    end
    local point = lua([[
      local position=...; local r=require('panel_chrome').current()
      vim.api.nvim_set_current_win(r.win)
      for _, t in ipairs(r.targets) do if t.id=='action:demo-1' then
        local row=position=='border' and t.top or math.min(t.top+1,t.bottom)
        local cell=position=='interior' and math.floor((t.first+t.last)/2) or t.first
        vim.cmd.redraw()
        if position=='padding' then
          assert(t.bottom-t.top>=2, 'padding case requires rectangular control')
          local line=vim.api.nvim_buf_get_lines(r.chrome_buf,row-1,row,false)[1]
          local label_start,label_end=line:find(t.label,1,true)
          assert(label_start, 'padding case needs visible full label')
          cell=nil
          for candidate=t.first+1,t.last-1 do
            local byte=vim.fn.virtcol2col(r.chrome,row,candidate)
            local screen=vim.fn.screenpos(r.chrome,row,byte)
            if line:sub(byte,byte)==' ' and (byte<label_start or byte>label_end)
              and vim.fn.screenstring(screen.row,screen.col)==' ' then
              cell=candidate; break
            end
          end
          assert(cell and cell>t.first and cell<t.last, 'no interior blank padding cell')
        end
        local byte=vim.fn.virtcol2col(r.chrome,row,cell)
        local p=vim.fn.screenpos(r.chrome,row,byte)
        return {p.row-1,p.col-1, {cell=cell, row=row, first=t.first,last=t.last,
          glyph=vim.fn.screenstring(p.row,p.col), label=t.label}}
      end end; error('DEMO action target missing')
    ]], position)
    local coordinate = point[1] .. ':' .. point[2]
    assert(not pointer_cells[coordinate], 'pointer cases must use distinct screen cells')
    pointer_cells[coordinate] = true
    rpc('nvim_input_mouse', 'left', 'press', '', 0, point[1], point[2])
    settle(); local pressed = capture('pointer-' .. position .. '-pressed')
    assert(#pressed.calls == before, 'action invoked on press')
    if target_contract then
      contract.paint('pressed/' .. position,resting,pressed,'action:demo-1')
      if focused then contract.paint('pressed-versus-focused/' .. position,focused,pressed,'action:demo-1') end
      contract.selected('pressed/' .. position .. '/selected-module',pressed)
    end
    rpc('nvim_input_mouse', 'left', 'release', '', 0, point[1], point[2])
    settle(); local released = capture('pointer-' .. position .. '-released')
    assert(#released.calls == before + 1, 'stationary release did not invoke exactly once')
    observations[#observations+1] = { pointer_case=position, point=point,
      calls_before=before, calls_pressed=#pressed.calls, calls_released=#released.calls }
  end
  lua('vim.api.nvim_set_current_win(Gallery.win)')
  local unfocused = target_contract and capture('keyboard-unfocused')
  for i, key in ipairs({ '<F6>', '<Tab>', '<S-Tab>', '<Esc>' }) do
    keys(key); local data=capture('keyboard-' .. i)
    if target_contract then
      contract.selected('keyboard/' .. i .. '/selected-module',data)
      if i==4 then
        contract.check('keyboard/return-to-reader',data.current_window==data.content_window,
          'Escape must return to the captured reader')
      end
    end
  end
  if target_contract then
    local reached=focus_target('nav:module')
    contract.check('keyboard/module-reachable',reached,'native F6/Tab must reach the selected module')
    if reached then
      local focused=capture('selected-module-focused')
      contract.paint('selected-plus-keyboard-focus',unfocused,focused,'nav:module')
      contract.selected('focused/selected-module',focused)
    end
    keys('<Esc>')
    local data=capture('disabled-action')
    local disabled=data.targets['action:demo-3']
    contract.check('disabled/action-present',disabled and disabled.bounds.enabled==false,
      'Unavailable must be represented as a disabled real action')
    if disabled then
      local enabled=data.targets['action:demo-1']
      contract.check('disabled/distinct-paint',enabled
        and enabled.cells[math.ceil(#enabled.cells/2)].attr~=disabled.cells[math.ceil(#disabled.cells/2)].attr,
        'disabled control paint must differ from enabled control; visible Unavailable label is also retained')
      lua('vim.api.nvim_set_current_win(Gallery.win)')
      local cell=disabled.cells[math.ceil(#disabled.cells/2)]
      local before=lua('return #Gallery.calls')
      rpc('nvim_input_mouse','left','press','',0,cell.screen_row-1,cell.screen_col-1)
      rpc('nvim_input_mouse','left','release','',0,cell.screen_row-1,cell.screen_col-1)
      settle()
      contract.check('disabled/action-no-invocation',lua('return #Gallery.calls')==before,
        'disabled fixed action must not invoke from content-focus mouse input')
      local reached_disabled=focus_target('action:demo-3')
      if reached_disabled then
        keys('<CR>')
        contract.check('disabled/keyboard-no-invocation',lua('return #Gallery.calls')==before,
          'Enter must not invoke a focused unavailable action')
      end
      keys('<Esc>')
    end
  end
  for _, count in ipairs({ 1, 30 }) do
    lua('Gallery.menu(...)', count); settle()
    capture('menu-' .. count)
    if count == 30 then
      keys('G'); capture('menu-30-last')
      local before = lua('return #Gallery.calls')
      keys('<CR>'); local disabled = capture('menu-30-disabled-result')
      assert(#disabled.calls == before, 'disabled menu entry invoked')
      if target_contract then
        contract.check('menu/disabled-stays-open',lua('return AgentLayout.popup~=nil'),
          'native Enter on unavailable item must not confirm or dismiss')
        local point=lua([[
          local p=assert(AgentLayout.popup)
          local item=assert(p.picker.list:get(p.picker.list.cursor))
          assert(item.menu_index==30 and p.entries[30].enabled==false,
            'native G did not select the real disabled last entry')
          local w=p.picker.list.win.win
          for row,line in ipairs(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w),0,-1,false)) do
            local col=line:find('DEMO Unavailable',1,true)
            if col then local at=vim.fn.screenpos(w,row,col); return {at.row-1,at.col-1} end
          end; error('disabled last entry not rendered')
        ]])
        rpc('nvim_input_mouse','left','press','',0,point[1],point[2])
        rpc('nvim_input_mouse','left','release','',0,point[1],point[2])
        settle()
        contract.check('menu/disabled-mouse-inert',
          lua('return AgentLayout.popup~=nil and #Gallery.calls==...',before),
          'actual Snacks disabled item must remain open and non-invocable')
      end
    end
    lua('if AgentLayout.popup then AgentLayout.popup.picker:close() end')
    settle()
  end
  lua('vim.schedule(Gallery.input)'); settle(); keys('<C-u>DEMO typed 漢字'); capture('native-input')
  keys('<CR>')
  observations[#observations + 1] = { input_value = lua('return Gallery.input_value') }
  observations[#observations + 1] = lua('return Gallery.review()')
  settle(); capture('review-adapter')
  lua('if Gallery.review_reader then Gallery.review_reader:close() end')
  observations[#observations + 1] = lua('return Gallery.files()')
  settle(); capture('files-adapter')
  lua('Gallery.handle:detach(); Gallery.handle=nil')
  lua('GalleryErrors.phase="empty-menu"')
  for _, case in ipairs({ {24,3}, {7,2}, {6,1} }) do
    rpc('nvim_ui_try_resize', 80, case[1]); settle()
    lua('AgentLayout.set_mode("mobile")'); settle()
    lua('Gallery.menu(0)'); settle()
    local point = lua([[
      local expected=...; local p=assert(AgentLayout.popup)
      assert(p.card_height==expected, ('unexpected empty card height: expected %d, got %d at %d lines')
        :format(expected,p.card_height,vim.o.lines))
      for i=1,expected do
        local item=assert(p.picker.list:get(i))
        assert(item.empty and item.text=='No actions available' and not item.menu_index)
      end
      assert(not p.picker.list:get(expected+1), 'empty placeholder exceeds card height')
      local w=p.picker.list.win.win
      vim.cmd.redraw()
      for row,line in ipairs(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w),0,-1,false)) do
        local col=line:find('No actions available',1,true)
        if col then local at=vim.fn.screenpos(w,row,col); return {at.row-1,at.col-1} end
      end
      error('empty placeholder text not rendered')
    ]], case[2])
    local before = lua('return #Gallery.calls')
    rpc('nvim_input_mouse', 'left', 'press', '', 0, point[1], point[2])
    rpc('nvim_input_mouse', 'left', 'release', '', 0, point[1], point[2])
    settle(); keys('<CR>')
    assert(lua('return AgentLayout.popup~=nil and #Gallery.calls==...', before),
      'empty placeholder invoked or dismissed')
    capture('menu-0-card-' .. case[2])
    observations[#observations+1] = { empty_menu='rendered inert No actions available',
      card_height=case[2], viewport_height=case[1], calls_before=before,
      calls_after=lua('return #Gallery.calls') }
    lua('AgentLayout.popup.picker:close()'); settle()
  end
  rpc('nvim_ui_try_resize', 80, 24); settle()
  lua([[if Gallery.files_tab and vim.api.nvim_tabpage_is_valid(Gallery.files_tab) then
    vim.api.nvim_set_current_tabpage(Gallery.files_tab); vim.cmd('tabclose!') end
    if vim.api.nvim_tabpage_is_valid(Gallery.files_origin) then
      vim.api.nvim_set_current_tabpage(Gallery.files_origin) end]])
  observations[#observations + 1] = {
    gaps = { 'Physical-client focus/pressed inspection remains separate from native-grid assertions',
      'ASCII/icons-off capability not negotiated',
      'Standalone Jira/Review parity not certified', 'Unknown terminal RGB prevents contrast measurement',
      'Wheel/drag/stale-choice/tab/teardown coverage remains with host interaction suite' },
  }
  settle()
  lua('GalleryErrors.flush()')
  vim.fn.writefile(vim.split(lua('return vim.api.nvim_exec2("messages", {output=true}).output'), '\n'),
    vim.env.TESSERA_GALLERY_OUTPUT .. '/final-messages.txt')
end, debug.traceback)
local synchronous_failure = not ok
timer:stop(); timer:close()
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobwait({ child }, 1000)
vim.fn.jobstop(child)
local error_path = vim.env.TESSERA_GALLERY_OUTPUT .. '/ui-errors.json'
local ui_errors = vim.fn.filereadable(error_path) == 1
  and vim.json.decode(table.concat(vim.fn.readfile(error_path), '\n'))
  or { { classification = 'unexpected-error', source = 'harness', text = 'UI error journal missing' } }
local unexpected = 0
for _, event in ipairs(ui_errors) do
  if event.classification == 'unexpected-error' then unexpected = unexpected + 1 end
end
if unexpected > 0 then ok = false; err = (err or '') .. '\nUnexpected native UI errors: ' .. unexpected end
local contract_report
if target_contract then
  contract_report=contract.finish()
  contract_report.observations_completed=ok
  contract_report.passed=contract_report.passed and ok
  vim.fn.writefile({vim.json.encode(contract_report)},vim.env.TESSERA_GALLERY_OUTPUT .. '/contract.json')
  if not contract_report.passed then
    ok=false
    err=(err or '') .. ('\nTarget contract: %d failures, %d unbound requirements')
      :format(contract_report.failed,contract_report.unbound)
  end
end
vim.fn.writefile({ vim.json.encode({ observations = observations, completed = ok,
  target_contract = target_contract,
  contract_failures = contract_report and contract_report.failed or nil,
  unbound_contracts = contract_report and contract_report.unbound or nil,
  known_baseline_exceptions = 0,
  unexpected_failures = unexpected + (synchronous_failure and 1 or 0),
  unexpected_ui_errors = unexpected, ui_errors = ui_errors, error = not ok and err or nil }) },
  vim.env.TESSERA_GALLERY_OUTPUT .. '/summary.json')
if not ok then error(err) end
print('Gallery observations written; expected mismatches/skips are not runtime acceptance.')
