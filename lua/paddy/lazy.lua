local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
	vim.fn.system({
		"git",
		"clone",
		"--filter=blob:none",
		"https://github.com/folke/lazy.nvim.git",
		"--branch=stable",
		lazypath,
	})
end
vim.opt.rtp:prepend(lazypath)

local function open_diagram_viewer()
	Snacks.image.doc.at_cursor(function(src)
		if not src then
			vim.notify("Place the cursor inside an image or Mermaid block", vim.log.levels.WARN)
			return
		end

		local cache = vim.fn.stdpath("cache") .. "/mermaid-viewer"
		vim.fn.mkdir(cache, "p")
		local theme = vim.o.background == "light" and "neutral" or "dark"
		local content = table.concat(vim.fn.readfile(src), "\n")
		local digest = vim.fn.sha256(content .. theme .. "mermaid-viewer-v1"):sub(1, 16)
		local master_png = ("%s/%s.png"):format(cache, digest)
		local master_svg = ("%s/%s.svg"):format(cache, digest)

		vim.cmd.tabnew()
		local buf = vim.api.nvim_get_current_buf()
		vim.api.nvim_buf_set_name(buf, ("mermaid://diagram/%d"):format(buf))
		vim.bo[buf].buftype = "nofile"
		vim.bo[buf].bufhidden = "wipe"
		vim.bo[buf].swapfile = false
		vim.bo[buf].filetype = "image"
		vim.bo[buf].modifiable = false

		local state = {
			zoom = 1.0,
			pan_x = 0,
			pan_y = 0,
			generation = 0,
			outputs = {},
		}

		local function window()
			return vim.fn.bufwinid(buf)
		end

		local function valid()
			return vim.api.nvim_buf_is_valid(buf) and window() ~= -1
		end

		local function set_message(message)
			if not vim.api.nvim_buf_is_valid(buf) then
				return
			end
			vim.bo[buf].modifiable = true
			vim.api.nvim_buf_set_lines(buf, 0, -1, false, { message })
			vim.bo[buf].modifiable = false
		end

		local function set_winbar(status)
			local win = window()
			if win ~= -1 then
				local zoom = math.floor(state.zoom * 100 + 0.5)
				vim.wo[win].winbar = (" Mermaid  %d%%%%  |  +/- zoom  |  hjkl/arrows pan  |  0 fit  |  o vector  |  q close%s ")
					:format(zoom, status and ("  |  " .. status) or "")
			end
		end

		local function render()
			if not valid() or vim.fn.filereadable(master_png) ~= 1 then
				return
			end

			local win = window()
			local cells_w = vim.api.nvim_win_get_width(win)
			local cells_h = vim.api.nvim_win_get_height(win)
			local terminal = Snacks.image.terminal.size()
			local canvas_w = math.max(1, math.floor(cells_w * terminal.cell_width))
			local canvas_h = math.max(1, math.floor(cells_h * terminal.cell_height))
			local source = Snacks.image.util.dim(master_png)
			local fit = math.min(canvas_w / source.width, canvas_h / source.height)
			local display_w = math.max(1, math.floor(source.width * fit * state.zoom + 0.5))
			local display_h = math.max(1, math.floor(source.height * fit * state.zoom + 0.5))

			local max_x = math.max(0, (display_w - canvas_w) / 2)
			local max_y = math.max(0, (display_h - canvas_h) / 2)
			state.pan_x = math.max(-max_x, math.min(max_x, state.pan_x))
			state.pan_y = math.max(-max_y, math.min(max_y, state.pan_y))
			state.canvas_w = canvas_w
			state.canvas_h = canvas_h
			state.generation = state.generation + 1

			local generation = state.generation
			local output = ("%s/%s-%d-%d.png"):format(cache, digest, buf, generation)
			state.outputs[#state.outputs + 1] = output
			local x = math.floor((canvas_w - display_w) / 2 + state.pan_x)
			local y = math.floor((canvas_h - display_h) / 2 + state.pan_y)
			set_winbar("rendering")

			vim.system({
				"magick",
				"-size",
				("%dx%d"):format(canvas_w, canvas_h),
				"xc:none",
				"(",
				master_png,
				"-resize",
				("%dx%d!"):format(display_w, display_h),
				")",
				"-geometry",
				("%+d%+d"):format(x, y),
				"-composite",
				output,
			}, { text = true }, function(result)
				vim.schedule(function()
					if not valid() or generation ~= state.generation then
						vim.fn.delete(output)
						return
					end
					if result.code ~= 0 then
						set_message("ImageMagick failed: " .. vim.trim(result.stderr or "unknown error"))
						set_winbar("render failed")
						return
					end
					if state.placement then
						state.placement:close()
					end
					set_message("")
					state.placement = Snacks.image.placement.new(buf, output, {
						inline = false,
						width = cells_w,
						height = cells_h,
					})
					set_winbar()
				end)
			end)
		end

		local function zoom(multiplier)
			state.zoom = math.max(1, math.min(8, state.zoom * multiplier))
			render()
		end

		local function pan(x, y)
			state.pan_x = state.pan_x + x * (state.canvas_w or 1) * 0.2
			state.pan_y = state.pan_y + y * (state.canvas_h or 1) * 0.2
			render()
		end

		local function map(keys, callback, desc)
			for _, key in ipairs(type(keys) == "table" and keys or { keys }) do
				vim.keymap.set("n", key, callback, { buffer = buf, nowait = true, silent = true, desc = desc })
			end
		end

		map({ "+", "=" }, function()
			zoom(1.5)
		end, "Zoom in")
		map({ "-", "_" }, function()
			zoom(1 / 1.5)
		end, "Zoom out")
		map({ "h", "<Left>" }, function()
			pan(1, 0)
		end, "Pan left")
		map({ "l", "<Right>" }, function()
			pan(-1, 0)
		end, "Pan right")
		map({ "k", "<Up>" }, function()
			pan(0, 1)
		end, "Pan up")
		map({ "j", "<Down>" }, function()
			pan(0, -1)
		end, "Pan down")
		map("0", function()
			state.zoom, state.pan_x, state.pan_y = 1, 0, 0
			render()
		end, "Fit diagram")
		map("q", "<cmd>tabclose<cr>", "Close diagram")
		map("o", function()
			if vim.fn.filereadable(master_svg) == 1 then
				vim.ui.open(master_svg)
				return
			end
			set_winbar("rendering vector")
			vim.system({
				"mmdc",
				"-i",
				src,
				"-o",
				master_svg,
				"-b",
				"transparent",
				"-t",
				theme,
			}, { text = true }, function(result)
				vim.schedule(function()
					if result.code == 0 then
						vim.ui.open(master_svg)
						set_winbar()
					elseif valid() then
						vim.notify("Mermaid SVG render failed: " .. vim.trim(result.stderr or ""), vim.log.levels.ERROR)
						set_winbar("vector failed")
					end
				end)
			end)
		end, "Open vector diagram")

		local group = vim.api.nvim_create_augroup("paddy.mermaid.viewer." .. buf, { clear = true })
		vim.api.nvim_create_autocmd("VimResized", {
			group = group,
			callback = function()
				vim.defer_fn(render, 100)
			end,
		})
		vim.api.nvim_create_autocmd("BufWipeout", {
			group = group,
			buffer = buf,
			once = true,
			callback = function()
				for _, output in ipairs(state.outputs) do
					vim.fn.delete(output)
				end
				vim.schedule(function()
					pcall(vim.api.nvim_del_augroup_by_id, group)
				end)
			end,
		})

		set_message("Rendering high-resolution Mermaid diagram…")
		set_winbar("rendering source")
		if vim.fn.filereadable(master_png) == 1 then
			render()
			return
		end
		vim.system({
			"mmdc",
			"-i",
			src,
			"-o",
			master_png,
			"-b",
			"transparent",
			"-t",
			theme,
			"-s",
			"8",
		}, { text = true }, function(result)
			vim.schedule(function()
				if not valid() then
					return
				end
				if result.code == 0 then
					render()
				else
					set_message("Mermaid render failed: " .. vim.trim(result.stderr or "unknown error"))
					set_winbar("render failed")
				end
			end)
		end)
	end)
end

require("lazy").setup({

	-- Colorscheme (loads first)
	{
		"catppuccin/nvim",
		name = "catppuccin",
		priority = 1000,
		opts = { flavour = "mocha" },
		config = function(_, opts)
			require("catppuccin").setup(opts)
			vim.cmd.colorscheme("catppuccin")
		end,
	},

	-- Telescope
	{
		"nvim-telescope/telescope.nvim",
		version = "*",
		dependencies = {
			"nvim-lua/plenary.nvim",
			"smartpde/telescope-recent-files",
		},
		config = function()
			require("telescope").setup({
				defaults = {
					path_display = { "smart" },
					sorting_strategy = "ascending",
					layout_config = {
						horizontal = {
							prompt_position = "top",
							preview_width = 0.55,
						},
						vertical = {
							mirror = true,
						},
					},
					mappings = {
						i = {
							["<C-j>"] = "move_selection_next",
							["<C-k>"] = "move_selection_previous",
						},
					},
				},
				pickers = {
					find_files = { hidden = true },
					git_files = { show_untracked = true },
					buffers = {
						sort_mru = true,
						ignore_current_buffer = true,
					},
				},
			})
			require("telescope").load_extension("recent_files")
			local builtin = require("telescope.builtin")
			local extensions = require("telescope").extensions

			vim.keymap.set("n", "<leader><leader>", builtin.buffers, {})

			-- Document related
			vim.keymap.set("n", "<leader>do", builtin.lsp_document_symbols, {})
			vim.keymap.set("n", "<leader>dd", builtin.diagnostics, {})
			local method_opts = { symbols = { "method", "function" } }
			vim.keymap.set("n", "<leader>dm", function()
				builtin.lsp_document_symbols(method_opts)
			end)
			vim.keymap.set("n", "<leader>ds", builtin.current_buffer_fuzzy_find, {})
			local field_opts = { symbols = { "field", "variable", "object", "array", "constant" } }
			vim.keymap.set("n", "<leader>dv", function()
				builtin.lsp_document_symbols(field_opts)
			end)
			local class_opts = { symbols = { "interface", "class", "struct" } }
			vim.keymap.set("n", "<leader>dc", function()
				builtin.lsp_document_symbols(class_opts)
			end)

			-- Project related
			vim.keymap.set("n", "<leader>pf", builtin.find_files, {})
			vim.keymap.set("n", "<leader>po", builtin.lsp_dynamic_workspace_symbols, {})
			vim.keymap.set("n", "<leader>pj", function()
				builtin.jumplist({ show_line = false })
			end, {})
			vim.keymap.set("n", "<C-p>", builtin.git_files, {})
			vim.keymap.set("n", "<leader>pl", "<cmd>Telescope resume<CR>", {})
			vim.keymap.set("n", "<leader>ps", function()
				builtin.grep_string({ search = vim.fn.input("Grep > ") })
			end)
			vim.keymap.set("n", "<leader>pm", function()
				builtin.lsp_dynamic_workspace_symbols(method_opts)
			end, {})
			vim.keymap.set("n", "<leader>pv", function()
				builtin.lsp_dynamic_workspace_symbols(field_opts)
			end, {})
			vim.keymap.set("n", "<leader>pc", function()
				builtin.lsp_dynamic_workspace_symbols(class_opts)
			end, {})

			-- Extensions
			vim.keymap.set("n", "<leader>pr", extensions.recent_files.pick, {})
			vim.keymap.set("n", "<leader><CR>", builtin.find_files, {})
		end,
	},

	-- Treesitter (main branch — new API for Nvim 0.12)
	{
		"nvim-treesitter/nvim-treesitter",
		branch = "main",
		build = ":TSUpdate",
		lazy = false,
		config = function()
			local ensure_installed = {
				"javascript",
				"typescript",
				"c",
				"lua",
				"go",
				"java",
				"python",
				"dart",
				"json",
				"markdown",
				"markdown_inline",
				"sql",
				"toml",
				"vim",
				"vimdoc",
				"yaml",
				"bash",
				"starlark",
			}

			-- The main branch compiles parsers with the tree-sitter CLI. Run after
			-- startup so Mason's bin dir is on PATH; fetch the CLI via Mason if
			-- it is missing, then install.
			local function install_parsers()
				require("nvim-treesitter").install(ensure_installed)
			end
			vim.schedule(function()
				if vim.fn.executable("tree-sitter") == 1 then
					return install_parsers()
				end
				local registry = require("mason-registry")
				registry.refresh(vim.schedule_wrap(function()
					local ok, pkg = pcall(registry.get_package, "tree-sitter-cli")
					if not ok or pkg:is_installing() then
						return
					end
					if pkg:is_installed() then
						return install_parsers()
					end
					vim.notify("Installing tree-sitter-cli via Mason for treesitter parsers")
					pkg:install(
						{},
						vim.schedule_wrap(function(success)
							if success then
								install_parsers()
							end
						end)
					)
				end))
			end)

			local filetypes = {}
			for _, lang in ipairs(ensure_installed) do
				local ft = vim.treesitter.language.get_filetypes(lang)
				vim.list_extend(filetypes, ft)
			end

			vim.api.nvim_create_autocmd("FileType", {
				pattern = filetypes,
				callback = function(args)
					pcall(vim.treesitter.start, args.buf)
					vim.wo.foldmethod = "expr"
					vim.wo.foldexpr = "v:lua.vim.treesitter.foldexpr()"
					vim.wo.foldlevel = 20
				end,
			})
		end,
	},
	{ "nvim-treesitter/nvim-treesitter-context" },

	-- Harpoon
	{
		"theprimeagen/harpoon",
		config = function()
			local mark = require("harpoon.mark")
			local ui = require("harpoon.ui")
			vim.keymap.set("n", "<leader>ea", mark.add_file)
			vim.keymap.set("n", "<leader>ee", ui.toggle_quick_menu)
			vim.keymap.set("n", "<C-j>", function()
				ui.nav_file(1)
			end, { noremap = true, silent = true })
			vim.keymap.set("n", "<C-k>", function()
				ui.nav_file(2)
			end, { noremap = true, silent = true })
			vim.keymap.set("n", "<C-l>", function()
				ui.nav_file(3)
			end, { noremap = true, silent = true })
			vim.keymap.set("n", "<C-n>", function()
				ui.nav_file(4)
			end, { noremap = true, silent = true })
		end,
	},

	-- Undotree
	{
		"mbbill/undotree",
		keys = {
			{
				"<leader>u",
				function()
					vim.cmd.UndotreeToggle()
					vim.cmd.UndotreeFocus()
				end,
				desc = "Undo Tree",
			},
		},
	},

	-- Git (fugitive)
	{
		"tpope/vim-fugitive",
		config = function()
			vim.keymap.set("n", "<leader>gs", vim.cmd.Git)
			vim.keymap.set("n", "<leader>gf", function()
				vim.cmd("Git log -100 --oneline -- %")
			end, { silent = true, noremap = true })
			vim.keymap.set("n", "<leader>gl", function()
				vim.cmd("Git log -100 --oneline .")
			end)
			vim.keymap.set("n", "<leader>gb", function()
				vim.cmd("Git blame")
			end)
			vim.keymap.set("n", "<leader>gM", function()
				vim.cmd("Git diff main")
			end)
			vim.keymap.set("n", "<leader>gp", function()
				vim.cmd("Git pull --rebase")
			end)
			vim.keymap.set("n", "<leader>gP", function()
				vim.cmd("Git push -u origin")
			end)
			vim.keymap.set("n", "<leader>g=", function()
				vim.cmd("Git add .")
			end)
			vim.keymap.set("n", "<leader>g-", function()
				vim.cmd("Git reset --mixed HEAD")
			end)
			vim.keymap.set("n", "<leader>gr", ":Git rebase ")
			vim.keymap.set("n", "<leader>gc", ":Git checkout ")
			vim.keymap.set("n", "<leader>gd", vim.cmd.Gdiffsplit)
			vim.keymap.set("n", "<leader>gD", function()
				vim.cmd.diffoff()
				vim.cmd.edit()
			end)
			vim.keymap.set("n", "g/", vim.cmd.Gvdiffsplit)
			vim.keymap.set("v", "<leader>g=", ":'<,'>diffput<CR>")
			vim.keymap.set("v", "<leader>g-", ":'<,'>diffget<CR>")
			vim.keymap.set("n", "]h", "]c", { desc = "Next diff hunk" })
			vim.keymap.set("n", "[h", "[c", { desc = "Prev diff hunk" })
			vim.keymap.set("n", "<leader>h", "<cmd>diffget //2<CR>")
			vim.keymap.set("n", "<leader>l", "<cmd>diffget //3<CR>")
			vim.keymap.set("n", "<leader>gz0", "<cmd>Git stash apply stash@{0}<CR>")
			vim.keymap.set("n", "<leader>gz1", "<cmd>Git stash apply stash@{1}<CR>")
			vim.keymap.set("n", "<leader>gz2", "<cmd>Git stash apply stash@{2}<CR>")
		end,
	},
	{
		"sindrets/diffview.nvim",
		dependencies = { "nvim-lua/plenary.nvim" },
		keys = {
			{ "<leader>gv", "<cmd>DiffviewOpen<CR>", desc = "Diffview Open" },
			{ "<leader>gV", "<cmd>DiffviewOpen main...HEAD<CR>", desc = "Diffview Main" },
			{ "<leader>gh", "<cmd>DiffviewFileHistory %<CR>", desc = "File History" },
			{ "<leader>gH", "<cmd>DiffviewFileHistory<CR>", desc = "Repo History" },
			{ "<leader>gq", "<cmd>DiffviewClose<CR>", desc = "Close Diffview" },
		},
		opts = {},
	},

	-- Copilot
	{ "github/copilot.vim" },

	-- Flash
	{
		"folke/flash.nvim",
		event = "VeryLazy",
		opts = {},
		keys = {
			{
				"s",
				function()
					require("flash").jump({ remote_op = { restore = true, motion = nil } })
				end,
				mode = { "n", "x", "o" },
				desc = "Flash",
			},
			{
				"S",
				function()
					require("flash").treesitter()
				end,
				mode = { "n", "o", "x" },
				desc = "Flash Treesitter",
			},
			{
				"r",
				function()
					require("flash").remote()
				end,
				mode = "o",
				desc = "Remote Flash",
			},
			{
				"R",
				function()
					require("flash").treesitter_search()
				end,
				mode = { "o", "x" },
				desc = "Treesitter Search",
			},
		},
	},

	-- Bazel support
	{ "google/vim-maktaba" },
	{ "bazelbuild/vim-bazel", dependencies = { "google/vim-maktaba" } },

	-- LSP, Mason, Completion
	{
		"williamboman/mason-lspconfig.nvim",
		dependencies = {
			{ "williamboman/mason.nvim", build = ":MasonUpdate" },
			"neovim/nvim-lspconfig",
			"hrsh7th/nvim-cmp",
			"hrsh7th/cmp-nvim-lsp",
			"L3MON4D3/LuaSnip",
		},
		config = function()
			require("mason").setup()
			require("mason-lspconfig").setup({
				ensure_installed = {
					"gopls",
					"pyright",
					"lua_ls",
					"yamlls",
					"bashls",
					"jdtls",
					"clangd",
					"sqlls",
				},
				automatic_enable = {
					exclude = { "stylua" },
				},
			})

			-- nvim-cmp
			local cmp = require("cmp")
			local cmp_select = { behavior = cmp.SelectBehavior.Select }
			cmp.setup({
				sources = {
					{ name = "nvim_lsp" },
					{ name = "luasnip" },
				},
				mapping = cmp.mapping.preset.insert({
					["<C-p>"] = cmp.mapping.select_prev_item(cmp_select),
					["<C-n>"] = cmp.mapping.select_next_item(cmp_select),
					["<C-y>"] = cmp.mapping.confirm({ select = true }),
					["<C-Space>"] = cmp.mapping.complete(),
				}),
				snippet = {
					expand = function(args)
						require("luasnip").lsp_expand(args.body)
					end,
				},
			})

			local function strip_orphan_annotation_ids(workspace_edit)
				if workspace_edit == nil or workspace_edit.changeAnnotations ~= nil then
					return
				end

				local function clear_annotation_ids(edits)
					for _, edit in ipairs(edits or {}) do
						edit.annotationId = nil
					end
				end

				for _, change in ipairs(workspace_edit.documentChanges or {}) do
					clear_annotation_ids(change.edits)
				end

				for _, edits in pairs(workspace_edit.changes or {}) do
					clear_annotation_ids(edits)
				end
			end

			vim.lsp.handlers["textDocument/rename"] = function(_, result, ctx)
				if not result then
					vim.notify("Language server couldn't provide rename result", vim.log.levels.INFO)
					return
				end

				strip_orphan_annotation_ids(result)
				local client = assert(vim.lsp.get_client_by_id(ctx.client_id))
				vim.lsp.util.apply_workspace_edit(result, client.offset_encoding)
			end

			-- Share cmp capabilities with all servers
			local capabilities = vim.tbl_deep_extend(
				"force",
				vim.lsp.protocol.make_client_capabilities(),
				require("cmp_nvim_lsp").default_capabilities()
			)
			vim.lsp.config("*", { capabilities = capabilities })
			local pyright_capabilities = vim.deepcopy(capabilities)
			pyright_capabilities.textDocument.rename.honorsChangeAnnotations = false
			pyright_capabilities.workspace.workspaceEdit.changeAnnotationSupport = nil

			-- Server-specific configs
			vim.lsp.config("lua_ls", {
				settings = {
					Lua = {
						diagnostics = { globals = { "vim" } },
					},
				},
			})

			vim.lsp.config("gopls", {
				cmd = { "gopls", "-remote=auto" },
				settings = {
					gopls = {
						directoryFilters = {
							"-bazel-bin",
							"-bazel-out",
							"-bazel-testlogs",
							"-bazel-pkgdrv",
							"-bazel-mypkg",
							"-bazel-go-code",
							"-bazel-gocodesparse",
							"-bazel-gocodesparse1",
						},
					},
				},
			})

			-- uLSP: monorepo-wide find-references from a local daemon, bridged by
			-- socat. Attach only inside a .git-bzl checkout while the daemon is
			-- listening; otherwise socat exits at once and every Go buffer would
			-- warn that the client quit.
			vim.lsp.config("ulsp", {
				cmd = { "socat", "-", "tcp:localhost:27883,ignoreeof" },
				filetypes = { "go", "java" },
				root_dir = function(bufnr, on_dir)
					local root = vim.fs.root(bufnr, { ".git-bzl" })
					if not root then
						return
					end
					local probe = vim.uv.new_tcp()
					probe:connect("127.0.0.1", 27883, function(err)
						probe:close()
						if not err then
							vim.schedule(function()
								on_dir(root)
							end)
						end
					end)
				end,
			})

			-- starlark-rust: lspconfig's default filetypes ("star") don't match
			-- Neovim's "starlark" filetype for *.star files.
			vim.lsp.config("starlark_rust", {
				filetypes = { "starlark", "bzl" },
				root_markers = { ".git-bzl", ".git" },
			})

			vim.lsp.config("pyright", {
				capabilities = pyright_capabilities,
				settings = {
					python = {
						analysis = {
							autoSearchPaths = false,
							diagnosticMode = "workspace",
							useLibraryCodeForTypes = true,
						},
					},
				},
				filetypes = { "python" },
			})

			vim.lsp.enable({
				"gopls",
				"pyright",
				"lua_ls",
				"yamlls",
				"bashls",
				"jdtls",
				"clangd",
				"sqlls",
			})
			-- Optional servers, only where their binary exists: starlark-rust is a
			-- cargo build in Mason, and uLSP needs socat.
			for server, bin in pairs({ starlark_rust = "starlark", ulsp = "socat" }) do
				if vim.fn.executable(bin) == 1 then
					vim.lsp.enable(server)
				end
			end

			-- Diagnostics
			vim.diagnostic.config({
				virtual_text = true,
				signs = {
					text = {
						[vim.diagnostic.severity.ERROR] = "E",
						[vim.diagnostic.severity.WARN] = "W",
						[vim.diagnostic.severity.HINT] = "H",
						[vim.diagnostic.severity.INFO] = "I",
					},
				},
			})

			-- Starlark gd: some monorepos use `x = include("path")` instead of
			-- load(), which starlark-rust can't follow. Resolve include paths and
			-- `x.member` ourselves; otherwise use the LSP, or Vim's gd without one.
			local include_pat = [[include%(%s*["']([^"']+)["']%s*%)]]
			local function starlark_definition()
				local buf = vim.api.nvim_get_current_buf()
				local line = vim.api.nvim_get_current_line()
				local root = vim.fs.root(buf, { ".git-bzl", ".git" }) or vim.fn.getcwd()
				local function resolve(path)
					if path:match("^%.%.?/") then
						return vim.fs.normalize(vim.fn.expand("%:p:h") .. "/" .. path)
					end
					return root .. "/" .. path
				end

				local inc = line:match(include_pat)
				local word = vim.fn.expand("<cword>")
				local s = vim.api.nvim_win_get_cursor(0)[2] + 1
				while s > 1 and line:sub(s - 1, s - 1):match("[%w_]") do
					s = s - 1
				end
				local module = line:sub(1, s - 1):match("([%w_]+)%.$")
				if module then
					for _, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
						inc = l:match("^" .. module .. "%s*=%s*" .. include_pat) or inc
					end
				end
				if not inc or not vim.uv.fs_stat(resolve(inc)) then
					if #vim.lsp.get_clients({ bufnr = buf, method = "textDocument/definition" }) > 0 then
						return vim.lsp.buf.definition()
					end
					return vim.cmd.normal({ "gd", bang = true })
				end

				vim.cmd.normal({ "m'", bang = true })
				vim.cmd.edit(vim.fn.fnameescape(resolve(inc)))
				if module then
					vim.api.nvim_win_set_cursor(0, { 1, 0 })
					vim.fn.search("\\v^(def\\s+" .. word .. ">|" .. word .. "\\s*\\=)", "cW")
				end
			end
			vim.api.nvim_create_autocmd("FileType", {
				group = vim.api.nvim_create_augroup("paddy.starlark", { clear = true }),
				pattern = "starlark",
				callback = function(args)
					vim.keymap.set("n", "gd", starlark_definition, {
						buffer = args.buf,
						desc = "Go to definition (follows include())",
					})
				end,
			})

			-- LSP keymaps (gd is Vim's local-declaration jump unless mapped explicitly)
			vim.api.nvim_create_autocmd("LspAttach", {
				callback = function(event)
					local opts = { buffer = event.buf, remap = false }
					if vim.bo[event.buf].filetype ~= "starlark" then
						vim.keymap.set(
							"n",
							"gd",
							vim.lsp.buf.definition,
							vim.tbl_extend("force", opts, {
								desc = "LSP: Go to definition",
							})
						)
					end
					vim.keymap.set("n", "gr", vim.lsp.buf.references, vim.tbl_extend("force", opts, {
						desc = "LSP: Go to references",
					}))
					vim.keymap.set("n", "go", vim.lsp.buf.document_symbol, opts)
					vim.keymap.set("n", "<leader>f", vim.lsp.buf.format, opts)
					vim.keymap.set("n", "<leader>i", function()
						vim.diagnostic.jump({ count = 1, float = true })
					end, opts)
					vim.keymap.set("n", "<leader>I", function()
						vim.diagnostic.jump({ count = -1, float = true })
					end, opts)
					vim.keymap.set("n", "<leader>vi", vim.diagnostic.open_float, opts)
					vim.keymap.set("n", "<leader>vd", vim.diagnostic.setloclist, opts)
					vim.keymap.set("n", "<leader>va", vim.lsp.buf.code_action, opts)
					vim.keymap.set("n", "<leader>vr", vim.lsp.buf.rename, opts)
					vim.keymap.set("n", "<leader>vl", vim.cmd.LspRestart, opts)
					vim.keymap.set("i", "<C-h>", vim.lsp.buf.signature_help, opts)
				end,
			})
		end,
	},

	-- Flutter/Dart
	{
		"akinsho/flutter-tools.nvim",
		ft = { "dart" },
		dependencies = {
			"nvim-lua/plenary.nvim",
			"stevearc/dressing.nvim",
			"hrsh7th/cmp-nvim-lsp",
		},
		config = function()
			local capabilities = require("cmp_nvim_lsp").default_capabilities()
			require("flutter-tools").setup({
				debugger = { enabled = true, run_via_dap = true },
				lsp = { capabilities = capabilities },
			})
		end,
	},

	-- Fidget (LSP progress)
	{
		"j-hui/fidget.nvim",
		opts = {
			notification = { window = { avoid = { "NvimTree" } } },
		},
	},

	{
		"folke/snacks.nvim",
		lazy = false,
		priority = 1000,
		opts = {
			bigfile = { enabled = true },
			quickfile = { enabled = true },
			input = { enabled = true },
			picker = { enabled = true },
			notifier = { enabled = true },
			indent = { enabled = true },
			words = { enabled = true },
			statuscolumn = { enabled = true },
			gitbrowse = { enabled = true },
			image = {
				enabled = true,
				doc = {
					enabled = true,
					inline = true,
					max_width = 80,
					max_height = 30,
				},
				convert = { notify = true },
			},
		},
		keys = {
			{
				"<leader>gB",
				function()
					Snacks.gitbrowse({ what = "file" })
				end,
				mode = { "n", "v" },
				desc = "Browse file on remote",
			},
			{
				"<leader>bd",
				function()
					Snacks.bufdelete()
				end,
				desc = "Delete buffer",
			},
			{
				"<leader>nh",
				function()
					Snacks.notifier.show_history()
				end,
				desc = "Notification history",
			},
			{
				"<leader>`",
				function()
					Snacks.terminal()
				end,
				desc = "Terminal",
			},
			{
				"<leader>vM",
				open_diagram_viewer,
				desc = "View diagram full screen",
			},
		},
	},

	-- Formatter
	{
		"mhartington/formatter.nvim",
		config = function()
			local util = require("formatter.util")
			require("formatter").setup({
				logging = true,
				log_level = vim.log.levels.WARN,
				filetype = {
					lua = {
						require("formatter.filetypes.lua").stylua,
						function()
							if util.get_current_buffer_file_name() == "special.lua" then
								return nil
							end
							return {
								exe = "stylua",
								args = {
									"--search-parent-directories",
									"--stdin-filepath",
									util.escape_path(util.get_current_buffer_file_path()),
									"--",
									"-",
								},
								stdin = true,
							}
						end,
					},
					python = {
						function()
							return { exe = "black", args = { "--quiet", "-" }, stdin = true }
						end,
					},
					go = {
						function()
							return { exe = "goimports", args = {}, stdin = true }
						end,
					},
					dart = {
						function()
							return { exe = "dart", args = { "format" }, stdin = true }
						end,
					},
					["*"] = {
						require("formatter.filetypes.any").remove_trailing_whitespace,
					},
				},
			})

			local format_group = vim.api.nvim_create_augroup("PaddyFormat", { clear = true })
			vim.api.nvim_create_autocmd("BufWritePost", {
				group = format_group,
				pattern = { "*.py", "*.js", "*.ts", "*.html", "*.css", "*.go", "*.lua", "*.dart" },
				command = "FormatWrite",
			})

			vim.api.nvim_create_autocmd("BufWritePost", {
				group = format_group,
				pattern = "*.go",
				callback = function()
					if vim.fn.executable("staticcheck") == 0 then
						return
					end
					vim.fn.jobstart({ "staticcheck", vim.fn.expand("%:p") }, {
						on_stdout = function(_, data)
							if data then
								for _, v in ipairs(data) do
									if v ~= "" then
										print(v)
									end
								end
							end
						end,
						stdout_buffered = true,
					})
				end,
			})
		end,
	},

	-- File tree
	{
		"nvim-tree/nvim-tree.lua",
		dependencies = { "nvim-tree/nvim-web-devicons" },
		keys = {
			{ "<leader>x", "<cmd>NvimTreeToggle<CR>", desc = "File Explorer" },
			{ "gx", "<cmd>NvimTreeFindFile<CR>", desc = "Find File in Tree" },
		},
		opts = {
			view = { width = "22%", relativenumber = true },
		},
	},

	-- Oil (floating file browser)
	{
		"stevearc/oil.nvim",
		opts = {
			default_file_explorer = false,
			float = { padding = 2, max_width = 100, max_height = 40 },
			view_options = { show_hidden = true },
		},
	},

	-- Other.nvim (test file switching)
	{
		"rgroli/other.nvim",
		keys = {
			{ "<C-t>", "<cmd>Other<CR>", noremap = true, silent = true, desc = "Other File" },
		},
		config = function()
			require("other-nvim").setup({
				mappings = {
					{ pattern = "(.*).go$", target = "%1_test.go", context = "gototest" },
					{ pattern = "(.*)_test.go$", target = "%1.go", context = "gototest" },
					{ pattern = "(.*).py$", target = "%1_test.py", context = "pythongototest" },
					{ pattern = "(.*)_test.py$", target = "%1.py", context = "pythongototest" },
					{ pattern = "(.*).dart$", target = "%1_test.dart", context = "gototest" },
					{ pattern = "(.*)_test.dart$", target = "%1.dart", context = "gototest" },
					{ pattern = "(.*).sh$", target = "%1.json", context = "open sh response" },
					{ pattern = "(.*).json$", target = "%1.sh", context = "open json request" },
				},
				style = { border = "solid", seperator = "|", width = 0.7, minHeight = 2 },
			})
		end,
	},

	-- Comments
	{
		"terrortylor/nvim-comment",
		config = function()
			require("nvim_comment").setup()
		end,
	},

	-- Claude Code (IDE bridge via WebSocket MCP)
	{
		"coder/claudecode.nvim",
		dependencies = { "folke/snacks.nvim" },
		config = true,
		keys = {
			{ "<leader>ai", "<cmd>ClaudeCode<cr>", desc = "Toggle Claude" },
			{ "<leader>af", "<cmd>ClaudeCodeFocus<cr>", desc = "Focus Claude" },
			{ "<leader>ar", "<cmd>ClaudeCode --resume<cr>", desc = "Resume Claude" },
			{ "<leader>aC", "<cmd>ClaudeCode --continue<cr>", desc = "Continue Claude" },
			{ "<leader>ab", "<cmd>ClaudeCodeAdd %<cr>", desc = "Add current buffer" },
			{ "<leader>as", "<cmd>ClaudeCodeAdd %<cr>", mode = "n", desc = "Send file to Claude" },
			{ "<leader>as", "<cmd>ClaudeCodeSend<cr>", mode = "v", desc = "Send selection" },
			{
				"<leader>at",
				"<cmd>ClaudeCodeTreeAdd<cr>",
				desc = "Add file from tree",
				ft = { "NvimTree", "neo-tree", "oil" },
			},
			{ "<leader>aa", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept diff" },
			{ "<leader>ad", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Deny diff" },
		},
	},

	-- Codex (OpenAI Codex CLI terminal bridge)
	{
		"pittcat/codex.nvim",
		lazy = true,
		dependencies = { "folke/snacks.nvim" },
		keys = {
			{ "<leader>oi", "<cmd>CodexToggle<cr>", desc = "Toggle Codex" },
			{ "<leader>oo", "<cmd>CodexOpen<cr>", desc = "Open Codex" },
			{ "<leader>op", "<cmd>CodexSendPath<cr>", desc = "Send path to Codex" },
			{ "<leader>os", "<cmd>CodexSendPath<cr>", mode = "n", desc = "Send file to Codex" },
			{ "<leader>os", ":'<,'>CodexSendSelection<cr>", mode = "v", desc = "Send selection to Codex" },
		},
		opts = {
			terminal = {
				provider = "snacks",
				direction = "vertical",
				position = "right",
				size = 0.35,
			},
			terminal_bridge = {
				path_format = "rel",
				path_prefix = "@",
				auto_attach = true,
				selection_mode = "reference",
			},
		},
	},

	-- OpenCode (TUI + editor context bridge)
	-- Keymaps parallel Claude (a*) and Codex (o*): q* is free and avoids o/a collisions.
	{
		"nickjvandyke/opencode.nvim",
		version = "*",
		dependencies = { "folke/snacks.nvim" },
		init = function()
			local opencode_cmd = "opencode --port"
			---@type snacks.terminal.Opts
			local snacks_terminal_opts = {
				win = {
					position = "right",
					width = 0.35,
					enter = false,
				},
			}

			-- Set before plugin loads (opts are merged at require time)
			---@type opencode.Opts
			vim.g.opencode_opts = {
				server = {
					start = function()
						require("snacks.terminal").open(opencode_cmd, snacks_terminal_opts)
					end,
				},
			}

			-- Required so OpenCode file edits reload in Neovim
			vim.o.autoread = true

			-- n-only for leader toggle: t-mode + leader delays Space input in the terminal
			vim.keymap.set("n", "<leader>qi", function()
				require("snacks.terminal").toggle(opencode_cmd, snacks_terminal_opts)
			end, { desc = "Toggle OpenCode" })
			vim.keymap.set({ "n", "x" }, "<leader>qa", function()
				require("opencode").ask("@this: ")
			end, { desc = "Ask OpenCode" })
			vim.keymap.set("n", "<leader>qs", function()
				local path = vim.fn.fnamemodify(vim.fn.expand("%:p"), ":.")
				if path == "" then
					vim.notify("No file path for current buffer", vim.log.levels.WARN, { title = "OpenCode" })
					return
				end
				require("opencode").prompt("@" .. path .. " ")
			end, { desc = "Send file to OpenCode" })
			-- Operator captures the visual range before async server discovery
			vim.keymap.set("x", "<leader>qs", function()
				return require("opencode").operator("@this ")
			end, { expr = true, desc = "Send selection to OpenCode" })
			vim.keymap.set({ "n", "x" }, "<leader>qS", function()
				require("opencode").select()
			end, { desc = "Select OpenCode" })
			vim.keymap.set("n", "<leader>qb", function()
				require("opencode").prompt("@buffer ")
			end, { desc = "Add buffer to OpenCode" })
			vim.keymap.set("n", "<leader>qp", function()
				local path = vim.fn.fnamemodify(vim.fn.expand("%:p"), ":.")
				if path == "" then
					vim.notify("No file path for current buffer", vim.log.levels.WARN, { title = "OpenCode" })
					return
				end
				require("opencode").prompt("@" .. path .. " ")
			end, { desc = "Send path to OpenCode" })
			vim.keymap.set({ "n", "x" }, "go", function()
				return require("opencode").operator("@this ")
			end, { expr = true, desc = "Append range to OpenCode" })
			vim.keymap.set("n", "goo", function()
				return require("opencode").operator("@this ") .. "_"
			end, { expr = true, desc = "Append line to OpenCode" })
		end,
	},

	-- Surround
	{
		"kylechui/nvim-surround",
		version = "*",
		event = "VeryLazy",
		opts = {},
	},

	-- Treesj (split/join)
	{
		"Wansmer/treesj",
		dependencies = { "nvim-treesitter/nvim-treesitter" },
		opts = { use_default_keymaps = false },
	},

	-- Outline
	{
		"hedyhli/outline.nvim",
		keys = {
			{ "<leader>O", "<cmd>Outline<CR>", noremap = true, silent = true, desc = "Outline" },
		},
		opts = {
			outline_items = { show_symbol_lineno = true },
			guides = { enabled = true },
		},
	},

	-- Testing (vim-test + neotest)
	{ "vim-test/vim-test" },
	{ "nvim-neotest/nvim-nio", lazy = true },
	{
		"nvim-neotest/neotest",
		dependencies = {
			"nvim-neotest/neotest-go",
			"nvim-neotest/neotest-python",
			"sidlatau/neotest-dart",
			"nvim-lua/plenary.nvim",
			"nvim-treesitter/nvim-treesitter",
			"antoinemadec/FixCursorHold.nvim",
			"nvim-neotest/nvim-nio",
		},
		config = function()
			local neotest_ns = vim.api.nvim_create_namespace("neotest")
			vim.diagnostic.config({
				virtual_text = {
					format = function(diagnostic)
						local message =
							diagnostic.message:gsub("\n", " "):gsub("\t", " "):gsub("%s+", " "):gsub("^%s+", "")
						return message
					end,
				},
			}, neotest_ns)
			require("neotest").setup({
				adapters = {
					require("neotest-go"),
					require("neotest-python")({
						dap = { justMyCode = false },
						args = { "--log-level", "DEBUG" },
						runner = "pytest",
						python = ".venv/bin/python",
					}),
					require("neotest-dart")({
						command = "flutter",
						use_lsp = true,
					}),
				},
			})
			vim.keymap.set("n", "<leader>tr", require("neotest").run.run, {})
			vim.keymap.set("n", "<leader>tf", function()
				require("neotest").run.run(vim.fn.expand("%"))
			end, {})
			vim.keymap.set("n", "<leader>to", function()
				require("neotest").output.open({ enter = true })
			end, {})
			vim.keymap.set("n", "<leader>tO", function()
				require("neotest").output_panel.toggle()
			end, {})
		end,
	},

	-- DAP (debugging)
	{
		"mfussenegger/nvim-dap",
		config = function()
			vim.keymap.set("n", "<leader>tb", "<cmd>DapToggleBreakpoint<CR>")
			vim.keymap.set("n", "<leader>tc", "<cmd>DapContinue<CR>")
			vim.keymap.set("n", "<leader>tsn", "<cmd>DapStepOver<CR>")
			vim.keymap.set("n", "<leader>tso", "<cmd>DapStepOut<CR>")
			vim.keymap.set("n", "<leader>tsi", "<cmd>DapStepInto<CR>")
			vim.keymap.set("n", "<leader>tx", "<cmd>DapTerminate<CR>")
		end,
	},
	{
		"rcarriga/nvim-dap-ui",
		dependencies = { "mfussenegger/nvim-dap", "nvim-neotest/nvim-nio" },
		config = function()
			local dap = require("dap")
			local dapui = require("dapui")
			dapui.setup()
			dap.listeners.after.event_initialized["dapui_config"] = function()
				dapui.open()
			end
			dap.listeners.before.event_terminated["dapui_config"] = function()
				dapui.close()
			end
			dap.listeners.before.event_exited["dapui_config"] = function()
				dapui.close()
			end
			vim.keymap.set("n", "<leader>tv", function()
				local widgets = require("dap.ui.widgets")
				local sidebar = widgets.sidebar(widgets.scopes)
				sidebar.open()
			end)
		end,
	},
	{
		"leoluz/nvim-dap-go",
		ft = { "go" },
		dependencies = { "mfussenegger/nvim-dap" },
		opts = {},
		keys = {
			{
				"<leader>tdg",
				function()
					require("dap-go").debug_test()
				end,
				desc = "Debug Go Test",
			},
			{
				"<leader>tdl",
				function()
					require("dap-go").debug_last()
				end,
				desc = "Debug Last Go Test",
			},
		},
	},
	{
		"mfussenegger/nvim-dap-python",
		ft = { "python" },
		dependencies = { "mfussenegger/nvim-dap", "rcarriga/nvim-dap-ui" },
		config = function()
			require("dap-python").setup("~/.local/share/nvim/mason/packages/debugpy/venv/bin/python")
		end,
		keys = {
			{
				"<leader>tdp",
				function()
					require("dap-python").test_method()
				end,
				desc = "Debug Python Test",
			},
		},
	},

	-- Zen mode
	{
		"folke/zen-mode.nvim",
		opts = {
			window = { backdrop = 0.90, width = 190, height = 1 },
		},
	},

	-- Which-key
	{
		"folke/which-key.nvim",
		event = "VeryLazy",
		config = function()
			vim.o.timeout = true
			vim.o.timeoutlen = 300
			local wk = require("which-key")
			wk.setup({
				filter = function(mapping)
					return mapping.desc and mapping.desc ~= ""
				end,
			})
			wk.add({
				-- Top-level
				{ "<leader>c", desc = "Copy relative path", mode = { "n", "v" } },
				{ "<leader>C", desc = "Copy abs path", mode = { "n", "v" } },
				{ "<leader>f", desc = "Format" },
				{ "<leader>h", desc = "Diffget Left" },
				{ "<leader>l", desc = "Diffget Right" },
				{ "<leader>i", desc = "Next Diagnostic" },
				{ "<leader>I", desc = "Prev Diagnostic" },
				{ "<leader>j", desc = "Quickfix Next" },
				{ "<leader>J", desc = "Loclist Next" },
				{ "<leader>k", desc = "Quickfix Prev" },
				{ "<leader>K", desc = "Loclist Prev" },
				{ "<leader>m", desc = "Maximize Buffer" },
				{ "<leader>M", desc = "Equal Width" },
				{ "<leader>-", desc = "Shrink Width" },
				{ "<leader>=", desc = "Grow Width" },
				{ "<leader>r", desc = "Registers" },
				{ "<leader>s", desc = "Split Vertical" },
				{ "<leader>u", desc = "Undo Tree" },
				{ "<leader>x", desc = "File Explorer" },
				{ "<leader>y", desc = "OSC Yank", mode = { "n", "v" } },
				{ "<leader>z", desc = "Zen Mode" },
				{ "<leader>`", desc = "Terminal" },
				{ "<leader>bd", desc = "Delete Buffer" },
				{ "<leader>nh", desc = "Notification History" },
				{ "<leader><leader>", desc = "Opened Buffers" },
				{ "<leader><CR>", desc = "Find File" },

				-- Tabs
				{ "<leader>1", desc = "Tab 1" },
				{ "<leader>2", desc = "Tab 2" },
				{ "<leader>3", desc = "Tab 3" },
				{ "<leader>4", desc = "Tab 4" },
				{ "<leader>5", desc = "Tab 5" },
				{ "<leader>6", desc = "Tab 6" },
				{ "<leader>7", desc = "Tab 7" },
				{ "<leader>8", desc = "Tab 8" },
				{ "<leader>9", desc = "Tab 9" },
				{ "<leader>0", desc = "Last Tab" },

				-- Document (Telescope)
				{ "<leader>d", group = "Document" },
				{ "<leader>dc", desc = "Classes" },
				{ "<leader>dd", desc = "Diagnostics" },
				{ "<leader>de", desc = "Execute file" },
				{ "<leader>dm", desc = "Methods" },
				{ "<leader>do", desc = "Symbols" },
				{ "<leader>ds", desc = "Search" },
				{ "<leader>dv", desc = "Variables" },

				-- Harpoon
				{ "<leader>e", group = "Harpoon" },
				{ "<leader>ea", desc = "Add" },
				{ "<leader>ee", desc = "Edit" },

				-- Git
				{ "<leader>g", group = "Git" },
				{ "<leader>g=", desc = "Stage All" },
				{ "<leader>g=", desc = "Diffput", mode = "v" },
				{ "<leader>g-", desc = "Unstage All" },
				{ "<leader>g-", desc = "Diffget", mode = "v" },
				{ "<leader>gb", desc = "Blame" },
				{ "<leader>gc", desc = "Checkout" },
				{ "<leader>gd", desc = "Diff Split" },
				{ "<leader>gD", desc = "Close Diff" },
				{ "<leader>gf", desc = "File Log" },
				{ "<leader>gl", desc = "Log" },
				{ "<leader>gM", desc = "Diff Main" },
				{ "<leader>gB", desc = "Browse File", mode = { "n", "v" } },
				{ "<leader>gp", desc = "Pull" },
				{ "<leader>gP", desc = "Push" },
				{ "<leader>gr", desc = "Rebase" },
				{ "<leader>gs", desc = "Status" },
				{ "<leader>gv", desc = "Diffview Open" },
				{ "<leader>gV", desc = "Diffview Main" },
				{ "<leader>gh", desc = "File History" },
				{ "<leader>gH", desc = "Repo History" },
				{ "<leader>gq", desc = "Close Diffview" },
				{ "<leader>gz", group = "Stash" },
				{ "<leader>gz0", desc = "Apply stash@{0}" },
				{ "<leader>gz1", desc = "Apply stash@{1}" },
				{ "<leader>gz2", desc = "Apply stash@{2}" },

				-- New file / buffer
				{ "<leader>n", group = "New File" },
				{ "<leader>nt", desc = "New Tab" },
				{ "<leader>nx", desc = "New Horizontal" },
				{ "<leader>nv", desc = "New Vertical" },

				-- AI
				{ "<leader>a", group = "AI" },
				{ "<leader>ai", desc = "Toggle Claude" },
				{ "<leader>af", desc = "Focus Claude" },
				{ "<leader>ar", desc = "Resume Claude" },
				{ "<leader>aC", desc = "Continue Claude" },
				{ "<leader>ab", desc = "Add Buffer" },
				{ "<leader>as", desc = "Send File to Claude", mode = "n" },
				{ "<leader>as", desc = "Send Selection", mode = "v" },
				{ "<leader>at", desc = "Add From Tree" },
				{ "<leader>aa", desc = "Accept Diff" },
				{ "<leader>ad", desc = "Deny Diff" },

				-- OpenAI / Codex
				{ "<leader>o", group = "OpenAI" },
				{ "<leader>oi", desc = "Toggle Codex" },
				{ "<leader>oo", desc = "Open Codex" },
				{ "<leader>op", desc = "Send Path to Codex" },
				{ "<leader>os", desc = "Send File to Codex", mode = "n" },
				{ "<leader>os", desc = "Send Selection to Codex", mode = "v" },
				{ "<leader>O", desc = "Outline" },

				-- OpenCode (q* free; a*=Claude, o*=Codex)
				{ "<leader>q", group = "OpenCode" },
				{ "<leader>qi", desc = "Toggle OpenCode" },
				{ "<leader>qa", desc = "Ask OpenCode", mode = { "n", "x" } },
				{ "<leader>qs", desc = "Send File to OpenCode", mode = "n" },
				{ "<leader>qs", desc = "Send Selection to OpenCode", mode = "x" },
				{ "<leader>qS", desc = "Select OpenCode", mode = { "n", "x" } },
				{ "<leader>qb", desc = "Add Buffer to OpenCode" },
				{ "<leader>qp", desc = "Send Path to OpenCode" },

				-- Project (Telescope)
				{ "<leader>p", group = "Project" },
				{ "<leader>pf", desc = "Files" },
				{ "<leader>pj", desc = "Jumplist" },
				{ "<leader>pl", desc = "Resume Last Search" },
				{ "<leader>po", desc = "Workspace Symbols" },
				{ "<leader>pr", desc = "Recent Files" },
				{ "<leader>ps", desc = "Grep" },
				{ "<leader>pm", desc = "Workspace Methods" },
				{ "<leader>pv", desc = "Workspace Variables" },
				{ "<leader>pc", desc = "Workspace Classes" },

				-- Test / Debug
				{ "<leader>t", group = "Test/Debug" },
				{ "<leader>tr", desc = "Run Nearest" },
				{ "<leader>tf", desc = "Run File" },
				{ "<leader>to", desc = "Output" },
				{ "<leader>tO", desc = "Output Panel" },
				{ "<leader>tb", desc = "Breakpoint" },
				{ "<leader>tc", desc = "Continue" },
				{ "<leader>td", group = "Debug Test" },
				{ "<leader>tdg", desc = "Go" },
				{ "<leader>tdp", desc = "Python" },
				{ "<leader>tdl", desc = "Last" },
				{ "<leader>ts", group = "Step" },
				{ "<leader>tsn", desc = "Over" },
				{ "<leader>tsi", desc = "Into" },
				{ "<leader>tso", desc = "Out" },
				{ "<leader>tx", desc = "Stop" },
				{ "<leader>tv", desc = "Variables" },

				-- Code actions / tools
				{ "<leader>v", group = "Code Actions" },
				{ "<leader>va", desc = "Actions" },
				{ "<leader>vd", desc = "Diagnostics (loclist)" },
				{ "<leader>vi", desc = "Diagnostic Float" },
				{ "<leader>vl", desc = "LSP Restart" },
				{ "<leader>vr", desc = "Rename" },
				{ "<leader>vt", desc = "Generate Go Test" },
				{ "<leader>vm", desc = "Toggle Markdown Rendering" },
				{ "<leader>vp", desc = "Markdown Preview" },
				{ "<leader>vM", desc = "View Diagram Full Screen" },
				{ "<leader>v/", desc = "Diff Split" },
				{ "<leader>vj", group = "JSON" },
				{ "<leader>vjf", desc = "Format", mode = { "n", "v" } },
				{ "<leader>vjc", desc = "Clean K8s", mode = "v" },
				{ "<leader>vju", desc = "Count Unique" },
				{ "<leader>vs", group = "SQL" },
				{ "<leader>vsc", desc = "Expand Templates" },
			})
		end,
	},

	-- GoUnit
	{
		"hexdigest/gounit-vim",
		keys = {
			{ "<leader>vt", "<cmd>GoUnit<CR>", desc = "Generate Go Test" },
		},
	},

	-- OSCYank (clipboard over SSH)
	{ "ojroques/vim-oscyank" },

	-- Render Markdown structure in the buffer; Snacks renders images and Mermaid diagrams.
	{
		"MeanderingProgrammer/render-markdown.nvim",
		ft = { "markdown" },
		dependencies = {
			"nvim-treesitter/nvim-treesitter",
			"nvim-tree/nvim-web-devicons",
		},
		opts = {},
		keys = {
			{ "<leader>vm", "<cmd>RenderMarkdown buf_toggle<cr>", desc = "Toggle Markdown rendering" },
		},
	},

	-- install with yarn or npm
	{
		"iamcco/markdown-preview.nvim",
		cmd = { "MarkdownPreviewToggle", "MarkdownPreview", "MarkdownPreviewStop" },
		build = function()
			vim.fn["mkdp#util#install"]()
		end,
		init = function()
			vim.g.mkdp_filetypes = { "markdown" }
		end,
		ft = { "markdown" },
		keys = {
			{ "<leader>vp", "<cmd>MarkdownPreviewToggle<cr>", desc = "Markdown preview toggle" },
		},
	},
}, {
	rocks = { enabled = false },
})
