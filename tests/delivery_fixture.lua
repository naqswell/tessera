-- Synthetic HTTP peer for editor composition; never connects to a real service.
local M = {}

function M.start(destination, assignment_path)
  local uv = vim.uv
  local session = "ses_composed_fixture"
  local target = { host = "opencode", session = session }
  local binding = { version = 1, worktree = destination, to = target }
  local assignment = vim.json.encode({ worktree = destination, current = binding, candidates = {} })
  local quoted = "'" .. assignment:gsub("'", "'\\''") .. "'"
  vim.fn.writefile({
    "#!/bin/sh",
    '[ "$#" = 2 ] && [ "$1" = agent ] && [ "$2" = --json ] || exit 2',
    "printf '%s\\n' " .. quoted,
  }, assignment_path)
  assert(uv.fs_chmod(assignment_path, 448))
  local server = assert(uv.new_tcp())
  assert(server:bind("127.0.0.1", 0))
  local peers, posts, errors, accepted = {}, {}, {}, {}
  local function close(peer)
    peers[peer] = nil
    if not peer:is_closing() then peer:close() end
  end
  local function respond(peer, status, value)
    local body = vim.json.encode(value)
    peer:write("HTTP/1.1 " .. status .. "\r\nContent-Type: application/json\r\nContent-Length: "
      .. #body .. "\r\nConnection: close\r\n\r\n" .. body, function() close(peer) end)
  end
  assert(server:listen(16, function(err)
    if err then errors[#errors + 1] = err; return end
    local peer = assert(uv.new_tcp())
    assert(server:accept(peer))
    peers[peer] = true
    local buffer, finished = "", false
    peer:read_start(function(read_error, bytes)
      if read_error then errors[#errors + 1] = read_error; close(peer); return end
      if not bytes then close(peer); return end
      buffer = buffer .. bytes
      if #buffer > 10 * 1024 * 1024 then errors[#errors + 1] = "Oversize fixture request"; close(peer); return end
      local _, boundary = buffer:find("\r\n\r\n", 1, true)
      if not boundary or finished then return end
      local headers = buffer:sub(1, boundary):lower()
      local length = tonumber(headers:match("content%-length:%s*(%d+)")) or 0
      if #buffer - boundary < length then return end
      finished = true
      peer:read_stop()
      -- Fixture-only password "fixture"; production credentials are never read.
      if not headers:find("authorization: basic b3blbmnvzgu6zml4dhvyzq==", 1, true) then
        respond(peer, "401 Unauthorized", { _tag = "UnauthorizedError", message = "Fixture authentication required" })
        return
      end
      local method, path = buffer:match("^(%u+) (%S+) HTTP/")
      if method == "GET" and path == "/api/session/" .. session then
        respond(peer, "200 OK", { data = { id = session, projectID = "fixture", location = { directory = destination } } })
      elseif method == "POST" and path == "/api/session/" .. session .. "/prompt" then
        local ok, body = pcall(vim.json.decode, buffer:sub(boundary + 1, boundary + length))
        if not ok then errors[#errors + 1] = "Malformed fixture POST"; close(peer); return end
        posts[#posts + 1] = body
        if body.delivery ~= "queue" or body.resume ~= true or type(body.id) ~= "string"
          or not body.id:match("^msg_") or type(body.text) ~= "string" then
          errors[#errors + 1] = "Unexpected fixture prompt"
          respond(peer, "400 Bad Request", { _tag = "InvalidRequestError", message = "Invalid fixture prompt" })
          return
        end
        accepted[body.id] = accepted[body.id] or {
          id = body.id, sessionID = session, type = "user",
          time = { created = 1797033600000 }, payload = { text = body.text }, delivery = "queue",
        }
        if #posts == 1 then
          close(peer) -- Accepted remotely, but acknowledgment is deliberately lost.
        else
          respond(peer, "200 OK", { data = accepted[body.id] })
        end
      else
        errors[#errors + 1] = "Unexpected route: " .. tostring(method) .. " " .. tostring(path)
        respond(peer, "404 Not Found", { _tag = "SessionNotFoundError", sessionID = session, message = "Fixture route missing" })
      end
    end)
  end))
  return {
    url = "http://127.0.0.1:" .. server:getsockname().port,
    posts = posts,
    errors = errors,
    close = function()
      for peer in pairs(peers) do close(peer) end
      if not server:is_closing() then server:close() end
    end,
  }
end

return M
