-- Only a pinned wrapper and native executable. No provider discovery.
local M = {}

function M.new(opts)
  local pln, binary = vim.uv.fs_realpath(opts.pln), vim.uv.fs_realpath(opts.runtime)
  assert(pln and binary and pln ~= binary and vim.fn.executable(pln) == 1
    and vim.fn.executable(binary) == 1, 'Select the pln wrapper and Review runtime')
  local function run(root, args, input, done)
    local argv = vim.list_extend({ pln }, args)
    local ok = pcall(vim.system, argv, {
      cwd = root, env = { TESSERA_REVIEW_RUNTIME = binary },
      timeout = input and 45000 or 10000, stdin = input and vim.json.encode(input),
    }, vim.schedule_wrap(function(result)
      if args[1] == '--help' then
        local help = result.stdout or ''
        done(result.code == 0 and help:find('\nTessera wrapper protocol: 1\n', 1, true)
          and help:find('\n%s*%-%-capabilities %-%-json%s') ~= nil)
        return
      end
      local valid, data = pcall(vim.json.decode, result.stdout or '')
      if not valid or type(data) ~= 'table' or (result.code ~= 0 and
          not (input and result.code == 1 and data.status == 'conflict')) then done(nil); return end
      done(data)
    end))
    if not ok then vim.schedule(function() done(nil) end) end
  end
  local function probe(root, done)
    run(root, { '--capabilities', '--json' }, nil, function(info)
      if not info or info.schema_version ~= 1 or info.wrapper_protocol ~= 1
        or info.product ~= 'tessera-review' or type(info.runtime_executable) ~= 'string'
        or vim.uv.fs_realpath(info.runtime_executable) ~= binary
        or type(info.protocols) ~= 'table' or info.protocols.last_turn ~= 1 then done(nil); return end
      run(root, { 'turn', 'current', '--json' }, nil, function(data)
        if not data or data.version ~= 1 or data.worktree ~= root then done(nil); return end
        done(data, info.protocols.agent_message == 1 and opts.messages == true)
      end)
    end)
  end
  return {
    read = function(root, done)
      run(root, { '--help' }, nil, function(ok)
        if ok then probe(root, done) else done(nil) end
      end)
    end,
    send = function(packet, done)
      run(packet.worktree, { 'agent', '--message' }, packet, function(result)
        if not result or result.version ~= 1 or result.worktree ~= packet.worktree
          or result.key ~= packet.key or not vim.deep_equal(result.to, packet.to) then done(false); return end
        done(result.status == 'accepted', result.status == 'conflict' and result.reason or nil)
      end)
    end,
  }
end

return M
