# .config-nvim
# Neovim configuration
#### Instaling Neovim
1. Install the required dependencies:
   ```
   sudo apt-get update
   sudo apt-get install ninja-build gettext libtool libtool-bin autoconf automake cmake g++ pkg-config unzip
   ```

2. Clone the Neovim repository:
   ```
   git clone https://github.com/neovim/neovim.git
   ```

3. Enter the Neovim directory:
   ```
   cd neovim
   ```

4. Build Neovim using CMake:
   ```
   make CMAKE_BUILD_TYPE=Release
   ```

5. Install Neovim system-wide:
   ```
   sudo make install
   ```

6. Verify the installation:
   ```
   nvim --version
   ```

   This command should display the version information of Neovim if the installation was successful.

That's it! You have installed Neovim from source on your Ubuntu system. You can now use the `nvim` command to launch Neovim and start editing files.


#### Instal Packer
```
git clone --depth 1 https://github.com/wbthomason/packer.nvim\
 ~/.local/share/nvim/site/pack/packer/start/packer.nvim
```

### Setup python for office 
1. Set `python = "/opt/miniconda/envs/py369/bin/python"` in packer.lua
2. Set `vim.g.python3_host_prog = '/opt/miniconda/envs/py369/bin/python'` in set.lua

### Treesitter
`nvim-treesitter` is pinned to `main`, which compiles parsers with the `tree-sitter` CLI. If it isn't on `PATH`, the config installs `tree-sitter-cli` via Mason on first start and then builds the parsers. To use your own CLI instead:
```
npm install -g tree-sitter-cli
```
Then run `:TSUpdate` in nvim and restart.

### Starlark
Highlighting and the include-aware `gd` work out of the box. For the LSP, run `:MasonInstall starlark-rust` (Mason builds it with `cargo`, so a Rust toolchain is needed).

### Machine-local settings
`lua/paddy/local.lua` is gitignored. When it exists, `lua/paddy/init.lua` loads it after everything else, so it can override the tracked config. `vim.lsp.config()` merges tables but replaces lists, so repeat the whole list when changing one (for example gopls `directoryFilters`).

### Go in a Bazel monorepo
gopls loads packages with `go list` by default, which knows nothing about Bazel `BUILD` files or Bazel-generated sources. rules_go ships a packages driver that answers gopls from Bazel instead (see the [rules_go editor setup](https://github.com/bazelbuild/rules_go/wiki/Editor-setup)):

1. Add a launcher script, e.g. `tools/gopackagesdriver.sh`, and make it executable:
   ```bash
   #!/usr/bin/env bash
   exec bazel run -- @rules_go//go/tools/gopackagesdriver "${@}"
   ```
   In a `WORKSPACE`-based repo, use `@io_bazel_rules_go` instead of `@rules_go`.
2. Export `GOPACKAGESDRIVER` (the script's absolute path) in the shell that starts `nvim`, e.g. with direnv. gopls runs with `-remote=auto`, so Neovim instances share one gopls daemon; `lazy.lua` passes each instance's `GOPACKAGESDRIVER` (or `off` when unset) to it through gopls's `env` setting.
3. gopls skips `bazel-bin`, `bazel-out` and `bazel-testlogs`. Bazel also creates a `bazel-<workspace directory name>` symlink to its execroot, and `directoryFilters` only treats `**` as a wildcard (`-bazel-*` matches only a directory literally named `bazel-*`), so list it per checkout in `lua/paddy/local.lua`:
   ```lua
   vim.lsp.config("gopls", {
   	settings = {
   		gopls = {
   			directoryFilters = { "-bazel-bin", "-bazel-out", "-bazel-testlogs", "-bazel-myrepo" },
   		},
   	},
   })
   ```
4. If the repo puts a `go` wrapper script on `PATH` that editor tools shouldn't use, export `VIM_PATH` as a `PATH` with a plain Go SDK first; `set.lua` makes it the `PATH` of Neovim and the tools it starts, while the shell keeps its own.
