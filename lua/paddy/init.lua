require("paddy.set")
require("paddy.autocmd")
require("paddy.remap")
require("paddy.lazy")

-- Machine-specific settings that stay out of git (see .gitignore). Loaded last
-- so they can override anything above; files are read and LSP clients start
-- only after init finishes.
if vim.uv.fs_stat(vim.fn.stdpath("config") .. "/lua/paddy/local.lua") then
	require("paddy.local")
end
