-- Byte transport validation only; no Git, rendering, persistence or delivery.
local M = { MAX_BYTES = 16 * 1024 * 1024, VERSION = 1 }
local function utf8(text)
  local i, n = 1, #text
  while i <= n do
    local a = text:byte(i)
    local count, low, high
    if a < 0x80 then count = 1
    elseif a >= 0xc2 and a <= 0xdf then count, low, high = 2, 0x80, 0xbf
    elseif a >= 0xe0 and a <= 0xef then
      count, low, high = 3, a == 0xe0 and 0xa0 or 0x80, a == 0xed and 0x9f or 0xbf
    elseif a >= 0xf0 and a <= 0xf4 then
      count, low, high = 4, a == 0xf0 and 0x90 or 0x80, a == 0xf4 and 0x8f or 0xbf
    else return false end
    if i + count - 1 > n then return false end
    if count > 1 then
      local b = text:byte(i + 1)
      if b < low or b > high then return false end
      for j = i + 2, i + count - 1 do
        local c = text:byte(j)
        if c < 0x80 or c > 0xbf then return false end
      end
    end
    i = i + count
  end
  return true
end
function M.describe(bytes)
  if type(bytes) ~= 'string' then return nil, 'Complete original patch bytes are unavailable' end
  if #bytes > M.MAX_BYTES then return nil, 'Patch exceeds the 16 MiB transport limit' end
  if bytes:find('%z') then return nil, 'NUL is unsupported in patch transport' end
  if not utf8(bytes) then return nil, 'Patch transport requires valid UTF-8' end
  if ('\n' .. bytes):find('\nGIT binary patch', 1, true)
    or ('\n' .. bytes):find('\nBinary files ') then return nil, 'Binary patch transport is unsupported' end
  if ('\n' .. bytes):find('\ndiff --cc ', 1, true) or ('\n' .. bytes):find('\ndiff --combined ', 1, true)
    or ('\n' .. bytes):find('\n@@@', 1, true) then return nil, 'Combined diff transport is unsupported' end
  return { version = 1, kind = 'patch', format = 'git-unified', encoding = 'utf-8',
    scope = 'comparison', bytes = #bytes, sha256 = vim.fn.sha256(bytes) }
end
return M
