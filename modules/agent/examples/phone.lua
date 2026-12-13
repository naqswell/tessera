-- Isolated demo only, before Agent setup. No transport or Inbox binding.
return function(payment, profile)
  local function snapshot(root)
    if root ~= payment and root ~= profile then return end
    local waiting = root == payment
    local to = { host = 'Demo', session = waiting and 'Checkout' or 'Profile' }
    local turn = { host = to.host, session = to.session, id = 'demo-turn',
      status = waiting and 'running' or 'completed',
      files = { { additions = waiting and 4 or 1, deletions = waiting and 2 or 1 } } }
    return { worktree = root, assigned = to, iterations = { turn },
      last_message = { host = to.host, session = to.session, turn = turn.id,
        body = waiting and 'How should I handle zero quantity?\n\nMissing quantities default to one. I can keep an explicit zero or reject it at checkout.'
          or 'Profile update ready for review.\n\nMissing names now display as Guest. Existing names are unchanged.' } }
  end
  package.loaded['tessera_agent.runtime'] = { new = function()
    return { read = function(root, done)
      vim.schedule(function() done(snapshot(root), true) end)
    end }
  end }
  return function(root, to)
    if root == payment and to.host == 'Demo' and to.session == 'Checkout' then
      return { worktree = root, host = to.host, session = to.session, status = 'waiting' }
    end
  end
end
