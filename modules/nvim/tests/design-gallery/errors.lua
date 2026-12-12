-- Observe native errors without replacing scheduled callbacks or UI behavior.
local M = { events = {}, phase = 'startup' }
function M.record(source, text)
  local event = { source = source, text = text, phase = M.phase }
  event.classification = 'unexpected-error'
  M.events[#M.events + 1] = event
  M.flush()
end
function M.flush()
  if vim.env.TESSERA_GALLERY_OUTPUT then
    vim.fn.writefile({ vim.json.encode(M.events) }, vim.env.TESSERA_GALLERY_OUTPUT .. '/ui-errors.json')
  end
end
function M.install()
  vim.ui_attach(vim.api.nvim_create_namespace('GalleryErrorObserver'), { ext_messages = true },
    function(event, kind, content)
      if event == 'msg_show' and (kind == 'emsg' or kind == 'echoerr' or kind == 'lua_error') then
        local text = {}
        for _, chunk in ipairs(content or {}) do text[#text + 1] = chunk[2] end
        -- Fast-event-safe collection; flush at the next command boundary.
        local message, phase = table.concat(text), M.phase
        vim.schedule(function()
          local current = M.phase
          M.phase = phase; M.record('msg_show:' .. kind, message); M.phase = current
        end)
      end
    end)
  local notify = vim.notify
  vim.notify = function(message, level, opts)
    if level == vim.log.levels.ERROR then M.record('notify', tostring(message)) end
    return notify(message, level, opts)
  end
  vim.api.nvim_create_autocmd('VimLeavePre', { callback = M.flush })
  M.flush()
end
return M
