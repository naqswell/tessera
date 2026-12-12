-- The only process boundary. Unknown wrappers never receive launching probes.
local M = { generation = 0, capabilities = {} }

local function resolve(executable)
  if type(executable) ~= 'string' or executable == '' then return end
  local path = vim.fn.exepath(executable)
  if path == '' then return end
  return vim.uv.fs_realpath(path)
end

function M.setup(opts)
  M.generation = M.generation + 1
  M.opts = vim.deepcopy(opts or {})
  M.capabilities = {}
  M.probed = false
  M.waiting = nil
  -- Resolve once, before PATH/environment changes can select a different pair.
  M.wrapper = resolve(M.opts.pln or 'pln')
  M.runtime = resolve(M.opts.runtime or vim.env.TESSERA_REVIEW_RUNTIME or 'tessera-review')
  -- A wrapper cannot launch itself as its pinned native executable.
  if M.runtime == M.wrapper then M.runtime = nil end
end

function M.guard(callback)
  local generation = M.generation
  return function(...)
    if generation == M.generation then return callback(...) end
  end
end

function M.exec(command, options, callback)
  local done = M.guard(callback)
  local ok, process = pcall(vim.system, command, options, vim.schedule_wrap(done))
  if not ok then done({ code = -1, stdout = '', stderr = tostring(process) }) end
  return ok and process or nil
end

function M.probe(done)
  if M.probed then done(M.capabilities); return end
  if M.waiting then M.waiting[#M.waiting + 1] = M.guard(done); return end
  M.waiting = { M.guard(done) }
  local function finish(caps)
    M.capabilities = caps or {}
    M.probed = true
    local waiting = M.waiting
    M.waiting = nil
    for _, callback in ipairs(waiting or {}) do callback(M.capabilities) end
    local registration = package.loaded['tessera_review.registration']
    if registration then registration.changed() end
  end
  if not M.wrapper or not M.runtime then finish(); return end
  local options = { text = true, timeout = 5000, env = { TESSERA_REVIEW_RUNTIME = M.runtime } }
  M.exec({ M.wrapper, '--help' }, options, function(result)
    local protocol, advertised = false, false
    for line in (result.stdout or ''):gmatch('[^\r\n]+') do
      if line == 'Tessera wrapper protocol: 1' then protocol = true end
      if line:match('^%s*%-%-capabilities %-%-json%s')
        or vim.trim(line) == '--capabilities --json' then advertised = true end
    end
    if result.code ~= 0 or not protocol or not advertised then finish(); return end
    M.exec({ M.wrapper, '--capabilities', '--json' }, options, function(response)
      local ok, data = pcall(vim.json.decode, response.stdout or '')
      if response.code ~= 0 or not ok or type(data) ~= 'table'
        or data.schema_version ~= 1 or data.product ~= 'tessera-review'
        or data.wrapper_protocol ~= 1 or type(data.protocols) ~= 'table'
        or type(data.runtime_executable) ~= 'string' or data.runtime_executable:sub(1, 1) ~= '/'
        or vim.uv.fs_realpath(data.runtime_executable) ~= M.runtime then finish(); return end
      local protocols = data.protocols
      local function has(key) return protocols[key] == 1 end
      finish({
        browser = has('browser_feedback'), agent = has('assignment'),
        inbox = has('inbox_open'), notes = has('notes'), turn = has('last_turn'),
        turn_compare = has('last_turn') and has('turn_compare'),
        receipt_retry = has('receipt_retry'),
        note_checks = has('notes') and has('note_checks'),
        note_followup = has('notes') and has('note_checks') and has('note_followup') and has('note_send_expected_recipient'),
        note_attention = has('notes') and has('note_attention'),
        note_send_expected_recipient = has('notes') and has('note_send_expected_recipient'),
        note_discard_expected_batch = has('notes') and has('note_discard_expected_batch'),
      })
    end)
  end)
end

function M.ensure(capability, callback, unsupported)
  M.probe(function(caps)
    if not caps[capability] then
      vim.notify('Tessera Review: unsupported ' .. capability
        .. ' capability (missing or unknown runtime)', vim.log.levels.WARN)
      if unsupported then unsupported() end
      return
    end
    callback()
  end)
end

function M.call(capability, args, root, input, callback)
  local frozen = vim.deepcopy(args)
  M.ensure(capability, function()
    local command = { M.wrapper }
    vim.list_extend(command, frozen)
    local options = { cwd = root, text = true, stdin = input }
    options.env = { TESSERA_REVIEW_RUNTIME = M.runtime }
    if capability ~= 'browser' then options.timeout = 30000 end
    M.exec(command, options, function(result)
      local ok, data = pcall(vim.json.decode, result.stdout or '')
      callback(result.code, ok and type(data) == 'table' and data or nil,
        result.stdout or '', result.stderr or '')
    end)
  end, function() callback(126, nil, '', 'Unsupported runtime capability: ' .. capability) end)
end

function M.teardown()
  -- Do not kill a native review or interrupt an already submitted send.
  -- Invalidate UI callbacks; native receipts remain the source of truth.
  M.generation = M.generation + 1
  M.capabilities = {}
  M.waiting = nil
end

return M
