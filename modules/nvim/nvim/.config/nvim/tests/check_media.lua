local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
root = vim.uv.fs_realpath(root)
vim.fn.writefile({ 'Editor file' }, root .. '/note.txt')
local function run(argv)
  local result = vim.system(argv, { text = true }):wait()
  assert(result.code == 0, result.stderr)
end
run({ 'magick', '-size', '160x80', 'gradient:blue-red', root .. '/image.png' })
run({ 'magick', root .. '/image.png', root .. '/image.jpg' })
vim.fn.writefile({ '<svg xmlns="http://www.w3.org/2000/svg" width="160" height="80"><rect width="160" height="80" fill="blue"/></svg>' }, root .. '/image.svg')
vim.fn.writefile({ '%!PS', '/Helvetica findfont 24 scalefont setfont',
  '72 700 moveto (Page one) show showpage', '72 700 moveto (Page two) show showpage' }, root .. '/pages.ps')
run({ 'gs', '-q', '-dBATCH', '-dNOPAUSE', '-sDEVICE=pdfwrite', '-sOutputFile=' .. root .. '/pages.pdf', root .. '/pages.ps' })
vim.fn.writefile({ '# Preview', '', '- [x] done', '', '| A | B |', '| --- | --- |', '| one | two |', '',
  '![Local image](image.png)', '', 'End' }, root .. '/preview.md')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher = false end })",
}, { rpc = true, cwd = root, env = { REX_SERVER = 'media-test' } })
local timer = vim.uv.new_timer()
timer:start(45000, 0, vim.schedule_wrap(function() vim.fn.jobstop(child) end))
local function request(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...)
  local ok, result = pcall(request, 'nvim_exec_lua', code, { ... })
  if not ok then error(code .. '\n' .. tostring(result)) end
  return result
end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(10000, function()
    local result = lua(code, unpack(args))
    return result ~= vim.NIL and result
  end, 30), code)
end
local function open(file)
  local buf = lua('return AgentUI.open_file(..., true)', root .. '/' .. file)
  wait("return vim.bo[...].filetype == 'image'", buf)
  wait('return Snacks.image.image.new(...):ready()', root .. '/' .. file)
  assert(lua('return not vim.bo[...].modifiable', buf), 'media is editable')
  return buf
end
local function click(row, col)
  request('nvim_input_mouse', 'left', 'press', '', 0, row, col)
  vim.wait(40, function() return false end)
  request('nvim_input_mouse', 'left', 'release', '', 0, row, col)
end
local function click_label(label, win)
  local pos = lua([[
    local label, win = ...
    win = win or vim.api.nvim_get_current_win()
    local bar = vim.api.nvim_eval_statusline(vim.wo[win].winbar,
      { winid = win, use_winbar = true, maxwidth = vim.api.nvim_win_get_width(win) }).str
    local offset = assert(bar:find(label, 1, true), bar)
    local pos = vim.api.nvim_win_get_position(win)
    local border = vim.api.nvim_win_get_config(win).border
    local padding = type(border) == 'table' and 1 or 0
    return { pos[1] + padding, pos[2] + padding + vim.fn.strdisplaywidth(bar:sub(1, offset - 1)) }
  ]], label, win)
  click(pos[1], pos[2])
end
local function tree_image()
  local pos = lua([[
    local state = require('neo-tree.sources.manager').get_state('filesystem')
    local _, line = state.tree:get_node(...)
    local pos = vim.api.nvim_win_get_position(state.winid)
    return { pos[1] + assert(line), pos[2] + 8 }
  ]], root .. '/image.png')
  click(pos[1], pos[2])
  wait("local b = vim.fn.bufnr(...); return b > 0 and vim.bo[b].filetype == 'image'", root .. '/image.png')
  return lua('return vim.fn.bufnr(...)', root .. '/image.png')
end
local ok, err = pcall(function()
  request('nvim_ui_attach', 140, 50, { rgb = true })
  lua('AgentUI.show_tree()')
  assert(lua('return Snacks.image.supports_terminal() and not Snacks.image.terminal.env().placeholders'), 'Rex ANSI image mode disabled')
  lua([[
    local terminal = Snacks.image.terminal
    local set_cursor = terminal.set_cursor
    terminal.set_cursor = function(pos)
      vim.g.media_draw_position = pos
      set_cursor(pos)
    end
    local request = terminal.request
    _G.media_visible = {}
    terminal.request = function(data, ...)
      if data.a == 'p' then
        media_visible[data.i] = media_visible[data.i] or {}
        media_visible[data.i][data.p] = true
      elseif data.a == 'd' and data.i then
        if data.p then
          if media_visible[data.i] then media_visible[data.i][data.p] = nil end
        else media_visible[data.i] = nil end
      end
      return request(data, ...)
    end
  ]])
  local text = lua('return AgentUI.open_file(..., true)', root .. '/note.txt')
  local image = tree_image()
  wait('return Snacks.image.image.new(...):ready()', root .. '/image.png')
  lua([[
    local buf = ...
    assert(vim.bo[buf].buftype == '' and vim.bo[buf].buflisted, 'image is not a regular file tab')
    assert(require('file_preview').current() == buf, 'single click must create a preview tab')
    local win = vim.fn.bufwinid(buf)
    local header = vim.api.nvim_eval_statusline(vim.wo[win].winbar, { winid = win, use_winbar = true }).str
    assert(not header:find('×', 1, true), 'image has a duplicate close button')
  ]], image)
  local close_col = lua([[
    local bar = vim.api.nvim_eval_statusline(AgentUI.tabline(), { use_tabline = true, maxwidth = vim.o.columns }).str
    local start, finish = bar:find('image.png', 1, true)
    assert(start, 'image tab missing: ' .. bar)
    local close = assert(bar:find('×', finish, true), 'image tab has no close button: ' .. bar)
    return vim.fn.strdisplaywidth(bar:sub(1, close - 1))
  ]])
  click(0, close_col)
  wait('return not vim.bo[...].buflisted', image)
  wait('return vim.api.nvim_buf_is_valid(...) and vim.fn.bufwinid(...) > 0', text)
  wait('return next(Snacks.image.image.new(...).placements) == nil', root .. '/image.png')
  for _, file in ipairs({ 'image.png', 'image.jpg', 'image.svg' }) do open(file) end
  lua([[
    local win = vim.api.nvim_get_current_win()
    local pos = vim.api.nvim_win_get_position(win)
    local draw = assert(vim.g.media_draw_position)
    assert(draw[1] >= pos[1] + 2, 'image overlaps tab bar or winbar: ' .. vim.inspect({ draw = draw, window = pos }))
  ]])
  local mobile_image = open('image.png')
  request('nvim_ui_try_resize',60,24)
  wait('return AgentLayout.active() and AgentLayout.state() ~= nil')
  local function visible()
    return lua('return next(media_visible[Snacks.image.image.new(...).id] or {}) ~= nil',root .. '/image.png')
  end
  assert(vim.wait(3000,visible,20),'mobile image was not drawn')
  local function mobile_button(label)
    if label=='Back' then label='Editor' end
    local target=lua([[local label=...; local s=AgentLayout.state()
      local pos=vim.api.nvim_win_get_position(s.toolbar)
      for _,c in ipairs(s.controls) do if c.label==label then return {pos[1]+1,pos[2]+c.first} end end
      for _,c in ipairs(s.nav_controls or {}) do if c.label==label or c.key=='editor' and label=='Editor' then
        local nav=vim.api.nvim_win_get_position(s.navigation)
        return {nav[1]+(s.nav_padding or 0)+1,nav[2]+c.first}
      end end
      error('Missing button: '..label)]],label)
    click(target[1],target[2])
  end
  mobile_button('More')
  wait('return AgentLayout.popup ~= nil')
  assert(vim.wait(1500,function() return not visible() end,20),'image overlaps the More menu')
  lua('AgentLayout.dismiss()')
  wait('return AgentLayout.popup == nil')
  assert(vim.wait(1500,visible,20),'image did not return after closing More')
  mobile_button('Files')
  wait("return AgentLayout.state().kind=='files'")
  assert(vim.wait(1500,function() return not visible() end,20),'image overlaps Files')
  mobile_button('Files')
  wait('return vim.api.nvim_get_current_buf()==...',mobile_image)
  assert(vim.wait(1500,visible,20),'image did not return from Files')
  mobile_button('More')
  wait('return AgentLayout.popup ~= nil')
  lua('AgentLayout.section_general()')
  wait('return AgentLayout.popup ~= nil')
  lua([[local p=AgentLayout.popup
    for i,e in ipairs(p.entries) do
      if e.label=='Search project' or e.label=='Search' then AgentLayout.select_menu((i-1)*p.card_height+1); return end
    end
    error('Search missing from More')]])
  wait('return AgentUI.active_picker ~= nil')
  assert(vim.wait(1500,function() return not visible() end,20),'image overlaps Search')
  lua('AgentUI.close_window(AgentUI.active_picker.close_win)')
  wait('return AgentUI.active_picker == nil')
  assert(vim.wait(1500,visible,20),'image did not return after closing Search')
  assert(lua("return vim.fn.mode()=='n'"),'returning to an image entered Insert mode')
  request('nvim_ui_try_resize',140,50)
  wait('return not AgentLayout.active()')
  assert(vim.wait(1500,visible,20),'image did not return to desktop')
  lua([[local file=...; vim.on_key(function()
    if vim.fn.pumvisible()==1 then
      vim.g.media_menu_covered=next(media_visible[Snacks.image.image.new(file).id] or {})==nil
    end
  end,vim.api.nvim_create_namespace('MediaMenuCheck'))]],root .. '/image.png')
  lua("vim.v.errmsg=''; vim.g.media_menu_covered=nil; vim.schedule(AgentUI.more)")
  vim.wait(60,function() return false end)
  request('nvim_input','<Down><Esc><Esc><Esc>')
  wait('return vim.fn.pumvisible()==0')
  assert(lua('return vim.g.media_menu_covered'),'image overlaps the desktop More menu')
  assert(lua("return vim.v.errmsg == ''"), 'desktop More produced an error')
  lua("vim.on_key(nil,vim.api.nvim_create_namespace('MediaMenuCheck'))")
  assert(vim.wait(1500,visible,20),'image did not return after closing desktop More')
  local buf = open('pages.pdf')
  wait('local p = vim.b[...].media_pdf; return p and p.pages == 2', buf)
  local original = vim.fn.sha256(table.concat(vim.fn.readfile(root .. '/pages.pdf', 'b'), '\n'))
  click_label('[ › ]')
  wait('return vim.b[...].media_pdf.page == 2', buf)
  wait('return Snacks.image.image.new(...):ready()', root .. '/pages.pdf#page=2')
  click_label('[ › ]')
  assert(lua('return vim.b[...].media_pdf.page', buf) == 2, 'went past last page')
  click_label('[ ‹ ]')
  wait('return vim.b[...].media_pdf.page == 1', buf)
  lua('AgentUI.save()')
  assert(vim.fn.sha256(table.concat(vim.fn.readfile(root .. '/pages.pdf', 'b'), '\n')) == original, 'PDF overwritten')
  local md = lua('return AgentUI.open_file(..., true)', root .. '/preview.md')
  wait([[
    local buf = ...
    local ns = require('render-markdown.core.ui').ns
    return #vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) > 0
  ]], md)
  assert(lua("return vim.fn.mode()=='n'"),'Markdown opened in Insert mode')
  assert(lua("return vim.api.nvim_buf_get_lines(0,8,9,false)[1]:find('!%[Local image%]%(image.png%)') ~= nil"),'Markdown image link changed')
  local editor = request('nvim_get_current_win')
  local pos = lua('local win=...; vim.cmd.redraw(); return vim.fn.screenpos(win,9,5)',editor)
  assert(pos.row>0,'Markdown image link is not visible')
  request('nvim_input_mouse', 'left', 'press', '', 0, pos.row-1, pos.col-1)
  vim.wait(40, function() return false end)
  request('nvim_input_mouse', 'left', 'release', '', 0, pos.row-1, pos.col-1)
  wait("for _, w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative ~= '' and vim.bo[vim.api.nvim_win_get_buf(w)].filetype == 'snacks_image' then return true end end; return false")
  local hover = lua("for _, w in ipairs(vim.api.nvim_list_wins()) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == 'snacks_image' then return w end end")
  lua([[
    local config = vim.api.nvim_win_get_config(...)
    assert(config.focusable and config.mouse ~= false, 'image preview does not accept mouse clicks')
    local info = vim.fn.getwininfo(...)[1]
    local draw = assert(vim.g.media_draw_position)
    assert(draw[1] == info.winrow + info.winbar + 1 and draw[2] == info.wincol,
      'floating image overlaps its border or close button: ' .. vim.inspect({ draw = draw,
        winrow = info.winrow, wincol = info.wincol, winbar = info.winbar,
        config = vim.api.nvim_win_get_config(...) }))
  ]], hover)
  click_label('[ × ]', hover)
  wait('return not vim.api.nvim_win_is_valid(...)', hover)
  assert(vim.wait(1500,function() return not visible() end,20),'closed Markdown preview left terminal graphics behind')
  click_label('MD preview')
  wait("return not require('render-markdown').get(...)", md)
  click_label('MD preview')
  wait("return require('render-markdown').get(...)", md)
  assert(lua('return vim.bo[...].modifiable', md), 'Markdown is not editable')
  assert(lua('return not vim.o.termguicolors and vim.g.colors_name == "terminal"'), 'terminal palette changed')
end)
if not ok then pcall(function() print(lua([[return vim.inspect({mode=vim.fn.mode(),cursor=vim.api.nvim_win_get_cursor(0),
  ft=vim.bo.filetype,mouse=vim.fn.getmousepos(),messages=vim.api.nvim_exec2('messages',{output=true}).output})]])) end) end
pcall(request, 'nvim_command', 'qa!')
vim.fn.jobstop(child)
timer:stop(); timer:close()
vim.fn.delete(root, 'rf')
if not ok then error(err) end
print('PASS: image tabs, More/Search/Files occlusion and restore, desktop menu, mouse close, PDF pages, Markdown and image cleanup')
