-- Predicate regression tests, not UI or renderer evidence.
local root=vim.fn.fnamemodify(debug.getinfo(1,'S').source:sub(2),':p:h')
local function fresh() return dofile(root .. '/contract.lua') end
local function observation()
  return { chrome_width=2, chrome_rows=1, columns=2, lines=24, reading_rows=10,
    byte_spans={{valid_utf8_boundaries=true}}, targets={
      ['nav:module']={bounds={id='nav:module',first=1,last=2,top=1,bottom=1,selected=true,enabled=true},
        cells={
          {row=1,cell=1,screen_row=1,screen_col=1,byte_boundary=true,mapped_cell_start=1,mapped_cell_end=1,attr=1},
          {row=1,cell=2,screen_row=1,screen_col=2,byte_boundary=true,mapped_cell_start=2,mapped_cell_end=2,attr=1},
        }},
    }}
end
local c=fresh()
local a=observation()
c.geometry('valid',a,'desktop',24)
assert(c.finish().passed)
c=fresh(); c.paint('no-painted-focus',a,a,'nav:module')
assert(c.finish().failed==2, 'native cursor-only focus must fail distinct and full paint')
local b=vim.deepcopy(a); b.targets['nav:module'].cells[1].attr=2
c=fresh(); c.paint('partial',a,b,'nav:module')
assert(c.finish().failed==1, 'one changed cell must not pass whole-target focus')
b.targets['nav:module'].cells[2].attr=2
c=fresh(); c.paint('whole',a,b,'nav:module'); assert(c.finish().passed)
c=fresh(); c.geometry('mobile-density',a,'mobile',24)
assert(c.finish().failed==1, 'compact target must fail explicit Mobile density')
b=vim.deepcopy(a); b.targets['duplicate']=vim.deepcopy(b.targets['nav:module'])
b.targets['nav:module'].cells[1].mapped_cell_start=2
b.reading_rows=9
c=fresh(); c.geometry('bad',b,'desktop',24)
assert(c.finish().failed==3, 'overlap, byte mapping and reading budget must each fail')
c=fresh(); c.notice('status',a,a,'Warning','details')
assert(c.finish().failed==2, 'reader text alone cannot establish a discoverable fixed notice')
c=fresh(); c.unbound('producer','owner API pending')
assert(not c.finish().passed and c.finish().unbound==1, 'unbound coverage must not pass')
c=fresh()
a.fixed_chrome_grid={'Warning: demo'}
c.notice('bound-status',a,a,'Warning: demo','nav:module')
assert(c.finish().passed,'a visible fixed notice with its enabled bound action must pass')
b=vim.deepcopy(a);b.targets['nav:module'].bounds.enabled=false
c=fresh();c.notice('disabled-details',a,b,'Warning: demo','nav:module')
assert(c.finish().failed==1,'disabled details must not pass discoverability')
local stories=dofile(root .. '/stories.lua')
assert(not pcall(stories.publish_status),'absent required publication capability must fail')
stories.actions={}
stories.handle={update=function() return false end}
assert(not pcall(stories.publish_status),'rejected real status publication must fail')
local publication
stories.handle={update=function(_,value) publication=value;return true end}
stories.publish_status()
assert(publication.status.kind=='warning' and publication.status.label=='Warning: demo'
  and publication.status.action_id=='details' and publication.actions[1].id=='details'
  and publication.actions[1].enabled and type(publication.actions[1].run)=='function',
  'fixture must forward the documented real status/action binding')
assert(stories.details_calls==0,'publishing a fixture must not invoke its action')
assert(not pcall(stories.reject_invalid_status),'accepted invalid binding must fail the fixture')
stories.clear_status()
assert(publication.status==nil,'clear must omit status per the documented API')
print('PASS target-contract predicate regressions; no runtime UI acceptance claimed')
