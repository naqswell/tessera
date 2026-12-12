-- Editor-local decisions for a saved plan. Native submit_plan remains independent.
local M = {}
function M.read(root)
  local path = root .. '/PLAN.md'
  local stat = vim.uv.fs_lstat(path)
  if not stat or stat.type ~= 'file' or stat.size > 262144 then return end
  local ok, lines = pcall(vim.fn.readfile, path, 'b')
  if not ok then return end
  for _, line in ipairs(lines) do if line:find('\n') then return end end
  local body = table.concat(lines, '\n')
  if body:find('%S') then return { lines = lines, digest = vim.fn.sha256(body) } end
end

function M.review(browser, root, plan, done)
  local dir = vim.fn.tempname()
  if vim.fn.mkdir(dir, '', 448) ~= 1 then done({ label = 'Cannot prepare plan' }); return end
  local file = dir .. '/PLAN.md'
  local function finish(result)
    vim.fn.delete(file)
    vim.fn.delete(dir, 'd')
    done(result)
  end
  local env = { PLANNOTATOR_INBOX_CONNECT = '0' }
  if browser.opener and browser.opener ~= '' and (vim.env.REX_BLOCK or '') ~= ''
    and (vim.env.BROWSER or '') == '' and (vim.env.PLANNOTATOR_BROWSER or '') == '' then
    env.BROWSER = browser.opener
  end
  local ok = pcall(function()
    assert(vim.fn.writefile(plan.lines, file, 'b') == 0)
    vim.system({ browser.command, 'annotate', file, '--gate', '--json' },
      { cwd = root, env = env }, vim.schedule_wrap(function(proc)
        local valid, data = pcall(vim.json.decode, proc.stdout or '')
        if proc.code ~= 0 or not valid or type(data) ~= 'table' then
          finish({ label = 'Plan review failed' })
          return
        end
        local feedback = type(data.feedback) == 'string' and data.feedback or ''
        local approved = data.decision == 'approved'
        local changes = data.decision == 'annotated' and not data.nothingToSend and feedback:find('%S')
        finish({ label = approved and 'Approved' or changes and 'Changes requested' or 'No decision',
          feedback = feedback, decision = approved and 'approve' or changes and 'revise' or nil })
      end))
  end)
  if not ok then finish({ label = 'Cannot launch Plannotator' }) end
end
return M
