-- A task is a canonical worktree with a live, listed editor buffer.
local api, M = vim.api, {}
local views, sequence = {}, 0

local function path(buf)
  if not api.nvim_buf_is_valid(buf) or not vim.bo[buf].buflisted or vim.bo[buf].buftype ~= '' then return end
  local name = api.nvim_buf_get_name(buf)
  if name ~= '' and not name:match('^%a[%w+.-]*://') then return name end
end

local function root(name)
  local dir = vim.fs.root(name, '.git')
  return dir and vim.uv.fs_realpath(dir)
end

function M.remember()
  local buf = api.nvim_get_current_buf()
  local name = path(buf)
  if not name then return end
  sequence = sequence + 1
  views[buf] = { name = name, view = vim.fn.winsaveview(), order = sequence }
end

function M.setup(group)
  api.nvim_create_autocmd({ 'BufLeave', 'WinLeave' }, { group = group, callback = M.remember })
  api.nvim_create_autocmd('BufWipeout', { group = group, callback = function(ev) views[ev.buf] = nil end })
end

function M.open(host, ui, back, selected)
  M.remember()
  local win, origin = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local tab = api.nvim_get_current_tabpage()
  -- The picker owns focus during a gesture, then returns it before dispatch.
  local guard = { escape = function() end, valid = function()
    return api.nvim_get_current_tabpage() == tab and api.nvim_win_is_valid(win)
      and api.nvim_win_get_tabpage(win) == tab and api.nvim_win_get_buf(win) == origin
  end }
  local function current()
    return guard.valid() and api.nvim_get_current_win() == win
  end
  local function preserve_preview()
    local preview = require('file_preview')
    local buf = preview.current()
    if buf then preview.pin(buf) end
  end
  local tasks, names, ordered = {}, {}, {}
  for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    local buf = info.bufnr
    local name = path(buf)
    local dir = name and root(name)
    if dir then
      local saved = views[buf]
      local order = saved and saved.name == name and saved.order or 0
      local item = tasks[dir]
      if not item then
        local label = vim.fs.basename(dir)
        names[label] = (names[label] or 0) + 1
        item = { root = dir, label = label, order = -1 }
        tasks[dir] = item
        ordered[#ordered+1] = item
      end
      local used = info.lastused or 0
      if order > item.order or (order == item.order and used > item.lastused) then
        item.buf, item.path, item.order, item.lastused = buf, name, order, used
      end
      if vim.bo[buf].modified then item.modified = true end
    end
  end
  table.sort(ordered, function(a, b)
    if a.order ~= b.order then return a.order > b.order end
    return a.lastused > b.lastused
  end)
  local entries = {}
  for _, item in ipairs(ordered) do
    local status = require('task_notifications').summary(item.root)
    local label = names[item.label] > 1 and vim.fn.fnamemodify(item.root, ':~') or item.label
    local branch = vim.b[item.buf].gitsigns_head
    local description = (status and status .. ' · ' or '')
      .. (type(branch) == 'string' and branch ~= '' and branch .. ' · ' or '') .. vim.fs.basename(item.path)
    entries[#entries+1] = {
      label = (item.buf == origin and '✓ ' or '') .. vim.fn.strtrans(label) .. (item.modified and ' ●' or ''),
      description = vim.fn.strtrans(description),
      action = function()
        if not current() then return end
        if path(item.buf) ~= item.path or root(item.path) ~= item.root then
          vim.notify('Task changed · reopen Tasks')
          return
        end
        local saved = views[item.buf]
        preserve_preview()
        ui.buffer(item.buf)
        if api.nvim_get_current_buf() ~= item.buf then return end
        ui.workspace_root = item.root
        if saved and saved.name == item.path then vim.fn.winrestview(saved.view) end
        if selected then
          vim.schedule(function()
            if api.nvim_get_current_win() == win and api.nvim_get_current_buf() == item.buf
              and path(item.buf) == item.path and root(item.path) == item.root and not host.popup then
              selected(item.root, win)
            end
          end)
        end
      end,
    }
  end
  local function project() return root(path(origin) or vim.fn.getcwd()) end
  local project_root = project()
  if project_root then
    entries[#entries+1] = { label = 'Browse worktrees', description = 'Open Files in another checkout', action = function()
      if not current() or project() ~= project_root then return end
      vim.system({ 'git', '--no-optional-locks', 'worktree', 'list', '--porcelain', '-z' },
        { cwd = project_root, timeout = 5000 }, vim.schedule_wrap(function(result)
          if not current() or project() ~= project_root or host.popup then return end
          if result.code ~= 0 or not result.stdout then vim.notify('Cannot list worktrees'); return end
          local choices = {}
          for record in result.stdout:gmatch('(.-)%z%z') do
            if #choices >= 100 then break end
            local dir = record:match('^worktree ([^%z]+)')
            local target = dir and vim.uv.fs_realpath(dir)
            if target and target ~= project_root and root(target) == target then
              local branch = record:match('%zbranch refs/heads/([^%z]+)') or 'Detached HEAD'
              choices[#choices+1] = { label = vim.fn.strtrans(branch),
                description = vim.fn.strtrans(vim.fn.fnamemodify(target, ':~')), action = function()
                  if not current() or project() ~= project_root or root(target) ~= target then return end
                  preserve_preview()
                  if host.active() then host.files(target)
                  else require('neo-tree.command').execute({ action = 'focus', source = 'filesystem',
                    position = 'left', dir = target, reveal = false }) end
                end }
            end
          end
          if #choices == 0 then vim.notify('No other local worktrees'); return end
          host.actions(choices, 'Worktrees', function() if current() then M.open(host, ui, back, selected) end end,
            false, nil, nil, guard)
        end))
    end }
  end
  if #entries == 0 then vim.notify('Open a Git worktree to switch tasks'); return end
  host.actions(entries, 'Tasks', back, false, nil, nil, guard)
end

return M
