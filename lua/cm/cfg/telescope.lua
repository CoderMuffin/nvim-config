local telescope = require('telescope')
local actions = require('telescope.actions')
local pickers = require("telescope.pickers")
local finders = require("telescope.finders")
local previewers = require("telescope.previewers")
local make_entry = require("telescope.make_entry")
local builtin = require("telescope.builtin")
local Job = require("plenary.job")

telescope.setup {
  extensions = { workspaces = {} },
  defaults = {
    file_ignore_patterns = { ".git" },
    mappings = {
      i = {
        ['<C-u>'] = false,
        ['<C-d>'] = actions.delete_buffer,
      },
      n = {
        ['<C-c>'] = actions.close,
        ['<C-d>'] = actions.delete_buffer,
      }
    },
  },
}

local conf = require("telescope.config").values

local function fast_combined_picker(opts)
  opts = opts or {}
  local entry_maker = opts.entry_maker or make_entry.gen_from_file(opts)

  -- 1. Seed results with open buffer paths
  local results = {}
  local is_buffer = {}

  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buflisted then
      local name = vim.api.nvim_buf_get_name(buf)
      if name ~= "" then
        local relative = vim.fn.fnamemodify(name, ":~:.")
        table.insert(results, relative)
        is_buffer[relative] = true
      end
    end
  end

  -- 2. Build command array based on available tools
  local cmd = (function()
    if vim.fn.executable("rg") == 1 then
      return { "rg", "--files", "--hidden", "--glob", "!.git/*" }
    elseif vim.fn.isdirectory(".git") == 1 then
      return { "git", "ls-files", "--cached", "--others", "--exclude-standard" }
    else
      return { "find", ".", "-type", "f" }
    end
  end)()

  -- 3. Dynamic finder referencing the live results table
  local finder = finders.new_dynamic({
    fn = function() return results end,
    entry_maker = entry_maker,
  })

  -- 4. Custom sorter boosting buffer entries
  local sorter = conf.file_sorter(opts)
  local base_scoring_function = sorter.scoring_function

  sorter.scoring_function = function(self, prompt, line, entry)
    local base_score = base_scoring_function(self, prompt, line, entry)
    if base_score == -1 then return -1 end
    return is_buffer[entry.value] and (base_score / 100) or base_score
  end

  local file_previewer = conf.file_previewer(opts)
  local previewer = previewers.new_buffer_previewer({
    title = "Preview",
    define_preview = function(self, entry, status)
      local file_path = entry.value

      -- 1. Check for loaded buffer
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) then
          local name = vim.api.nvim_buf_get_name(buf)
          local relative = vim.fn.fnamemodify(name, ":~:.")
          if relative == file_path or name == file_path then
            -- Mirror open buffer lines & filetype into preview window
            local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
            vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, lines)
            local ft = vim.bo[buf].filetype
            if ft and ft ~= "" then
              vim.bo[self.state.bufnr].filetype = ft
            end
            return
          end
        end
      end

      -- 2. Fall back to Telescope's standard built-in file previewer logic
      file_previewer:preview(entry, status)
    end,
  })

  -- 5. Construct and show picker
  local picker = pickers.new(opts, {
    prompt_title = "Buffers and files",
    finder = finder,
    sorter = sorter,
    previewer = previewer
  })

  picker:find()

  -- 6. Asynchronously spawn process via vim.uv
  local uv = vim.uv or vim.loop
  local stdout = uv.new_pipe(false)

  local handle
  handle = uv.spawn(cmd[1], {
    args = { unpack(cmd, 2) },
    stdio = { nil, stdout, nil },
  }, function()
    stdout:close()
    if handle then handle:close() end
  end)

  uv.read_start(stdout, function(err, data)
    assert(not err, err)
    if data then
      for line in data:gmatch("[^\r\n]+") do
        local clean = line:gsub("^%./", "")
        if not is_buffer[clean] then
          table.insert(results, clean)
        end
      end

      vim.schedule(function()
        if picker and type(picker.bufnr) == "number" and vim.api.nvim_buf_is_valid(picker.bufnr) then
          picker:refresh(finder, { reset_prompt = false })
        end
      end)
    end
  end)
end

vim.keymap.set("n", "<leader><space>", fast_combined_picker, { desc = "Find buffers and files" })

-- try load fzf
pcall(telescope.load_extension, 'fzf')
telescope.load_extension('workspaces')

-- See `:help telescope.builtin`
vim.keymap.set('n', '<leader>?', builtin.oldfiles, { desc = '[?] Find recently opened files' })
vim.keymap.set('n', '<leader>/', function()
  -- You can pass additional configuration to telescope to change theme, layout, etc.
  builtin.current_buffer_fuzzy_find(require('telescope.themes').get_dropdown())
end, { desc = '[/] Fuzzily search in current buffer' })
