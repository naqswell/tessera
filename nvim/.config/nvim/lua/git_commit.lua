-- Host-owned local Git operations. No shell, pathspec expansion or implicit add.
local M, uv = {}, vim.uv
local writing = {}
local function trusted(root)
  if not root or uv.fs_realpath(root) ~= root then return false end
  for _, name in ipairs({ 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_COMMON_DIR',
    'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES' }) do
    if vim.env[name] then return false end
  end
  return true
end

local function git(root, args, done, input, index)
  if not trusted(root) then done(nil, 'Check the Git worktree and environment'); return end
  local argv = { 'git', '-C', root, '--no-optional-locks', '--literal-pathspecs' }
  vim.list_extend(argv, args)
  local ok = pcall(vim.system, argv, { stdin = input, timeout = input and 90000 or 15000,
    env = { GIT_INDEX_FILE = index, GIT_TERMINAL_PROMPT = '0' } }, vim.schedule_wrap(function(result)
    if result.code ~= 0 or (result.signal or 0) ~= 0 then
      local detail = vim.trim(result.stderr or '')
      done(nil, detail ~= '' and vim.fn.strtrans(detail:sub(1, 500)) or 'Git failed or timed out')
    elseif not result.stdout or #result.stdout > 1000000 then done(nil, 'Git output too large for preview')
    else done(result.stdout) end
  end))
  if not ok then done(nil, 'Could not start Git') end
end

local function stamp(path)
  local stat, _, code = uv.fs_lstat(path)
  if not stat then return code == 'ENOENT' and 'missing' or nil end
  if stat.type ~= 'file' and stat.type ~= 'link' then return end
  return vim.json.encode({ stat.dev, stat.ino, stat.size, stat.mode,
    stat.mtime.sec, stat.mtime.nsec, stat.ctime.sec, stat.ctime.nsec })
end

local function parse(root, dir, raw)
  local s = { root = root, dir = dir, raw = raw, staged = {}, working = {} }
  if raw:sub(-1) ~= '\0' then return end
  for record in raw:gmatch('([^%z]+)%z') do
    local kind = record:sub(1, 1)
    if kind == '#' then
      s.head = record:match('^# branch%.oid (.+)$') or s.head
      s.branch = record:match('^# branch%.head (.+)$') or s.branch
    elseif kind == 'u' then s.blocked = 'Resolve conflicts in Git first'
    else
      local x, y, sub, path = record:match('^1 (.)(.) (%S+) %S+ %S+ %S+ %S+ %S+ (.+)$')
      if kind == '?' then x, y, path = '.', '?', record:sub(3) end
      if not path or path == '' then return end
      if sub and sub ~= 'N...' then s.blocked = 'Review submodules in Git first' end
      if x ~= '.' then s.staged[#s.staged + 1] = { path = path, code = x } end
      if y ~= '.' then
        s.working[#s.working + 1] = { path = path, code = y, stamp = stamp(root .. '/' .. path) }
      end
    end
  end
  if not s.head or not s.branch then return end
  if s.branch == '(detached)' then s.blocked = 'Switch to a branch first' end
  for _, name in ipairs({ 'MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-apply',
    'rebase-merge', 'sequencer', 'BISECT_START', 'index.lock' }) do
    if uv.fs_lstat(dir .. '/' .. name) then s.blocked = 'Finish the current Git operation first' end
  end
  return s
end

function M.read(root, done, index)
  git(root, { 'rev-parse', '--show-toplevel', '--absolute-git-dir' }, function(info, err)
    if not info then done(nil, err); return end
    local top, dir = info:match('^([^\n]+)\n([^\n]+)\n$')
    if top ~= root or not dir then done(nil, 'Worktree changed'); return end
    git(root, { 'status', '--porcelain=v2', '-z', '--branch', '--no-ahead-behind',
      '--no-renames', '--untracked-files=all', '--ignore-submodules=none' }, function(raw, error_text)
      local s = raw and parse(root, dir, raw)
      if not s then done(nil, error_text or 'Unsupported Git status'); return end
      done(s)
    end, nil, index)
  end)
end

local function same(a, b)
  return b and not b.blocked and a.root == b.root and a.dir == b.dir and a.raw == b.raw
end

local patch_args = { 'diff', '--cached', '--no-renames', '--no-ext-diff', '--no-textconv',
  '--no-color', '--abbrev=8' }

function M.preview(s, current, done)
  s.preview = nil
  if s.blocked or #s.staged == 0 then done(nil, s.blocked or 'Stage files first'); return end
  git(s.root, patch_args, function(raw, err)
    if not current() then return end
    if not raw or raw == '' or raw:find('%z') then done(nil, err or 'Staged patch unavailable'); return end
    M.read(s.root, function(fresh, reason)
      if not current() then return end
      if not same(s, fresh) then done(nil, reason or 'Git changed · refresh'); return end
      s.preview = vim.fn.sha256(raw)
      done(raw)
    end)
  end)
end

function M.apply(s, operation, selection, message, current, done)
  local root = s.root
  if writing[root] or s.blocked then done(false, s.blocked or 'Git is busy'); return end
  writing[root] = true
  local temp
  local function finish(ok, reason)
    if temp then
      uv.fs_unlink(temp .. '/index.lock')
      uv.fs_unlink(temp .. '/index')
      uv.fs_rmdir(temp)
    end
    writing[root] = nil
    done(ok, reason)
  end
  local function changed() finish(false, 'Git changed · review again') end
  M.read(root, function(fresh, err)
    if not fresh then finish(false, err); return end
    if not same(s, fresh) or not current() then changed(); return end
    if operation == 'commit' then
      if not s.preview or #s.staged == 0 or not message or not message:find('%S') or message:find('[\r\n%z]') then
        finish(false, 'Check the message and staged files'); return
      end
      -- Do not let later additions to the real index enter this commit.
      -- Git still performs the commit, including normal hooks and signing.
      local index_stat = uv.fs_lstat(s.dir .. '/index')
      if not index_stat or index_stat.type ~= 'file' or index_stat.size > 67108864 then
        finish(false, 'Unsupported Git index'); return
      end
      temp = uv.fs_mkdtemp(vim.fn.tempname() .. '-XXXXXX')
      if not temp or not uv.fs_copyfile(s.dir .. '/index', temp .. '/index') then
        finish(false, 'Could not freeze the staged files'); return
      end
      local index = temp .. '/index'
      git(root, patch_args, function(raw)
        if not raw or vim.fn.sha256(raw) ~= s.preview or not current() then changed(); return end
        M.read(root, function(frozen)
          if not same(s, frozen) or not current() then changed(); return end
          s.preview = nil
          git(root, { 'commit', '--cleanup=verbatim', '--file=-' }, function(out, failure)
            if not out then finish(false, 'Check Git before retrying · ' .. failure); return end
            finish(true, 'Committed locally · ' .. vim.fn.strtrans(out:match('^[^\n]*') or ''))
          end, message .. '\n', index)
        end, index)
      end, nil, index)
      return
    end
    local stage = operation == 'stage'
    if not stage and operation ~= 'unstage' then changed(); return end
    local paths = {}
    if stage then
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.bo[buf].modified and vim.bo[buf].buftype == '' then
          local name = vim.api.nvim_buf_get_name(buf)
          if vim.startswith(name, root .. '/') and selection[name:sub(#root + 2)] then
            finish(false, 'Save your edits before staging'); return
          end
        end
      end
    end
    for _, item in ipairs(stage and s.working or s.staged) do
      if selection[item.path] then
        if stage and (not item.stamp or stamp(root .. '/' .. item.path) ~= item.stamp) then changed(); return end
        paths[#paths + 1] = item.path
      end
    end
    if #paths == 0 or #paths ~= vim.tbl_count(selection) then changed(); return end
    -- A literal Git pathspec can also be a directory prefix. A file/directory
    -- replacement must never stage or reset unselected descendants.
    for _, list in ipairs({ s.staged, s.working }) do
      for _, item in ipairs(list) do
        local parent = vim.fs.dirname(item.path)
        while parent and parent ~= '.' and parent ~= '' and parent ~= '/' do
          if selection[parent] and not selection[item.path] then
            finish(false, 'Review file/directory replacements in Git'); return
          end
          parent = vim.fs.dirname(parent)
        end
      end
    end
    local args = stage and { 'add', '-A', '--' } or { 'reset', '-q', '--' }
    git(root, vim.list_extend(args, paths), function(out, failure)
      finish(out ~= nil, failure or ((stage and 'Staged ' or 'Unstaged ') .. #paths))
    end)
  end)
end

return M
