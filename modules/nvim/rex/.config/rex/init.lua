local keys = {
  ['cmd+c'] = '\27[99;9u', ['cmd+x'] = '\27[120;9u',
  ['cmd+v'] = '\27[118;9u', ['cmd+a'] = '\27[97;9u',
  ['cmd+s'] = '\27[115;9u', ['cmd+w'] = '\27[119;9u',
  ['cmd+n'] = '\27[110;9u', ['cmd+t'] = '\27[116;9u',
  ['cmd+o'] = '\27[111;9u', ['cmd+p'] = '\27[112;9u',
  ['cmd+f'] = '\27[102;9u', ['cmd+shift+f'] = '\27[102;10u',
  ['cmd+g'] = '\27[103;9u', ['cmd+shift+g'] = '\27[103;10u',
  ['cmd+z'] = '\27[122;9u', ['cmd+shift+z'] = '\27[122;10u',
  ['cmd+b'] = '\27[98;9u',
  ['cmd+shift+s'] = '\27[115;10u',
  ['cmd+['] = '\27[91;9u', ['cmd+]'] = '\27[93;9u',
  ['cmd+shift+['] = '\27[91;10u', ['cmd+shift+]'] = '\27[93;10u',
  ['cmd+left'] = '\27[1;9D', ['cmd+right'] = '\27[1;9C',
  ['cmd+up'] = '\27[1;9A', ['cmd+down'] = '\27[1;9B',
  ['cmd+backspace'] = '\27[127;9u',
  ['alt+left'] = '\27[1;3D', ['alt+right'] = '\27[1;3C',
  ['alt+backspace'] = '\27[127;3u',
  ['cmd+shift+left'] = '\27[1;10D', ['cmd+shift+right'] = '\27[1;10C',
  ['cmd+shift+up'] = '\27[1;10A', ['cmd+shift+down'] = '\27[1;10B',
  ['alt+shift+left'] = '\27[1;4D', ['alt+shift+right'] = '\27[1;4C',
}

local clipboard_actions = { ['cmd+c'] = 'pane.copy', ['cmd+v'] = 'pane.paste' }

for key, data in pairs(keys) do
  local bytes = data
  local clipboard_action = clipboard_actions[key]
  local function handle_key()
    local proc = rex.block.call('com.superlogical.terminal', 'process', {})
    if not proc or not proc.foreground or proc.foreground.name ~= 'nvim' then
      if not clipboard_action then return false end
      rex.client.queue(clipboard_action)
      return true
    end
    rex.block.call('com.superlogical.terminal', 'write', { data = bytes })
    return true
  end
  if clipboard_action then
    local name = clipboard_action == 'pane.copy' and 'nvim_copy' or 'nvim_paste'
    rex.action{
      name = name,
      title = clipboard_action == 'pane.copy' and 'Copy' or 'Paste',
      run = handle_key,
    }
    rex.bind(key, name)
  else
    rex.bind(key, handle_key)
  end
end
