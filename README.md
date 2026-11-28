# WSL C++ Dev Setup (Clang-first)

Bootstrap a modern **C++ on Ubuntu** environment (WSL or native) with a **clang/clangd-first** workflow for **VS Code**.

## What this gives you

- Ubuntu bootstrap (24.04+), in WSL or on a native install
- LLVM/Clang 23, the current stable release; falls back to `apt.llvm.org` when the selected version is not in Ubuntu repos
- CMake 3.29 or newer, from Kitware's APT repository when Ubuntu's package is older (24.04 ships 3.28)
- `check-dev-env.sh`, a read-only report of every tool's version against its minimum
- `update-alternatives` registration so `clang`, `clang++`, `clangd`, `clang-tidy`, etc. resolve to the selected LLVM major
- VS Code setup flow for WSL (optional Windows install + optional extension install)
- Interactive optional-tool selection at startup (all prompts are collected before package installs begin)
- Optional generation of `.vscode/settings.json` + `.vscode/extensions.json`
- Optional terminal setup for bash (`setup-shell.sh`): starship prompt, fuzzy history/file search, `cmk`/`cmb`/`cmt` CMake helpers, and a Konsole profile on KDE
- Safe reruns (idempotent design)

> No Microsoft C/C++ language server by default. This setup is **all clang, all the time**.

---

## Requirements

- Ubuntu 24.04 or newer
- Either WSL2 on Windows 11, or a native install (Kubuntu and other flavours included)

The Windows-side steps (installing VS Code with winget) only run under WSL.

---

## Quick start

```bash
git clone https://github.com/mgradwohl/wsl-dev-setup.git
cd wsl-dev-setup
chmod +x bootstrap-wsl-dev.sh
./bootstrap-wsl-dev.sh
```

The script will ask which optional tool groups you want.

---

## Non-interactive usage

Use env vars to skip prompts and force choices:

```bash
INSTALL_OPTIONAL_TOOLS_PROMPT=0 \
CHECK_ONLY=1 \
INSTALL_GIT_LFS=1 \
INSTALL_GITHUB_CLI=1 \
INSTALL_COPILOT_TOOLS=1 \
INSTALL_DOCS_TOOLS=0 \
INSTALL_IWYU=1 \
INSTALL_PROFILING_TOOLS=0 \
INSTALL_PROFILE_PERFORMANCE=1 \
INSTALL_PROFILE_RELIABILITY=1 \
INSTALL_PROFILE_TESTING=1 \
GENERATE_VSCODE_SETTINGS=1 \
./bootstrap-wsl-dev.sh
```

---

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `LLVM_VERSION` | `23` | Current stable LLVM; `latest` resolves the newest stable major available (currently 23), and numeric values `>=22` select an explicit release |
| `INSTALL_KITWARE_CMAKE` | unset | Unset: use Kitware's APT repository only when Ubuntu's CMake is older than 3.29. `1` forces it, `0` forbids it |
| `INSTALL_WINDOWS_VSCODE` | `1` | Install Windows VS Code through winget when in WSL |
| `INSTALL_VSCODE_EXTENSIONS` | `1` | Install recommended clangd/CMake extensions |
| `INSTALL_VSCODE_EXT_CLANGD` | unset | Install `llvm-vs-code-extensions.vscode-clangd` (`1`/`0`); defaults to `1` when `INSTALL_VSCODE_EXTENSIONS=1` |
| `INSTALL_VSCODE_EXT_CMAKE_TOOLS` | unset | Install `ms-vscode.cmake-tools` (`1`/`0`); defaults to `1` when `INSTALL_VSCODE_EXTENSIONS=1` |
| `INSTALL_VSCODE_EXT_CMAKE_SYNTAX` | unset | Install `twxs.cmake` (`1`/`0`); defaults to `1` when `INSTALL_VSCODE_EXTENSIONS=1` |
| `INSTALL_OPTIONAL_TOOLS_PROMPT` | `1` | Ask for optional tool groups at startup (interactive terminals) |
| `CHECK_ONLY` | `0` | Print a complete installation plan and exit without making install/config changes (`1`/`0`) |
| `INSTALL_GIT_LFS` | unset | Force Git LFS install (`1`/`0`) |
| `INSTALL_GITHUB_CLI` | unset | Force the current GitHub CLI (`gh`) from its official APT repository (`1`/`0`) |
| `INSTALL_COPILOT_TOOLS` | unset | Force install of the common Copilot tools bundle (`1`/`0`) |
| `INSTALL_DOCS_TOOLS` | unset | Force Doxygen + Graphviz install (`1`/`0`) |
| `INSTALL_IWYU` | unset | Force Include-What-You-Use install (`1`/`0`) |
| `INSTALL_PROFILING_TOOLS` | unset | Force Valgrind + Heaptrack + gperftools install (`1`/`0`) |
| `INSTALL_PROFILE_PERFORMANCE` | unset | Force install of performance bundle (`1`/`0`) |
| `INSTALL_PROFILE_RELIABILITY` | unset | Force install of reliability bundle (`1`/`0`) |
| `INSTALL_PROFILE_TESTING` | unset | Force install of testing bundle (`1`/`0`) |
| `INSTALL_PROFILE_PRODUCTIVITY` | unset | Force install of productivity CLI bundle (`1`/`0`) |
| `INSTALL_SHELL_SETUP` | unset | Run `setup-shell.sh` at the end of bootstrap (`1`/`0`); see [Terminal setup](#terminal-setup-setup-shellsh) |
| `GENERATE_VSCODE_SETTINGS` | unset | Force generation of `.vscode` defaults (`1`/`0`) |

When `INSTALL_IWYU=1`, the script now tries the best available package candidate for your selected LLVM major (`include-what-you-use-<major>`, then `include-what-you-use`, then `iwyu`). If none are available on your release, it logs a clear warning and continues.

Tool profile bundles:
- Performance: `mold`, `hyperfine`, `hotspot`, and perf helpers when available.
- Reliability: `cppcheck`, `bear`, and ELF/debug diagnostics helpers when available.
- Testing: `lcov`, `gcovr`, `catch2`, and `libgtest-dev` when available.
- Productivity: `ripgrep`, `fd-find`, `bat`, `fzf`, `yq`, `tree`, `shellcheck`, `shfmt`, `htop`, `btop`, `ncdu`, and `tmux` when available.
- Common Copilot tools: `git-delta`, `universal-ctags`, `entr`, `cloc`, `sqlite3`, `direnv`, `pipx`, `zsh`, and `bash-completion` when available.

Check-only mode (`CHECK_ONLY=1`) prints a full action plan and exits before installs or configuration changes.

When `INSTALL_OPTIONAL_TOOLS_PROMPT=1` in an interactive terminal and `INSTALL_VSCODE_EXTENSIONS=1`, the script asks at startup whether to install each recommended VS Code extension individually.

Runtime output behavior:
- After apt metadata refresh, the script prints a compact "Resolved LLVM selection" line instead of reprinting the full startup summary.
- Optional LLVM package availability warnings are grouped to reduce output noise.
- Optional LLVM package resolution uses a tiered strategy: exact version in current repos, then exact version via `apt.llvm.org`, then unversioned fallback packages only when their detected major is at least `(requested_major - 1)`.
- External APT repositories are configured with dedicated keyrings whose signing-key fingerprints are verified before installation.
- A final "Warnings recap" is printed at the end when non-fatal warnings occurred.
- Tool version checks now distinguish non-zero exits from unavailable commands.
- A one-line toolchain summary is printed near the end (optional fallback used/rejected/missing + alternatives configured/skipped).

---

## Where the minimums come from

The floors track what a current C++23 project needs, using [tasksmack](https://github.com/mgradwohl/tasksmack) as the reference: Clang 23 with libc++, CMake 3.29, ccache 4.9.1, Git 2.30 and Python 3.14. Project-specific libraries (GUI, libbpf, systemd headers) are left to each project's own setup script.

---

## Should you generate `.vscode` defaults?

If you are unsure, choose **No** first.

Choose **Yes** when:
- you are starting a new repo
- you want a ready-to-go clangd + CMake + Ninja baseline
- you do not already have custom workspace settings

Choose **No** when:
- your project already has `.vscode/settings.json` and/or `.vscode/extensions.json`
- you want to keep editor config fully manual

The script never overwrites existing `.vscode` files.

---

## After install

Verify (bootstrap runs this for you at the end, and you can rerun it any time):

```bash
./check-dev-env.sh
```

It lists each tool with its version, the minimum it is held to, and where it resolves on `PATH`, then builds and runs a one-line program against libstdc++, libc++, the sanitizers and lld. It changes nothing.

| Level | Tools | Effect when missing or too old |
|---|---|---|
| Required | `cmake` >= 3.29, `ninja` >= 1.11, `git` >= 2.30, `clang`, `clang++`, `clangd`, `clang-format`, `clang-tidy`, `ld.lld` at LLVM 23+ | Exit status 1 |
| Recommended | `ccache` >= 4.9.1, `python3` >= 3.14, `lldb`, `clang-scan-deps`, `llvm-ar`, `llvm-cov`, `llvm-profdata`, `llvm-symbolizer`, `run-clang-tidy`, `gdb`, libc++, sanitizer runtimes | Warning |
| Optional | `mold`, `gh`, and the terminal tools | Listed only |

It also warns about **LLVM version skew**: unversioned tools that resolve to a different LLVM major than `clang` (for example `clang` 23 with `lldb` 22). That happens when only some tools were registered with `update-alternatives`; bootstrap registers the whole set.

The minimums can be overridden with `LLVM_VERSION`, `MIN_CMAKE_VERSION`, `MIN_NINJA_VERSION`, `MIN_CCACHE_VERSION`, `MIN_GIT_VERSION` and `MIN_PYTHON_VERSION`.

Open the current directory in VS Code (from WSL):

```bash
code .
```

Recommended CMake configure:

```bash
cmake -S . -B build \
  -G Ninja \
  -DCMAKE_C_COMPILER=clang \
  -DCMAKE_CXX_COMPILER=clang++ \
  -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
  -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
```

Build + test:

```bash
cmake --build build --parallel
ctest --test-dir build --output-on-failure
```

---

## Best practices for WSL C++

- Keep projects under Linux paths (`~/src/...`), not `/mnt/c/...`, for performance.
- Use `clangd` as the language server.
- Keep `compile_commands.json` enabled for reliable clangd indexing.

---

## Terminal setup (`setup-shell.sh`)

Makes bash a comfortable place for C++ work. It runs on native Ubuntu/Kubuntu and in WSL, on its own or from bootstrap (`INSTALL_SHELL_SETUP=1`).

```bash
./setup-shell.sh --check      # show what would change, change nothing
./setup-shell.sh              # apply
./setup-shell.sh --uninstall  # remove the ~/.bashrc block, restore the Konsole default
```

What it sets up:

- **Tools** from the Ubuntu archive: `starship`, `zoxide`, `eza`, `bat`, `fd-find`, `fzf`, `ripgrep`, `git-delta`, `direnv`, `bash-completion`, `lazygit`. Packages a release does not ship are skipped with a warning. `bat` and `fd` are linked into `~/.local/bin` under their usual names.
- **JetBrainsMono Nerd Font** in `~/.local/share/fonts`, downloaded from the pinned Nerd Fonts release and checked against a pinned SHA-256.
- **Bash configuration** in `~/.config/cppdev-shell/`, sourced from one marked block at the end of `~/.bashrc` (a timestamped backup is made first):
  - Starship prompt (Catppuccin Mocha): directory, git branch and state, compiler and CMake versions inside C++ projects, command duration, exit status
  - shared 200k-line history with timestamps, prefix search on Up/Down, case-insensitive completion
  - `fzf` on Ctrl-R / Ctrl-T / Alt-C, `z` directory jumping, `direnv`, `eza` listings
- **Konsole** (when installed): a "C++ Dev" profile with Catppuccin Mocha colours, 100k lines of scrollback, and Ctrl+click on `file:line:col` in compiler output opening that location in VS Code. It becomes the default profile; the previous default stays available under Settings > Manage Profiles.
- **VS Code terminal font**: sets `terminal.integrated.fontFamily` to the Nerd Font, only if you have not set one, so prompt glyphs render in the integrated terminal.

C++ helpers (run `cpphelp` in a new shell for the list):

| Command | What it does |
|---|---|
| `cmk [config\|preset]` | Configure with Ninja + clang + ccache + mold into `build/<config>`. `config` is `debug` (default), `release`, `relwithdebinfo`, `minsizerel`, `asan`, `tsan`; anything else is used as a CMake preset name |
| `cmb [target...]` | Build the active build directory (configures `debug` first if there is none) |
| `cmt [ctest args]` | Build, then run CTest |
| `cmr [target] [args]` | Build and run an executable; with no target, pick one with fzf |
| `cmdbg [target] [args]` | Build and open in gdb (or lldb) |
| `cmuse [dir]` | Switch the active build directory |
| `cmclean [--purge]` | Clean, or delete, the active build directory |
| `cxxrun file.cpp [args]` | Compile one file with warnings, ASan and UBSan, and run it |
| `cfmt [--all]` | `clang-format` the C/C++ files you changed (or all tracked ones) |
| `ctidy [files]` | `run-clang-tidy` against the active compile database |

The helpers work from any subdirectory of a project. They also find build trees made by VS Code CMake Tools (`build/`, `out/build/<preset>/`), and they link `compile_commands.json` into the project root for clangd unless a real file is already there (`CPPDEV_LINK_COMPILE_COMMANDS=0` turns that off; you may want `compile_commands.json` in `.gitignore`).

Editor integrations are left alone by design:

- `CC`, `CXX` and `CMAKE_GENERATOR` are not exported, so CMake Tools kits and presets behave as before.
- The config prints nothing at startup, never replaces the shell, and returns early when VS Code is only resolving the environment.
- No `bash-preexec` or `ble.sh`. VS Code's shell integration (command decorations, run recent command, sticky scroll) works on top of the starship prompt.
- `~/.inputrc` is not touched.

Personal tweaks go in `~/.config/cppdev-shell/local.bash`, which is never overwritten.

| Variable | Default | Meaning |
|---|---|---|
| `INSTALL_SHELL_PACKAGES` | `1` | Install missing CLI tools with apt (needs sudo) |
| `INSTALL_NERD_FONT` | `1` | Download and install JetBrainsMono Nerd Font |
| `CONFIGURE_KONSOLE` | `1` | Write the Konsole profile and colour scheme when Konsole is installed |
| `SET_KONSOLE_DEFAULT` | `1` | Make "C++ Dev" the default Konsole profile |
| `CONFIGURE_VSCODE_TERMINAL_FONT` | `1` | Set the VS Code terminal font if unset |
| `CHECK_ONLY` | `0` | Same as `--check` |

In WSL the terminal is drawn by Windows, so install the Nerd Font on Windows as well and select it in Windows Terminal and VS Code.

The Konsole colour scheme uses the [Catppuccin](https://github.com/catppuccin/catppuccin) Mocha palette (MIT).

---

## Optional CLI utilities worth installing

Yes, installing core terminal utilities is a good idea for daily dev workflows.

Suggested list:
- `ripgrep` (`rg`) for fast code search.
- `fd-find` (`fdfind`) for fast file discovery.
- `bat` for syntax-highlighted file viewing.
- `fzf` for fuzzy history/file selection.
- `jq` and `yq` for JSON/YAML manipulation.
- `tree` for quick directory visualization.
- `shellcheck` and `shfmt` for shell script quality.
- `htop` and `btop` for process/resource inspection.
- `ncdu` for fast disk-usage analysis.
- `tmux` for persistent terminal sessions.

Use `INSTALL_PROFILE_PRODUCTIVITY=1` (or answer Yes at startup) to install this set as part of bootstrap.

---

## Common Copilot tools bundle

Use `INSTALL_COPILOT_TOOLS=1` (or answer Yes at startup) to install a bundle of local tools that are commonly useful when working with Copilot in WSL:

- `git-delta` for readable Git diffs in the terminal
- `universal-ctags` for symbol indexing helpers
- `entr` for file-watching rebuild/test loops
- `cloc` for quick language and size breakdowns
- `sqlite3` for local database inspection
- `direnv` for per-project shell environment loading
- `pipx` for isolated Python CLI tool installs
- `zsh` and `bash-completion` for improved shell/completion support

Post-install behavior:
- configures `git-delta` as the default Git pager
- prints a reminder for enabling `direnv` in `~/.bashrc` or `~/.zshrc`

This bundle intentionally avoids curl-pipe-to-shell installers. The standalone GitHub Copilot CLI, `uv`, `ast-grep`, and a Node.js toolchain are left out unless they can be added later with a clearer packaging and trust story.

---

## Troubleshooting

### `code` command not found

From Windows PowerShell:

```powershell
wsl --shutdown
```

Then reopen Ubuntu and rerun bootstrap if needed.

### LLVM package issues

Rerun bootstrap. It validates the full required LLVM package set for the selected major and falls back to `apt.llvm.org` when Ubuntu repositories are incomplete for that major.

For optional LLVM packages (`lld`, `lldb`, `libc++`, `libc++abi`):
- the script first tries exact versioned names (for example `lld-23`),
- then tries exact versioned names after enabling `apt.llvm.org`,
- then tries unversioned fallbacks only if the package major is recent enough (at least requested major minus one).

### `winget` unavailable

Install VS Code manually on Windows, then rerun with:

```bash
INSTALL_WINDOWS_VSCODE=0 ./bootstrap-wsl-dev.sh
```

---

## What changed recently

- Added `setup-shell.sh`: bash prompt, CLI tools, CMake workflow helpers and a Konsole profile, also runnable on native Ubuntu/Kubuntu
- LLVM defaults to 23, now the stable release; the accepted minimum is 22
- CMake is held to 3.29+, using Kitware's signed APT repository (key fingerprint verified) when Ubuntu's package is older
- `libclang-rt-<N>-dev` is installed so sanitizers, coverage and PGO link under `--no-install-recommends`
- More tools are registered with `update-alternatives` (`ld.lld`, `clang-scan-deps`, `run-clang-tidy`, `lldb-dap`, `llvm-addr2line` and others), and each group is reset to automatic so the selected LLVM wins over an earlier manual choice
- Added `check-dev-env.sh` to verify versions against minimums and flag LLVM version skew
- GitHub CLI installs from GitHub's maintained APT repository instead of Ubuntu's obsolete 2.46 package
- apt.llvm.org support is detected from the requested release endpoint, including Ubuntu 26.04, rather than a hard-coded codename list
- `apt-get full-upgrade` path removed
- Added startup config validation and better failure diagnostics
- Added interactive optional-tool selection
- Kept VS Code extensions clangd/CMake-focused
- Added per-extension runtime prompts for VS Code extension installation
- Added productivity profile bundle for common CLI developer utilities
- Added compact resolved-LLVM summary after metadata refresh
- Grouped optional LLVM warnings and added end-of-run warnings recap
- Improved version reporting to show non-zero exits vs unavailable commands
- Added one-line toolchain summary near completion

---

## Updating

```bash
git pull
./bootstrap-wsl-dev.sh
```

---

## License

Use, modify, and distribute as desired.
