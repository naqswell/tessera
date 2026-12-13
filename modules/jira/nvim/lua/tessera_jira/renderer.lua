local M = {}
local ns = vim.api.nvim_create_namespace("tessera_jira")
local groups = {
  Title = "Title", Heading = "Title", Source = "Comment", Button = "Special",
  Disabled = "Comment", Key = "Identifier", Status = "DiagnosticInfo",
  Type = "Type", Muted = "Comment", Error = "DiagnosticError",
  MobileBorder = "FloatBorder", MobileButton = "Title",
}

function M.text(value)
  if value == nil or value == vim.NIL then return "" end
  if type(value) == "table" then
    if value.text then return M.text(value.text) end
    if type(value.content) == "table" then
      local parts = {}
      for _, child in ipairs(value.content) do parts[#parts + 1] = M.text(child) end
      return table.concat(parts, " ")
    end
    return vim.json.encode(value)
  end
  return (tostring(value):gsub("[%z\1-\31\127]", " "))
end

local function paragraphs(value)
  if type(value) ~= "string" then return { M.text(value) } end
  local cleaned = value:gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("[%z\1-\9\11-\31\127]", " ")
  return vim.split(cleaned, "\n", { plain = true, trimempty = false })
end

local function field_name(value)
  return M.text(type(value) == "table" and value.name or value)
end

function M.draw(s, controls, integrations)
  for name, link in pairs(groups) do
    vim.api.nvim_set_hl(0, "TesseraJira" .. name, { default = true, link = link })
  end
  local width = vim.api.nvim_win_get_width(s.win)
  local short = vim.o.lines <= 16
  local lines, highlights, rows, anchors, anchor_rows = {}, {}, {}, {}, {}
  local scope, counts = "header", {}
  local previous_anchors = s.anchors or {}
  local cursor = vim.api.nvim_win_get_cursor(s.win)
  local view = vim.api.nvim_win_call(s.win, vim.fn.winsaveview)
  local previous_lines = vim.api.nvim_buf_get_lines(s.buf, 0, -1, false)
  local previous_mode = s.rendered_mode
  local screen = s.comments_view and "comments" or s.mode
  local simple = s.simple and (s.mode == "list" or s.mode == "issue")
  local previous_key = s.rows and s.rows[cursor[1]]
  local function mark(row, first, last, group)
    if last > first then highlights[#highlights + 1] = { row, first, last, group } end
  end
  local function anchor_line(anchor)
    counts[scope] = (counts[scope] or 0) + 1
    anchor = anchor or scope .. ":" .. counts[scope]
    anchors[#lines], anchor_rows[anchor] = anchor, #lines
  end
  local function add(value, group, key, anchor)
    lines[#lines + 1] = value == "" and "" or "  " .. value
    anchor_line(anchor)
    if group then mark(#lines, 2, #lines[#lines], group) end
    if key then rows[#lines] = key end
    return #lines
  end
  local function body(value)
    for _, line in ipairs(paragraphs(value)) do add(line) end
  end
  local function issue(value)
    scope = "issue:" .. M.text(value.key)
    local fields = type(value.fields) == "table" and value.fields or {}
    add(M.text(value.key), "Key")
    add(M.text(fields.summary), "Heading")
    add("Status: " .. field_name(fields.status), "Status")
    if fields.issuetype then add("Type: " .. field_name(fields.issuetype), "Type") end
    if not simple or s.details then
      if fields.created then add("Created: " .. M.text(fields.created), "Muted") end
      if fields.updated then add("Updated: " .. M.text(fields.updated), "Muted") end
    end
    add("")
    add("Description:", "Heading")
    body(fields.description)
  end
  local function comments(context)
    add("Comments (" .. #context.comments .. ")", "Heading")
    add("")
    for index, comment in ipairs(context.comments) do
      scope = "comment:" .. index
      local author = M.text(type(comment.author) == "table" and comment.author.displayName or "")
      local date = M.text(comment.created)
      if author == "" then author = "Comment " .. index end
      add(author .. (date ~= "" and " · " .. date or ""), "Muted")
      body(comment.body)
      add("")
    end
  end
  if simple and not s.details then
    add(M.text(vim.fs.basename(s.root)) .. " · " .. M.text(s.profile.source_id), "Source")
  else
    add("Jira · " .. M.text(vim.fs.basename(s.root)), "Title")
    add("Source: " .. M.text(s.profile.source_id), "Source")
    if not short then add("") end
  end
  scope = "status"
  if s.status and s.status ~= "Ready" and not (simple and s.loading and s.kit)
    and not (s.mode == "context" and s.status == "Saved locally — not sent") then
    add(s.status, s.status:match("^Error:") and "Error" or "Status")
    add("")
  end
  if s.details then
    scope = "details"
    add("Panel details", "Heading")
    add("Project: " .. M.text(s.root))
    add("Profile: " .. M.text(s.profile_name))
    add("JQL: " .. M.text(s.jql))
    add("Keys: Enter open · / search · r refresh · n next · b back · p prepare · q close · ? details", "Muted")
    if s.profile.handoff then add("d draft (prepared context only)", "Muted") end
    add("Muted controls are unavailable. Next uses the server's next page.", "Muted")
    add("")
  end
  local body_start = #lines + 1
  if s.comments_view then
    scope = "comments:" .. M.text(s.selected)
    add(M.text(s.selected), "Key")
    if s.comments_view.comments then
      comments(s.comments_view)
      if #s.comments_view.comments == 0 then add("No comments yet.", "Muted") end
    elseif s.loading then add("Reading comments…", "Muted") end
  elseif s.mode == "list" then
    scope = "list:header"
    if s.page then
      local count, start = #s.page.issues, s.page.start_at
      local range = count == 0 and "0 issues" or string.format("Issues %d–%d", start + 1, start + count)
      if type(s.page.total) == "number" then range = range .. " of " .. s.page.total end
      add(simple and range or "Page " .. (#s.history + 1) .. " · " .. range, "Heading")
      if not simple then
        if type(s.page.next_start_at) == "number" then add("More results · Next", "Muted")
        elseif not short then add("No next page", "Muted") end
      end
      if not short then add("") end
      for _, entry in ipairs(s.page.issues) do
        scope = "card:" .. entry.key
        local fields = type(entry.fields) == "table" and entry.fields or {}
        local key, status, kind = M.text(entry.key), field_name(fields.status), field_name(fields.issuetype)
        local row = add(key, "Key", entry.key, scope .. ":key")
        local metadata = {}
        if status ~= "" then metadata[#metadata + 1] = { status, "Status" } end
        if kind ~= "" then metadata[#metadata + 1] = { kind, "Type" } end
        for _, part in ipairs(metadata) do
          if vim.fn.strdisplaywidth(lines[row] .. " · " .. part[1]) <= width - 2 then
            local first = #lines[row] + #" · "
            lines[row] = lines[row] .. " · " .. part[1]
            mark(row, first, #lines[row], part[2])
          else
            row = add(part[1], part[2], entry.key, scope .. ":" .. part[2])
          end
        end
        add(M.text(fields.summary), nil, entry.key, scope .. ":title")
        add("", nil, nil, scope .. ":space")
      end
      if count == 0 then add("No issues found.", "Muted") end
    end
  elseif s.mode == "draft" or s.mode == "submission" then
    scope = s.mode .. ":chrome"
    local entry = s.mode == "submission" and s.delivery.active or nil
    local draft = entry and entry.draft or s.draft
    if draft.project_instruction then
      local context = entry and entry.context or s.context
      add(M.text(context.issue.key) .. " · " .. #context.comments .. " comments", "Key")
      if entry then
        add("To: " .. M.text(entry.data.target.host), "Status")
        add(M.text(entry.data.target.session))
      elseif s.delivery and s.delivery.drafts[draft.draft_path] then
        add("Submission: " .. s.delivery.drafts[draft.draft_path].status .. " · Status", "Status")
      else
        add(s.profile.delivery and "Prepare send checks the session." or "Local only · no delivery configured", "Status")
      end
      add("Instruction", "Heading")
      body(draft.project_instruction)
      add("Project: " .. M.text(draft.destination), "Source")
      if entry then add("Send queues this task and resumes the session.", "Muted") end
      add("")
      issue(context.issue)
      add("")
      comments(context)
      scope = s.mode .. ":evidence"
    end
    local preview = integrations[s.mode](s, M.text)
    local exact, preview_line = false, 0
    for _, line in ipairs(preview) do
      if exact then
        lines[#lines + 1] = line -- Exact message bytes, without presentation padding.
        preview_line = preview_line + 1
        anchor_line(s.mode .. ":preview:" .. preview_line)
      else
        add(line, line:match("^Exact .+ preview:$") and "Heading" or nil)
      end
      if line:match("^Exact .+ preview:$") then exact = true end
    end
  elseif s.mode == "context" then
    scope = "context:header"
    add("Saved locally — not sent", "Status")
    add("")
    issue(s.context.issue)
    scope = "context:comments"
    add("")
    comments(s.context)
    scope = "context:coverage"
    add("Coverage: issue and all comments. Excludes linked issue bodies, history and attachment contents.", "Muted")
    add("Collection is not an atomic upstream snapshot.", "Muted")
    add("Snapshot: " .. M.text(s.snapshot), "Muted")
  elseif s.detail then
    issue(s.detail)
    add("")
    if simple and not s.details then
      add(s.start_task and "Start task previews a new branch and worktree."
        or s.profile.project_handoff and "To agent prepares a local draft. Nothing is sent."
        or "Prepare saves the issue and comments locally.", "Muted")
    else
      if s.profile.project_handoff then
        add("To agent saves an instruction and all comments for this project. Nothing is sent.", "Muted")
      end
      add("Prepare saves complete issue/comment context locally.", "Muted")
    end
  end
  s.layout = (s.layout or 0) + 1
  s.rendered_mode = screen
  s.rows, s.controls = rows, controls
  s.anchors = anchors
  vim.api.nvim_buf_clear_namespace(s.buf, ns, 0, -1)
  vim.bo[s.buf].modifiable = true
  vim.api.nvim_buf_set_lines(s.buf, 0, -1, false, lines)
  vim.bo[s.buf].modifiable = false
  for _, item in ipairs(highlights) do
    vim.api.nvim_buf_set_extmark(s.buf, ns, item[1] - 1, item[2], {
      end_col = item[3], hl_group = "TesseraJira" .. item[4],
    })
  end
  local function matching_line(old_row)
    if previous_anchors[old_row] and anchor_rows[previous_anchors[old_row]] then
      return anchor_rows[previous_anchors[old_row]]
    end
    local value = previous_lines[old_row]
    if not value then return nil end
    local occurrence = 0
    for row = 1, old_row do if previous_lines[row] == value then occurrence = occurrence + 1 end end
    for row, line in ipairs(lines) do
      if line == value then
        occurrence = occurrence - 1
        if occurrence == 0 then return row end
      end
    end
  end
  local next_cursor = matching_line(cursor[1])
  local next_top = matching_line(view.topline)
  if previous_mode ~= screen then
    vim.api.nvim_win_set_cursor(s.win, { math.min(body_start, #lines), 0 })
  elseif next_cursor then
    view.lnum, view.col = next_cursor, math.min(cursor[2], #lines[next_cursor])
    view.topline = next_top or math.max(1, next_cursor - (cursor[1] - view.topline))
    vim.api.nvim_win_call(s.win, function() vim.fn.winrestview(view) end)
  elseif previous_key then
    for row = 1, #lines do
      if rows[row] == previous_key then
        vim.api.nvim_win_set_cursor(s.win, { row, 2 })
        break
      end
    end
  end
end

return M
