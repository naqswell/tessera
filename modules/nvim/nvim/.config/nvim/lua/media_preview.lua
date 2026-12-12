local M = {}
local api = vim.api
local placements = setmetatable({}, { __mode = 'k' })
local native_menu = false

local function refresh()
  for p in pairs(placements) do if not p.closed then p:update() end end
end

function M.popup(name)
  native_menu = true
  for p in pairs(placements) do if not p.closed then p:del(); p._state = nil end end
  local ok, err = pcall(function() vim.cmd('popup! ' .. name) end)
  native_menu = false
  refresh()
  if not ok then error(err, 0) end
end

local function covered(win)
  local pos = api.nvim_win_get_position(win)
  local height = api.nvim_win_get_height(win) + vim.fn.getwininfo(win)[1].winbar
  local width = api.nvim_win_get_width(win)
  local zindex = api.nvim_win_get_config(win).zindex or 0
  for _, other in ipairs(api.nvim_tabpage_list_wins(0)) do
    local config = api.nvim_win_get_config(other)
    if other ~= win and config.relative ~= '' and not config.hide and (config.zindex or 50) > zindex then
      local at = api.nvim_win_get_position(other)
      if at[1] < pos[1] + height and pos[1] < at[1] + api.nvim_win_get_height(other)
        and at[2] < pos[2] + width and pos[2] < at[2] + api.nvim_win_get_width(other) then return true end
    end
  end
  return false
end

local function turn(win, delta)
  if not api.nvim_win_is_valid(win) then return end
  local buf = api.nvim_win_get_buf(win)
  local pdf = vim.b[buf].media_pdf
  if not pdf then return end
  local page = math.max(1, math.min(pdf.pages, pdf.page + delta))
  if page == pdf.page then return end
  pdf.page = page
  vim.b[buf].media_pdf = pdf
  Snacks.image.placement.clean(buf)
  Snacks.image.placement.new(buf, api.nvim_buf_get_name(buf) .. '#page=' .. page,
    { conceal = true, auto_resize = true })
  vim.cmd.redrawstatus()
end

function M.previous(win) turn(win, -1) end
function M.next(win) turn(win, 1) end
function M.markdown(win)
  if api.nvim_win_is_valid(win) then
    api.nvim_win_call(win, function() require('render-markdown').buf_toggle() end)
  end
end

function M.controls(buf, win)
  local prefix = '%' .. win .. '@v:lua.AgentMedia.'
  local pdf = vim.b[buf].media_pdf
  if pdf then
    return prefix .. 'previous@ [ ‹ ] %X' .. (' %d / %d '):format(pdf.page, pdf.pages)
      .. prefix .. 'next@ [ › ] %X'
  end
  if vim.bo[buf].filetype == 'markdown' and vim.bo[buf].modifiable then
    return prefix .. 'markdown@ [ MD preview ] %X'
  end
  return ''
end

function M.setup()
  _G.AgentMedia = M
  local snacks = require('snacks')
  local terminal = require('snacks.image.terminal')
  table.insert(terminal.envs(), 1, {
    name = 'rex', env = { REX_SERVER = true }, supported = true,
  })
  -- Unicode placeholders encode image ids as RGB, incompatible with the indexed terminal theme.
  for _, env in ipairs(terminal.envs()) do env.placeholders = false end
  snacks.setup({
    styles = { snacks_image = { border = 'single', focusable = true } },
    image = {
      enabled = true,
      formats = { 'png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp', 'tiff', 'heic', 'avif', 'svg', 'pdf', 'icns' },
      convert = { notify = true },
      doc = {
        inline = false, float = true,
        bo = { filetype = 'snacks_image' },
        on_win = function(win)
          vim.wo[win.win].winbar = ' Image%=%' .. win.win
            .. '@v:lua.AgentUI.close_window@%#AgentCloseButton#[ × ]%*%X'
        end,
      },
      math = { enabled = false },
    },
  })
  -- The pinned Snacks version sends the loop index instead of the placement id on deletion.
  local image = require('snacks.image.image')
  function image:del(id)
    for _, placement_id in ipairs(id and { id } or vim.tbl_keys(self.placements)) do
      if self.placements[placement_id] then
        terminal.request({ a = 'd', d = 'i', i = self.id, p = placement_id })
        self.placements[placement_id] = nil
      end
    end
    if not next(self.placements) then terminal.request({ a = 'd', d = 'i', i = self.id }) end
  end
  local placement = require('snacks.image.placement')
  local state, update = placement.state, placement.update
  function placement:state()
    local result = state(self)
    if not terminal.env().placeholders then
      result.wins = vim.tbl_filter(function(win) return not covered(win) end, result.wins)
      result.hidden = result.hidden or native_menu
    end
    return result
  end
  function placement:update()
    placements[self] = true
    if not terminal.env().placeholders and self:ready() then
      -- Document previews create their window in this hook on the first update.
      if not self._state and self.opts.on_update_pre and #self:wins() == 0 then return update(self) end
      local current = self:state()
      if current.hidden or #current.wins == 0 then
        -- Fallback graphics persist in the terminal until explicitly deleted.
        self:del()
        self._state = nil -- force a fresh placement when the covering UI closes
        return
      end
    end
    update(self)
  end
  -- Upstream's fallback starts over the tabline and ignores the window's winbar.
  function placement:render_fallback(state)
    if not self.opts.inline then api.nvim_buf_clear_namespace(self.buf, placement.ns, 0, -1) end
    vim.cmd.redraw()
    for _, win in ipairs(state.wins) do
      local info = vim.fn.getwininfo(win)[1]
      local border = setmetatable({ opts = api.nvim_win_get_config(win) }, { __index = Snacks.win }):border_size()
      terminal.set_cursor({ info.winrow + border.top + info.winbar, info.wincol - 1 + border.left })
      terminal.request({ a = 'p', i = self.img.id, p = self.id, C = 1, c = state.loc.width, r = state.loc.height })
    end
  end
  -- Neovim 0.12 normally ships both parsers. Installing them again emits
  -- progress messages that can block a narrow terminal on a hit-enter prompt.
  local missing = {}
  for _, lang in ipairs({ 'markdown', 'markdown_inline' }) do
    local ok, loaded = pcall(vim.treesitter.language.add, lang)
    if not ok or not loaded then missing[#missing + 1] = lang end
  end
  if #missing > 0 then require('nvim-treesitter').install(missing) end
  require('render-markdown').setup({
    render_modes = true,
    heading = { icons = { '# ', '## ', '### ', '#### ', '##### ', '###### ' }, sign = false,
      backgrounds = { 'Normal' }, foregrounds = { 'Title' } },
    code = { sign = false, language_icon = false, highlight = 'Normal', highlight_inline = 'Normal' },
    latex = { enabled = false },
    win_options = { conceallevel = { default = 0, rendered = 2 } },
  })
  local group = api.nvim_create_augroup('MediaPreview', { clear = true })
  api.nvim_create_autocmd({ 'BufWinEnter', 'TabEnter', 'WinNew', 'WinClosed', 'WinResized' }, { group = group, callback = function()
    -- A buffer may remain visible behind the mobile window when its front view changes.
    vim.schedule(refresh)
  end })
  api.nvim_create_autocmd('BufModifiedSet', { group = group, callback = function(ev)
    if vim.bo[ev.buf].filetype ~= 'image' then return end
    -- Image conversion changes viewer text, not the source file.
    vim.schedule(function()
      if api.nvim_buf_is_valid(ev.buf) and vim.bo[ev.buf].filetype == 'image' and not vim.bo[ev.buf].modifiable then
        vim.bo[ev.buf].modified = false
      end
    end)
  end })
  api.nvim_create_autocmd('FileType', {
    group = group, pattern = 'image', callback = function(ev)
      local file = api.nvim_buf_get_name(ev.buf)
      if not file:lower():match('%.pdf$') then return end
      if vim.fn.executable('pdfinfo') == 0 then
        vim.notify('Install poppler for PDF page navigation: brew install poppler', vim.log.levels.WARN)
        return
      end
      vim.system({ 'pdfinfo', file }, { text = true, env = { LC_ALL = 'C' } }, vim.schedule_wrap(function(result)
        if not api.nvim_buf_is_valid(ev.buf) or api.nvim_buf_get_name(ev.buf) ~= file then return end
        local pages = result.code == 0 and tonumber((result.stdout or ''):match('Pages:%s+(%d+)'))
        if pages then
          vim.b[ev.buf].media_pdf = { page = 1, pages = pages }
          vim.cmd.redrawstatus()
        end
      end))
    end,
  })
end

return M
