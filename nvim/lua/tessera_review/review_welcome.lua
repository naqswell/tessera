local M = {}
function M.close() if M.reader then M.reader:close(); M.reader = nil end end
function M.show(root, revisions, comparison, opts)
  opts = opts or {}
  M.close()
  M.reader = require('tessera_review.panel').open({
    id = 'review-welcome', label = 'Review', origin = opts.origin, source = { root = root, revisions = revisions },
    lines = { 'Review · ' .. (comparison or 'Working changes'), root, '',
      opts.reason or 'No saved changes in this comparison.',
      '', 'Choose another comparison explicitly.',
      'Browser comments stay in native Plannotator.',
      'Editor drafts are independent; saving never sends.',
      'Sending uses the explicitly assigned worktree recipient.' },
    actions = { { id = 'comparison', label = 'Choose comparison', run = function()
      require('tessera_review').choose_comparison({ root = root, revisions = vim.deepcopy(revisions) })
    end } },
  })
end
function M.explain(root, opts) M.show(root, {}, opts.comparison, opts) end
return M
