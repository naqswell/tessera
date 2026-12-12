local M = {}
M.status = "Saved locally — not sent; compatible delivery adapter required."

function M.available(s)
  return s.profile.handoff ~= nil and s.mode == "context" and s.snapshot ~= nil
end

function M.editable(s)
  return s.mode == "draft" and s.draft and s.draft.project_instruction and s.snapshot == s.draft_snapshot
    and not (s.delivery and (s.delivery.busy or s.delivery.drafts[s.draft.draft_path]))
end

function M.begin(s, ui, project)
  local input = ui.input or vim.ui.input
  if not M.available(s) and not (project and M.editable(s)) then
    return
  end
  ui.cancel(s)
  local generation, epoch, mode = s.generation, s.handoff_epoch, s.mode
  local frozen = {
    snapshot_path = s.snapshot,
    origin_project = s.root,
    issue_key = s.context.issue.key,
  }
  local runner = vim.deepcopy(s.profile.handoff)
  local function current()
    return ui.valid(s) and s.generation == generation and (not project or
      (epoch == s.handoff_epoch and vim.api.nvim_get_current_tabpage() == s.tab
        and s.mode == mode and s.snapshot == frozen.snapshot_path and s.selected == frozen.issue_key))
  end
  local function fail(message)
    s.status = "Error: " .. message
    ui.render(s)
  end
  local destination_answered = false
  local function destination_chosen(destination)
    if not current() or destination_answered then
      return
    end
    destination_answered = true
    if destination == nil then
      return
    end
    if destination:sub(1, 1) ~= "/" then
      fail("Destination must be an existing absolute directory.")
      return
    end
    local canonical = vim.uv.fs_realpath(destination)
    local stat = canonical and vim.uv.fs_stat(canonical)
    if not stat or stat.type ~= "directory" then
      fail("Destination must be an existing absolute directory.")
      return
    end
    if project and canonical ~= frozen.origin_project then
      fail("Project path changed. Reopen Jira.")
      return
    end
    frozen.destination = canonical
    local instruction_answered = false
    local options = { prompt = "Instruction (saved locally, not sent): ", submit = "Save draft" }
    if project then
      options.prompt = frozen.issue_key .. " · Instruction"
      if s.instruction_snapshot == frozen.snapshot_path then options.default = s.instruction end
    end
    input(options, function(instruction)
      if not current() or instruction_answered then
        return
      end
      instruction_answered = true
      if instruction == nil then
        return
      end
      if not instruction:match("%S") then
        fail("Instruction must not be empty.")
        return
      end
      if project and vim.uv.fs_realpath(frozen.origin_project) ~= frozen.origin_project then
        fail("Project path changed. Reopen Jira.")
        return
      end
      frozen.instruction = instruction -- Preserve human input, including whitespace/language.
      if project then s.instruction_snapshot, s.instruction = frozen.snapshot_path, instruction end
      ui.request(s, "draft", frozen, function(data)
        assert(data.status == "saved_local", "Unsupported draft status")
        assert(type(data.draft_path) == "string" and data.draft_path:sub(1, 1) == "/",
          "Invalid draft path")
        assert(type(data.draft_id) == "string" and data.draft_id ~= "", "Invalid draft identity")
        assert(type(data.message) == "string", "Invalid draft preview")
        assert(data.destination == frozen.destination, "Draft destination identity mismatch")
        s.draft = vim.deepcopy(data)
        s.draft.project_instruction = project and instruction or nil
        s.draft_snapshot = frozen.snapshot_path
        s.mode = "draft"
        s.status = project and "Saved locally — not sent" or M.status
      end, runner)
    end)
  end
  if project then destination_chosen(s.root)
  else
    input({ prompt = "Proposed destination (existing absolute directory): ", completion = "dir", submit = "Next" },
      destination_chosen)
  end
end

function M.lines(s, label, notice)
  local lines = {
    notice or (s.draft.project_instruction and (s.profile.delivery and "Prepare send checks the assigned session."
      or "Local only — delivery is not configured.")) or M.status,
    "Draft: " .. label(s.draft.draft_path),
    "Proposed destination: " .. label(s.draft.destination),
    "Exact draft preview:",
  }
  -- Unlike reader labels, the preview is never sanitized or reformatted.
  vim.list_extend(lines, vim.split(s.draft.message, "\n", { plain = true, trimempty = false }))
  return lines
end

return M
