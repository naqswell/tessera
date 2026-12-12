-- A presentation of observed review evidence, never permission to write Git.
local M = {}

function M.lines(data, turns, add)
  local git, notes, checks = data.git, data.notes, data.checks
  local blocker, unknown, clean
  local function block(reason) blocker = blocker or reason end
  local function unavailable() unknown = true end
  local staged = 'Git unavailable'
  if git then
    if git.conflicts > 0 then
      block('Resolve Git conflicts')
      staged = git.conflicts .. ' conflicts'
    elseif git.staged == 0 then
      clean = git.working + git.untracked + git.unsaved == 0
      if not clean then block('Nothing staged') end
      staged = git.working + git.untracked > 0 and 'Select files in Prepare commit' or 'No files to commit'
    elseif not git.index then
      unavailable()
      staged = git.head == '(initial)' and 'First commit · view unverified' or 'Staged view unavailable'
    else
      local viewed = require('tessera_review.viewed').count(git.index)
      staged = ('%d/%d viewed for commit'):format(viewed, git.staged)
      if viewed < git.staged then block('Review staged files') end
    end
    if git.unsaved > 0 then block('Save edited buffers') end
    if git.working > 0 then block('Check unstaged edits') end
    if git.untracked > 0 then block('Check untracked files') end
    if git.branch == '(detached)' then block('Check detached HEAD') end
  else unavailable() end
  add('staged', 'Staged', staged, git and git.staged > 0 and git.conflicts == 0)
  local draft_text = 'Drafts unavailable'
  if notes and vim.islist(notes.pending) then
    local drafts, sending = 0, 0
    for _, item in ipairs(notes.drafts) do
      if item.status == 'draft' then drafts = drafts + 1
      elseif item.status == 'sending' then sending = sending + 1
      else unavailable() end
    end
    local pending = #notes.pending
    if pending > 0 or sending > 0 then block('Check pending delivery') end
    if drafts > 0 then block('Review unsent drafts') end
    draft_text = ('%d unsent · %d pending'):format(drafts, pending)
    if pending == 0 and sending > 0 then draft_text = 'Delivery status unknown'; unavailable() end
  else unavailable() end
  add('drafts', 'Drafts', draft_text, true)
  local findings = 'Checks unavailable'
  if checks then
    local open, waiting, fixed = 0, 0, 0
    for _, item in ipairs(checks.items) do
      if item.decision == 'fixed' and require('tessera_review.checks').valid(item)
        and item.location ~= 'unavailable' then fixed = fixed + 1
      elseif item.decision == 'open' then open = open + 1
      else waiting = waiting + 1 end
    end
    if open + waiting > 0 then block('Check review findings') end
    findings = ('%d open · %d to check · %d fixed'):format(open, waiting, fixed)
  else unavailable() end
  add('checks', 'Check fixes', findings, checks ~= nil)
  if git then
    add('working', 'Changes', ('%d unstaged · %d untracked'):format(git.working, git.untracked),
      git.working > 0 and git.conflicts == 0)
    if git.unsaved > 0 then add(nil, 'Unsaved buffers', tostring(git.unsaved)) end
    add(nil, 'Branch', vim.fn.strtrans(git.branch))
  end
  if turns then
    if not data.turn or (type(data.turn.current) ~= 'table' and data.turn.current ~= vim.NIL) then
      unavailable()
      add(nil, 'Last Turn', 'Activity unavailable')
    elseif type(data.turn.current) == 'table' then
      block('Iteration in progress')
      add(nil, 'Last Turn', 'Iteration in progress')
    end
  end
  local title = unknown and 'Check incomplete' or blocker and 'Needs attention' or 'Ready for commit review'
  if clean and not unknown and not blocker then
    return 'Working tree clean', 'No changes to commit'
  end
  return title, blocker or (unknown and 'Refresh to verify' or 'No review blockers found')
end

return M
