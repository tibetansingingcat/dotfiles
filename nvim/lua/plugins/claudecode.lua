-- <leader>ae (visual): ask the Claude terminal to explain the selected lines. The code goes in
-- the prompt, so it also works on atlas's read-only diff buffers, which are not files on disk.
local function where(name, first, last)
  local rev, path = name:match("^atlas%-diff://%d+/%d+/([^/]+)/(.+)$") -- atlas read-only side
  if not path then
    local root
    root, path = name:match("^(.*/atlas/worktrees/[^/]+/[^/]+)/(.+)$") -- atlas worktree side
    if root then
      local res = vim.system({ "git", "-C", root, "rev-parse", "--short", "HEAD" }, { text = true }):wait()
      rev = res.code == 0 and vim.trim(res.stdout) or nil
    end
  end
  path = path or vim.fn.fnamemodify(name, ":.")
  return ("%s:%d-%d%s"):format(path, first, last, rev and (" at commit " .. rev) or "")
end

local function explain_selection()
  local first, last = vim.fn.line("v"), vim.fn.line(".")
  if first > last then
    first, last = last, first
  end
  vim.cmd("normal! \27")
  local code = table.concat(vim.api.nvim_buf_get_lines(0, first - 1, last, false), "\n")
  local prompt = ("Explain these lines from %s. I am reviewing a pull request.\n```%s\n%s\n```"):format(
    where(vim.api.nvim_buf_get_name(0), first, last),
    vim.bo.filetype,
    code
  )

  local term = require("claudecode.terminal")
  local function send()
    term.send_to_terminal(prompt, { submit = true, focus = true })
  end
  if term.get_active_terminal_bufnr() then
    return send()
  end
  -- No Claude yet: start one and send when it connects (up to 20s).
  term.open()
  local timer, tries = vim.uv.new_timer(), 0
  timer:start(500, 500, vim.schedule_wrap(function()
    tries = tries + 1
    if require("claudecode").is_claude_connected() then
      timer:close()
      vim.defer_fn(send, 500) -- the prompt takes a moment after the connection
    elseif tries >= 40 then
      timer:close()
      vim.notify("Claude did not connect; selection not sent", vim.log.levels.WARN)
    end
  end))
end

return {
  {
    "coder/claudecode.nvim",
    keys = { { "<leader>ae", explain_selection, mode = "x", desc = "Explain selection" } },
  },
}
