-- PR review, commit by commit. In a review: ]r / [r step commits, gC toggles
-- the commit list, c comments, s suggests, - marks a file reviewed.
-- <leader>p is the PR prefix, so yank history moves to <leader>y.
return {
  {
    "emrearmagan/atlas.nvim",
    cmd = "Atlas",
    keys = {
      { "<leader>pr", "<cmd>Atlas review<cr>", desc = "Review a PR" },
      { "<leader>pl", "<cmd>Atlas pulls<cr>", desc = "List PRs" },
    },
    opts = {
      -- Providers are opt-in: without this table every repo is "not supported".
      providers = { github = {} },
      -- lsp: the new side is a worktree at the PR head (<cache>/atlas/worktrees/<repo>/pr-<n>),
      -- so jdtls attaches. Each PR gets its own jdtls workspace: the first open imports Maven.
      pulls = { diff = { lsp = { enabled = true }, explorer = { commits = { hidden = false } } } },
    },
    config = function(_, opts)
      require("atlas").setup(opts)
      -- ponytail: patches atlas internals so a single-commit view gets LSP, as fude does. Stock
      -- atlas keeps the worktree at the PR head and drops LSP in commit views (Session:head_worktree).
      -- This checks the worktree out at the shown commit. Breaks if atlas renames these; the guard
      -- then falls back to stock atlas. Upgrade path: an upstream option.
      local ok, Session = pcall(require, "atlas.pulls.diff.session")
      if not (ok and Session.show_commits and Session.head_worktree) then
        return vim.notify("atlas: commit LSP patch skipped, internals changed", vim.log.levels.WARN)
      end
      local show_commits = Session.show_commits
      function Session:show_commits(from, to, on_done)
        local root = self.worktree_root
        if root then
          local rev = to and to.hash or self.full_range.head_revision
          local res = vim.system({ "git", "-C", root, "checkout", "--detach", "--quiet", rev }):wait()
          if res.code == 0 then
            self.worktree_rev = rev
            for _, buf in ipairs(vim.api.nvim_list_bufs()) do
              if vim.api.nvim_buf_is_loaded(buf) and vim.startswith(vim.api.nvim_buf_get_name(buf), root .. "/") then
                vim.cmd.checktime(buf)
              end
            end
          else
            vim.notify("atlas: worktree checkout failed, no LSP here\n" .. (res.stderr or ""), vim.log.levels.WARN)
          end
        end
        return show_commits(self, from, to, on_done)
      end
      -- Real files only while the worktree matches what is shown; else atlas's own read-only buffer.
      function Session:head_worktree()
        local at = self.worktree_rev or (self.full_range and self.full_range.head_revision)
        if at == self.range.head_revision then
          return self.worktree_root
        end
      end
    end,
  },
  {
    "gbprod/yanky.nvim",
    keys = {
      { "<leader>p", false, mode = { "n", "x" } },
      { "<leader>y", function() Snacks.picker.yanky() end, mode = { "n", "x" }, desc = "Open Yank History" },
    },
  },
  { "folke/which-key.nvim", opts = { spec = { { "<leader>p", group = "pr review" } } } },
}
