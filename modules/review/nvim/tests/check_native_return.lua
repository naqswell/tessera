-- Actual Files -> visible Last Turn -> Refresh input regression, no direct
-- registry dispatch, reader invocation or open shortcut for retained return.
local api = vim.api
local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
local options = {
  review = vim.fs.dirname(dir),
  core = assert(vim.env.TESSERA_TEST_UI_CORE),
  host = assert(vim.env.TESSERA_TEST_HOST_NVIM),
  pack = assert(vim.env.TESSERA_TEST_NATIVE_PACK),
}
local sandbox = vim.fn.tempname()
vim.fn.mkdir(sandbox, 'p')
sandbox = assert(vim.uv.fs_realpath(sandbox))
local function run(width, comments)
  options.comments = comments
  options.project = sandbox .. '/project-' .. width
  vim.fn.mkdir(options.project, 'p')
  assert(vim.system({ 'git', '-C', options.project, 'init', '-q' }):wait().code == 0)
  local lines = {}
  for i = 1, 100 do lines[i] = 'Source line ' .. i end
  vim.fn.writefile(lines, options.project .. '/source.txt')
  if comments then
    assert(vim.system({ 'git', '-C', options.project, 'add', 'source.txt' }):wait().code == 0)
    lines[2] = 'Changed line'
    vim.fn.writefile(lines, options.project .. '/source.txt')
  end
  for _, key in ipairs({ 'home', 'config', 'data/nvim', 'state', 'cache' }) do vim.fn.mkdir(sandbox .. '/' .. key, 'p') end
  local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-u', 'NONE', '-i', 'NONE', '-n' }, {
    rpc = true, cwd = options.project, env = { HOME = sandbox .. '/home', XDG_CONFIG_HOME = sandbox .. '/config',
      XDG_DATA_HOME = sandbox .. '/data', XDG_STATE_HOME = sandbox .. '/state', XDG_CACHE_HOME = sandbox .. '/cache',
      TESSERA_TEST_UI_CORE = options.core, TESSERA_NVIM_REVIEW = 'none', NVIM_UI = 'mobile' },
  })
  local timer = vim.uv.new_timer()
  local child_pid = vim.fn.jobpid(child)
  timer:start(45000, 0, function() vim.uv.kill(child_pid, 15) end)
  local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
  local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
  local function settle() vim.wait(70, function() return false end) end
  local function wait(code)
    assert(vim.wait(4000, function() return lua(code) == true end, 20), code)
  end
  local function position(target)
    return lua([[
      local target=...
      vim.cmd.redraw()
      local pos=vim.fn.screenpos(target[1],target[2],vim.fn.virtcol2col(target[1],target[2],target[3]))
      assert(pos.row>0 and pos.col>0)
      return {pos.row-1,pos.col-1}
    ]], target)
  end
  local function click_at(p)
    rpc('nvim_input_mouse', 'left', 'press', '', 0, p[1], p[2]); settle()
    rpc('nvim_input_mouse', 'left', 'release', '', 0, p[1], p[2]); settle()
  end
  local function click(target) click_at(position(target)) end
  local function menu_target(label)
    return lua([[
      local label=...
      local p=assert(AgentLayout.popup)
      for i,item in ipairs(p.entries) do if item.label==label then
        local index=(i-1)*p.card_height+math.min(2,p.card_height)
        p.picker.list:view(index,index);vim.cmd.redraw()
        return {p.picker.list.win.win,p.picker.list:idx2row(index),3}
      end end
      error('missing visible entry '..label)
    ]], label)
  end
  local function menu(label) click(menu_target(label)) end
  local function control(id)
    click(lua([[
      local id=...;local buf=vim.b[r.buf].tessera_panel_chrome
      local win=vim.fn.bufwinid(buf);assert(win>0)
      for _,c in ipairs(vim.b[buf].tessera_panel_controls) do if c.id==id then
        return {win,math.floor((c.top+c.bottom)/2),c.first+1}
      end end
      error('missing control '..id)
    ]], id))
  end
  local function general()
    click(lua([[
      local s=assert(AgentLayout.state())
      for _,c in ipairs(s.controls or {}) do if c.label=='More' then return {s.toolbar,2,c.first} end end
      for _,c in ipairs(s.tab_controls or {}) do if c.menu then return {s.tabs,2,c.first} end end
      if s.more_first then return {s.status,s.status_height,s.more_first} end
      error('More unavailable')
    ]]))
    wait('return AgentLayout.popup~=nil')
    if lua('return AgentLayout.popup.section=="general"') then return end
    click(lua([[
      local p=AgentLayout.popup
      for _,c in ipairs(p.controls) do if c.key=='section_general' then
        return {p.header_win,(c.row or 1)+1,c.first}
      end end
      error('General unavailable')
    ]]))
  end
  local ok, err = xpcall(function()
    rpc('nvim_ui_attach', width, 24, { rgb = true })
    lua('local path,options=...;dofile(path)(options)', dir .. '/native_return_fixture.lua', options)
    if comments then
      settle()
      local function tool(key)
        click(lua([[
          local s=AgentLayout.state()
          for _,c in ipairs(s.controls) do if c.key==... then return {s.toolbar,2,c.first+1} end end
          error(vim.inspect(s.toolbar_lines))
        ]], key))
      end
      lua('project_root=vim.fn.getcwd();notes=require("tessera_review.review_notes");assert(return_stats().requests==0)')
      click(lua('return {AgentLayout.state().win,2,2}'))
      wait([[marks=require('tessera_review.note_marks')
        return #vim.api.nvim_buf_get_extmarks(0,marks.button,{1,0},{1,-1},{})==1]])
      local function plus_position()
        return lua([[vim.cmd.redraw()
          local s=AgentLayout.state()
          local p=vim.fn.screenpos(s.win,vim.api.nvim_win_get_cursor(s.win)[1],1)
          for col=p.col,p.col+vim.api.nvim_win_get_width(s.win)-2 do
            if vim.fn.screenstring(p.row,col)=='[' and vim.fn.screenstring(p.row,col+1)=='+' then
              return {p.row-1,col}
            end
          end
          error('Missing visible [+]')]])
      end
      local plus=plus_position()
      for _,phase in ipairs({'press','drag','release'}) do
        rpc('nvim_input_mouse','left',phase,'',0,plus[1],plus[2]+(phase=='drag' and 1 or 0))
      end
      settle()
      lua('assert(not notes.form and return_stats().requests==0)')
      click_at(plus)
      wait('r=notes.form;return r~=nil and vim.fn.mode()=="i"')
      lua('assert(r.context.line_start==2 and r.context.excerpt=="Changed line")')
      rpc('nvim_input','Please check')
      wait('return vim.api.nvim_get_current_line()=="Please check"')
      control('action:save')
      wait('return not notes.form and AgentLayout.state()~=nil')
      wait('return #vim.api.nvim_buf_get_extmarks(0,marks.marks,{1,0},{1,-1},{})==1')
      wait([[local s=AgentLayout.state()
        return s.header_entry=='review:notes' and (s.tabs_lines[2]:find('◆ 1',1,true) or
          s.tabs_lines[2]:find('Drafts (1)',1,true))~=nil]])
      local function marker()
        click_at(lua([[vim.cmd.redraw()
          local s=AgentLayout.state()
          local p=vim.fn.screenpos(s.win,2,1)
          for col=p.col,p.col+vim.api.nvim_win_get_width(s.win)-1 do
            if vim.fn.screenstring(p.row,col)=='◆' then return {p.row-1,col-1} end
          end
          error('Missing comment count')]]))
      end
      local function action(label)
        click(lua([[local d=assert(require("mobile_dialog").current)
          for _,c in ipairs(d.targets) do if c.label==... or c.delta==... then
            return {d.buttons,math.floor((c.top+c.bottom)/2),c.first+1} end end
          error('missing line action')]],label))
      end
      click(lua('return {AgentLayout.state().win,3,2}'))
      marker()
      wait([[local d=require('mobile_dialog').current
        return d and d.targets and vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(d.win),0,1,false)[1]=='Please check']])
      rpc('nvim_ui_try_resize',width,12)
      wait([[local d=require('mobile_dialog').current
        return d and vim.api.nvim_win_get_position(d.buttons)[1]+vim.api.nvim_win_get_height(d.buttons)<=10]])
      action('Edit')
      wait('r=notes.form;return r and r.draft.id=="1" and vim.fn.mode()=="i"')
      rpc('nvim_input','Edited: ')
      wait('return vim.api.nvim_get_current_line()=="Edited: Please check"')
      control('action:save')
      wait('return not notes.form and AgentLayout.state()~=nil')
      rpc('nvim_ui_try_resize',width,24)
      settle()
      marker()
      wait('return require("mobile_dialog").current~=nil')
      action('Reply')
      wait('r=notes.form;return r and r.reply=="Edited: Please check" and vim.fn.mode()=="i"')
      rpc('nvim_input','Reply text<CR>More detail<CR>Last line')
      wait('return vim.api.nvim_get_current_line()=="Last line"')
      control('action:save')
      wait('return not notes.form and marks.count(project_root)==2')
      wait([[local line=AgentLayout.state().tabs_lines[2]
        return (line:find('◆ 2',1,true) or line:find('Drafts (2)',1,true))~=nil]])
      marker()
      wait('return AgentLayout.popup and AgentLayout.popup.title=="Line comments"')
      click(lua([[local p=AgentLayout.popup;return {p.picker.list.win.win,p.card_height+2,4}]]))
      wait([[local d=require('mobile_dialog').current
        return d and d.targets and vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(d.win),0,-1,false)[3]=='Reply text']])
      if width == 35 then
        rpc('nvim_ui_try_resize',20,12)
        wait('local d=require("mobile_dialog").current;return d and d.pages>1')
        action(1)
        wait('return require("mobile_dialog").current.page==2')
        action(-1)
        wait('return require("mobile_dialog").current.page==1')
        rpc('nvim_ui_try_resize',width,24)
        wait('return require("mobile_dialog").current.pages==1')
      end
      action('Delete')
      wait('local d=require("mobile_dialog").current;return d and not d.targets')
      click(lua('return {require("mobile_dialog").current.buttons,2,2}'))
      wait('local d=require("mobile_dialog").current;return d and d.targets~=nil')
      action('Delete')
      wait('local d=require("mobile_dialog").current;return d and not d.targets')
      click(lua('local d=require("mobile_dialog").current;return {d.buttons,2,d.submit+1}'))
      wait('return marks.count(project_root)==1')
      lua('assert(return_stats().requests==9)')
      local other = options.project .. '/a file.txt'
      vim.fn.writefile(lines, other)
      assert(vim.system({ 'git', '-C', options.project, 'add', 'a file.txt' }):wait().code == 0)
      lines[2], lines[21] = 'Other one', 'Other two'
      vim.fn.writefile(lines, other)
      tool('diff')
      wait([[local s=AgentLayout.state();return s.changes and not s.changes.index
        and #vim.api.nvim_buf_get_extmarks(s.patch,marks.marks,{4,0},{4,-1},{})==1]])
      local function back()
        click(lua('local s=AgentLayout.state();return {s.tabs,2,vim.o.columns-2}'))
      end
      lua([[local s=AgentLayout.state()
        assert(vim.api.nvim_buf_get_lines(s.patch,0,1,false)[1]==' All ▾  2 files   +3  −3')
        assert(#vim.api.nvim_buf_get_extmarks(s.patch,marks.button,0,-1,{})==0)
        for _,c in ipairs(s.controls) do if c.key=='review:last-turn' then return end end
        error(vim.inspect(s.toolbar_lines))]])
      local function filter(label)
        click(lua('return {AgentLayout.state().win,1,3}'))
        wait('return AgentLayout.popup~=nil')
        menu(label)
        wait('return not AgentLayout.popup')
      end
      filter('With comments')
      wait('return vim.api.nvim_buf_line_count(0)==3 and vim.api.nvim_get_current_line():find("source.txt")~=nil')
      filter('Without comments')
      wait('return vim.api.nvim_buf_line_count(0)==3 and vim.api.nvim_get_current_line():find("a file.txt")~=nil')
      filter('All files')
      wait('return vim.api.nvim_buf_line_count(0)==5')
      local first=position(lua('return {AgentLayout.state().win,2,3}'))
      for _,phase in ipairs({'press','drag','release'}) do
        rpc('nvim_input_mouse','left',phase,'',0,first[1],first[2])
      end
      settle()
      lua('assert(not AgentLayout.state().changes.index)')
      click_at(first)
      wait('return AgentLayout.state().changes.index==1 and vim.api.nvim_get_current_line()=="-Changed line"')
      click(lua([[local s=AgentLayout.state()
        for _,c in ipairs(s.tab_controls) do if c.map_tick then return {s.tabs,2,c.first+1} end end]]))
      wait('return AgentLayout.popup and AgentLayout.popup.entries[2].description=="Other two"')
      menu('2 · L21  +1 −1')
      wait('return vim.api.nvim_get_current_line()=="-Source line 21"')
      tool('prev_change')
      wait('return vim.api.nvim_get_current_line()=="-Changed line"')
      tool('next_change')
      wait('return vim.api.nvim_get_current_line()=="-Source line 21"')
      lua([[local adapter=require('comparison_source').adapter()
        local row=vim.api.nvim_win_get_cursor(0)[1]
        local a=assert(adapter.anchor(assert(adapter.snapshot()),{row,row}))
        assert(a and a.path=='a file.txt' and a.side=='old' and a.line_start==21,vim.inspect(a))]])
      tool('review:viewed')
      wait([[local s=AgentLayout.state()
        return require('tessera_review.viewed').count(AgentLayout.change_index(s.win,s.patch))==1]])
      tool('review:unseen')
      wait('return AgentLayout.state().changes.index==2')
      tool('prev_file')
      wait('return vim.api.nvim_get_current_line()=="-Source line 21"')
      tool('next_file')
      wait('return AgentLayout.state().changes.index==2')
      tool('prev_file')
      wait('return vim.api.nvim_get_current_line()=="-Source line 21"')
      lua('assert(#vim.api.nvim_buf_get_extmarks(0,marks.marks,0,-1,{})==0)')
      tool('next_file')
      back()
      wait('return not AgentLayout.state().changes.index and vim.api.nvim_win_get_cursor(0)[1]==4')
      wait([[local viewed=require('tessera_review.viewed')
        return #vim.api.nvim_buf_get_extmarks(0,viewed.ns,{1,0},{1,-1},{})==1]])
      tool('review:unseen')
      wait('return AgentLayout.state().changes.index==2')
      back()
      wait('return not AgentLayout.state().changes.index')
      click(lua('return {AgentLayout.state().win,4,3}'))
      wait('local s=AgentLayout.state();return s.kind=="working" and vim.api.nvim_buf_line_count(s.patch)>5')
      click(lua([[
        local s=AgentLayout.state()
        for i,line in ipairs(vim.api.nvim_buf_get_lines(s.patch,0,-1,false)) do
          if line=='+Changed line' then return {s.win,i,2} end
        end
      ]]))
      wait([[local row=vim.api.nvim_win_get_cursor(0)[1]-1
        return #vim.api.nvim_buf_get_extmarks(0,marks.marks,{row,0},{row,-1},{})==1
          and #vim.api.nvim_buf_get_extmarks(0,marks.marks,0,-1,{})==1]])
      if width==35 then
        -- The 13-cell diff line fits at 20 columns, but its two actions
        -- do not. Tap the actual plus on the continuation, not the EOL.
        assert(plus_position())
        rpc('nvim_ui_try_resize',20,24)
        wait('return vim.api.nvim_win_get_width(AgentLayout.state().win)==20')
        settle()
        local wrapped=lua([[vim.cmd.redraw()
          local p=vim.fn.screenpos(0,vim.fn.line('.'),1)
          local line=''
          for col=1,20 do line=line..vim.fn.screenstring(p.row+1,col) end
          assert(line:find('◆ 1 [+]',1,true),line)
          for col=1,20 do
            if vim.fn.screenstring(p.row+1,col)=='+' then return {p.row,col-1} end
          end]])
        click_at(wrapped)
        wait('return notes.form~=nil')
        rpc('nvim_ui_try_resize',width,24)
        settle()
      else tool('review:note') end
      wait('r=notes.form;return r~=nil and vim.fn.mode()=="i"')
      lua('assert(r.context.line_start==2 and r.context.side=="new" and r.context.path=="source.txt")')
      rpc('nvim_input','Second note')
      wait('return vim.api.nvim_get_current_line()=="Second note"')
      rpc('nvim_ui_try_resize',width,12)
      settle()
      control('action:send')
      wait('r=notes.sheet;return r~=nil')
      lua([[local text=table.concat(vim.api.nvim_buf_get_lines(r.buf,0,-1,false),'\n')
        assert(text:find('1 of 2 included') and text:find('fixture') and text:find('offline'),text)]])
      control('action:send')
      wait('return require("mobile_dialog").current~=nil')
      click(lua([[local d=require("mobile_dialog").current
        assert(d.prompt:find("fixture") and d.prompt:find("offline"));return {d.buttons,2,3}]]))
      lua('assert(notes.sheet==r and not require("mobile_dialog").current and return_stats().requests==12)')
      rpc('nvim_ui_try_resize',width,24)
      settle()
      control('nav:close')
      wait('local s=AgentLayout.state();return s and s.kind=="working" and s.header_entry=="review:notes"')
      click(lua([[local s=AgentLayout.state()
        for _,c in ipairs(s.tab_controls) do if c.key==s.header_entry then return {s.tabs,2,c.first+1} end end]]))
      wait('r=notes.sheet;return r~=nil')
      lua([[local text=table.concat(vim.api.nvim_buf_get_lines(r.buf,0,-1,false),'\n')
        assert(text:find('2 of 2 included') and return_stats().requests==13,text)]])
      lua('draft_sheet=r')
      if width==35 then
        -- With drafts selected, the conditional Send target keeps first priority.
        control('nav:actions')
        wait('return AgentLayout.popup~=nil')
        menu('Check fixes')
      else control('action:checks') end
      wait([[for reader in pairs(require('tessera_review.panel').readers) do
        if reader.kind=='review-checks' then r=reader;return vim.api.nvim_get_current_line():find('To check')~=nil end end]])
      lua([[local text=table.concat(vim.api.nvim_buf_get_lines(r.buf,0,-1,false),'\n')
        assert(text:find('Проверь условие') and text:find('Source line 2') and text:find('Changed line'),text)]])
      control('action:next')
      wait('return vim.api.nvim_get_current_line():find("Still open")~=nil')
      control('action:next')
      wait('return vim.api.nvim_get_current_line():find("To check")~=nil')
      control('action:code')
      wait('return vim.api.nvim_get_current_line()=="› 2  Changed line"')
      if width==35 then
        rpc('nvim_ui_try_resize',20,12)
        wait([[return vim.o.columns==20]])
        settle()
        lua([[assert(vim.api.nvim_get_current_line()=="› 2  Changed line",vim.inspect({
          vim.o.columns,vim.api.nvim_get_current_buf(),r.buf,vim.api.nvim_win_get_cursor(r.win),
          vim.api.nvim_buf_get_lines(r.buf,0,-1,false),vim.b[r.buf].tessera_panel_chrome,vim.v.errmsg}))]])
        lua([[local controls=vim.b[vim.b[r.buf].tessera_panel_chrome].tessera_panel_controls
          local found={}
          for _,c in ipairs(controls) do assert(c.last<=20);found[c.id]=true end
          assert(found['action:back'] and found['action:fixed'],vim.inspect(controls))]])
        rpc('nvim_ui_try_resize',35,12)
        settle()
      end
      control('action:back')
      wait('return vim.api.nvim_get_current_line():find("To check")~=nil')
      control('action:code')
      wait('return vim.api.nvim_get_current_line()=="› 2  Changed line"')
      control('action:fixed')
      wait('return vim.api.nvim_get_current_line():find("Fixed")~=nil')
      control('action:code')
      wait('return vim.api.nvim_get_current_line()=="› 2  Changed line"')
      control('action:open')
      wait('return vim.api.nvim_get_current_line():find("Still open")~=nil')
      if width==35 then rpc('nvim_ui_try_resize',width,24);settle() end
      control('action:back')
      wait('return vim.api.nvim_get_current_buf()==draft_sheet.buf and not r:valid()')
      lua('r=draft_sheet')
      control('nav:close')
      wait('return AgentLayout.state() and AgentLayout.state().kind=="working"')
      general()
      menu('Review')
      wait([[for reader in pairs(require('tessera_review.panel').readers) do
        if reader.kind=='review-hub' then r=reader;hub=r;return #r.actions>2 end end]])
      lua([[local text=table.concat(vim.api.nvim_buf_get_lines(r.buf,0,-1,false),'\n')
        assert(text:find('1/2 files viewed') and text:find('2 saved') and text:find('2 open')
          and text:find('fixture') and text:find('offline'),text)]])
      local function hub_row(label)
        return lua([[for i,line in ipairs(vim.api.nvim_buf_get_lines(hub.buf,0,-1,false)) do
          if line==' › '..(...) then return {hub.win,i,3} end end;error(...)]],label)
      end
      local hub_press=position(hub_row('Check fixes'))
      for _,phase in ipairs({'press','drag','release'}) do
        rpc('nvim_input_mouse','left',phase,'',0,hub_press[1],hub_press[2])
      end
      settle()
      lua('assert(vim.api.nvim_get_current_buf()==hub.buf)')
      click(hub_row('Commit check'))
      wait([[local text=table.concat(vim.api.nvim_buf_get_lines(hub.buf,0,-1,false),'\n')
        return text:find('2 unsent')~=nil and text:find('2 open')~=nil
          and text:find('First commit')~=nil and not text:find('Ready for commit')]])
      if width==35 then
        rpc('nvim_ui_try_resize',20,12)
        wait('return vim.api.nvim_win_get_width(hub.win)==20')
        settle()
      end
      control('action:back')
      wait([[return table.concat(vim.api.nvim_buf_get_lines(hub.buf,0,-1,false)):find('Commit check')~=nil]])
      if width==35 then rpc('nvim_ui_try_resize',width,24);settle() end
      click(hub_row('Turn history'))
      wait([[for reader in pairs(require('tessera_review.panel').readers) do
        if reader.kind=='review-history' then r=reader;hist=r;return #r.actions>3 end end]])
      local function history_row(id)
        click(lua([[for _,a in ipairs(hist.actions) do
          if a.id==... then return {hist.win,a.first_row,4} end end;error(...)]],id))
      end
      history_row('turn-2')
      wait([[for reader in pairs(require('tessera_review.panel').readers) do
        if reader.kind=='review-history-patch' then r=reader;return r.saved_turn~=nil end end]])
      lua([[local a=assert(require('tessera_review.last_turn').anchor({buf=r.buf,cursor={5,0}}))
        assert(a.revision.iteration=='turn-1' and a.line_start==5 and a.excerpt=='+Fixture patch line 1')]])
      control('action:back')
      wait('r=hist;return vim.api.nvim_get_current_buf()==r.buf')
      for _,key in ipairs({'middle','old'}) do
        if key=='middle' then control('action:latest')
        else
          control('action:pick')
          history_row('pick-1')
          history_row('pick-3')
        end
        wait([[return table.concat(vim.api.nvim_buf_get_lines(hist.buf,0,-1,false)):find('source.txt',1,true)~=nil]])
        history_row('file-1')
        wait([[for reader in pairs(require('tessera_review.panel').readers) do
          if reader.kind=='review-history-patch' then r=reader;return r.saved_turn==nil end end]])
        lua([[assert(vim.api.nvim_buf_get_lines(r.buf,2,3,false)[1]=='-'..(...))
          assert(not require('tessera_review.last_turn').anchor({buf=r.buf,cursor={3,0}}))]],key)
        lua('before_file=return_stats().requests')
        control('action:next-file')
        wait([[return vim.api.nvim_get_current_line()=='2/2 · two.txt' and return_stats().requests==before_file
          and vim.api.nvim_get_current_buf()==r.buf]])
        control('action:prev-file')
        wait([[return vim.api.nvim_get_current_line()=='1/2 · source.txt' and return_stats().requests==before_file]])
        if width==35 then
          rpc('nvim_ui_try_resize',20,12)
          settle()
          lua([[assert(vim.api.nvim_win_is_valid(r.win) and vim.wo[r.win].wrap)]])
          rpc('nvim_ui_try_resize',width,24)
          settle()
        end
        control('action:back')
        wait('r=hist;return vim.api.nvim_get_current_buf()==r.buf')
        control('action:back')
        wait([[return vim.api.nvim_get_current_line():find('Compare completed')~=nil]])
      end
      control('action:back')
      wait('r=hub;return vim.api.nvim_get_current_buf()==r.buf')
      click(hub_row('Check fixes'))
      wait([[for reader in pairs(require('tessera_review.panel').readers) do
        if reader.kind=='review-checks' then r=reader;return #r.actions>2 end end]])
      control('action:code')
      wait('return vim.api.nvim_get_current_line()=="› 2  Changed line"')
      control('action:fixed')
      wait('return vim.api.nvim_get_current_line():find("Fixed")~=nil')
      control('action:back')
      wait('return vim.api.nvim_get_current_buf()==hub.buf')
      wait([[return table.concat(vim.api.nvim_buf_get_lines(hub.buf,0,-1,false)):find('1 open · 1 fixed')~=nil]])
      click(hub_row('Resend 1 open…'))
      wait([[for reader in pairs(require('tessera_review.panel').readers) do
        if reader.kind=='review-followup' then r=reader;return #r.actions==2 end end]])
      lua([[local text=table.concat(vim.api.nvim_buf_get_lines(r.buf,0,-1,false),'\n')
        assert(text:find('Other comment') and not text:find('Second note'),text)
        before_resend=return_stats().requests]])
      control('action:resend')
      wait('return require("mobile_dialog").current~=nil')
      click(lua([[local d=require("mobile_dialog").current
        assert(d.prompt:find('offline') and d.prompt:find('Resend 1'))
        return {d.buttons,2,3}]]))
      wait('return not require("mobile_dialog").current')
      lua('assert(return_stats().requests==before_resend)')
      control('action:resend')
      wait('return require("mobile_dialog").current~=nil')
      click(lua('local d=require("mobile_dialog").current;return {d.buttons,2,d.submit+1}'))
      wait('return vim.api.nvim_get_current_line():find("Sent.")~=nil and return_stats().requests==before_resend+1')
      control('action:back')
      wait('return vim.api.nvim_get_current_buf()==hub.buf and return_stats().requests>=before_resend+4')
      settle()
      click(hub_row('Drafts'))
      wait('r=notes.sheet;return r~=nil and r.buf==vim.api.nvim_get_current_buf()')
      control('action:send')
      wait('return require("mobile_dialog").current~=nil')
      click(lua('local d=require("mobile_dialog").current;return {d.buttons,2,d.submit+1}'))
      wait([[r=notes.sheet;return r and r.buf==vim.api.nvim_get_current_buf()
        and vim.api.nvim_get_current_line()=='Accepted by Inbox · 2']])
      control('action:back')
      wait('return vim.api.nvim_get_current_buf()==hub.buf')
      wait([[local text=table.concat(vim.api.nvim_buf_get_lines(hub.buf,0,-1,false))
        return text:find('0 saved · 0 selected')~=nil and text:find('1 to check · 1 open · 0 fixed')~=nil]])
      lua('r=hub')
      control('action:back')
      wait('return AgentLayout.state() and AgentLayout.state().changes.index==2')
      back()
      back()
      wait('return AgentLayout.state().kind=="editor"')
      lines[21]='Revised after viewing'
      vim.fn.writefile(lines,other)
      click(lua('return {AgentLayout.state().tabs,2,9}'))
      wait([[local s=AgentLayout.state()
        if not s or s.kind~='files' then return false end
        local text=table.concat(vim.api.nvim_buf_get_lines(s.win and vim.api.nvim_win_get_buf(s.win),0,-1,false))
        return text:find('!1 ◆2',1,true)~=nil and text:find('!2 ◆2',1,true)~=nil]])
      tool('attention')
      wait('return AgentLayout.popup and AgentLayout.popup.title=="Needs attention"')
      menu('source.txt')
      wait('return AgentLayout.state().kind=="editor" and vim.fn.expand("%:t")=="source.txt"')
      tool('diff')
      wait([[local s=AgentLayout.state();return s and s.changes and not s.changes.index and
        require('tessera_review.viewed').count(AgentLayout.change_index(s.win,s.patch))==0]])
      lua('require("tessera_review").teardown()')
      wait([[local s=AgentLayout.state()
        if not s or not s.controls then return false end
        for _,c in ipairs(s.controls) do if c.module=="review" then return false end end
        return #vim.api.nvim_buf_get_extmarks(s.patch,marks.button,0,-1,{})==0
          and #vim.api.nvim_buf_get_extmarks(s.patch,marks.marks,0,-1,{})==0]])
      print('PASS touch markers, send/cancel, Check fixes, history pair selection, patch anchors, file paging and viewed invalidation at '..width)
      return
    end
    wait('return require("tessera_review.runtime").capabilities.turn==true'); settle()
    local baseline = lua('return return_stats().before_review')
    for _, command in ipairs(baseline.commands) do
      if tostring(command.command):find('FileExplorer', 1, true) then
        print('TRACE pre-Review command: ' .. command.command .. ' -> ' .. command.after .. '\n' .. command.stack)
      end
    end
    if baseline.errmsg ~= '' then
      assert(baseline.errmsg:find('E216: No such group or event: FileExplorer', 1, true), baseline.errmsg)
      local traced = false
      for _, command in ipairs(baseline.commands) do
        if command.command == 'silent! autocmd! FileExplorer *' and command.stack:find('neo-tree/setup/init.lua', 1, true) then
          traced = true
          print('TRACE pre-Review host startup: ' .. command.after .. '\n' .. command.stack)
        end
      end
      assert(traced, 'startup error lacks an attributed command trace')
    end
    lua('origin={win=vim.api.nvim_get_current_win(),buf=vim.api.nvim_get_current_buf(),tab=vim.api.nvim_get_current_tabpage()}')
    general(); menu('Last Turn')
    wait('return require("tessera_review.last_turn").reader~=nil')
    lua([[
      turn=require('tessera_review.last_turn');r=turn.reader
      vim.fn.timer_pause(turn.timer,1)
      vim.fn.winrestview({lnum=30,col=3,topline=25})
      saved={win=r.win,buf=r.buf,tab=r.tab,root=r.source.root,revisions=vim.deepcopy(r.source.revisions),
        view=vim.fn.winsaveview(),lines=vim.api.nvim_buf_get_lines(r.buf,0,-1,false),
        anchor=assert(turn.anchor(require('tessera_review.source').snapshot()))}
      assert(saved.anchor.line_start==30 and saved.anchor.excerpt=='+Fixture patch line 26')
    ]]); settle()
    local before = lua('return return_stats().requests')
    control('nav:files')
    wait('return vim.api.nvim_get_current_win()==origin.win')
    general(); menu('Last Turn')
    wait('return vim.api.nvim_get_current_win()==r.win')
    assert(lua('return return_stats().requests') == before, 'return fetched')
    lua([[
      assert(r.win==saved.win and r.buf==saved.buf and r.tab==saved.tab and r.source.root==saved.root)
      assert(vim.deep_equal(r.source.revisions,saved.revisions))
      assert(vim.deep_equal(vim.api.nvim_buf_get_lines(r.buf,0,-1,false),saved.lines))
      for _,k in ipairs({'lnum','col','topline','leftcol'}) do assert(vim.fn.winsaveview()[k]==saved.view[k]) end
      assert(vim.deep_equal(saved.anchor,turn.anchor(require('tessera_review.source').snapshot())))
    ]])
    control('nav:actions'); wait('return AgentLayout.popup~=nil'); menu('Refresh status')
    wait('return return_stats().requests==' .. (before + 1))
    rpc('nvim_input', '<F6>'); settle()
    wait('return vim.w.tessera_panel_role=="chrome"')
    local index = lua([[
      for i,c in ipairs(vim.b[vim.b[r.buf].tessera_panel_chrome].tessera_panel_controls) do
        if c.id=='action:refresh' then return i end
      end
    ]])
    for _ = 2, index do rpc('nvim_input', '<Right>'); settle() end
    rpc('nvim_input', '<CR>')
    wait('return return_stats().requests==' .. (before + 2))
    lua([[
      assert(vim.api.nvim_get_current_win()==r.win)
      assert(vim.deep_equal(saved.anchor,turn.anchor(require('tessera_review.source').snapshot())))
      assert(#vim.api.nvim_buf_get_extmarks(r.buf,vim.api.nvim_create_namespace('tessera_review.last_turn.diagnostics'),0,-1,{})>0)
    ]])
    print('PASS native Files -> visible Last Turn -> pointer/keyboard Refresh at ' .. width .. 'x24; exact saved anchors, no return fetch')
    assert(lua('return return_stats().errmsg') == baseline.errmsg, 'new error after Review interaction')
    control('nav:actions'); wait('return AgentLayout.popup~=nil')
    local disposed_position = position(menu_target('Refresh status'))
    lua('r:close()')
    click_at(disposed_position)
    local tail = lua('return return_stats()')
    for _, command in ipairs(tail.commands) do
      if tostring(command.command):find('FileExplorer', 1, true) then
        print('TRACE disposal run: ' .. command.command .. ' -> ' .. command.after .. '\n' .. command.stack)
      end
    end
    assert(tail.requests == before + 2, 'disposal replayed an action')
    if tail.errmsg ~= baseline.errmsg then
      local attributed = false
      for _, command in ipairs(tail.commands) do
        if command.after == tail.errmsg and command.command == 'silent! autocmd! FileExplorer *'
          and command.stack:find('neo-tree/setup/init.lua', 1, true) then attributed = true end
      end
      assert(attributed, 'unattributed disposal error: ' .. tail.errmsg)
      print('ATTRIBUTED host dependency error (external acceptance remains blocked): ' .. tail.errmsg)
      assert(vim.env.TESSERA_TEST_TRACE_HOST_ERRORS == '1',
        'host error gate failed; TESSERA_TEST_TRACE_HOST_ERRORS=1 is diagnostic-only, not acceptance')
    end
    lua([[
      for _,n in ipairs(return_stats().notifications) do
        assert(n.level~=vim.log.levels.ERROR,n.message)
      end
    ]])
  end, debug.traceback)
  if not ok and comments then print(vim.inspect(lua('return {return_stats(),AgentLayout.state() and AgentLayout.state().toolbar_lines,vim.fn.mode()}'))) end
  pcall(rpc, 'nvim_command', 'qa!')
  pcall(vim.fn.jobstop, child); timer:stop(); timer:close()
  assert(ok, err)
end
local ok, err = xpcall(function()
  for _, width in ipairs({ 35, 80, 120 }) do
    run(width)
    if vim.env.TESSERA_TEST_PRESENTATION then run(width, true) end
  end
end, debug.traceback)
vim.fn.delete(sandbox, 'rf')
assert(ok, err)
