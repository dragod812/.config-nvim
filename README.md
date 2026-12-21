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
