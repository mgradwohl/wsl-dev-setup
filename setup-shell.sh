#!/usr/bin/env bash
set -Eeuo pipefail

# Terminal setup for C++ development on Ubuntu (native, Kubuntu/Konsole, or WSL).
#
# What it does (every step is idempotent and safe to rerun):
#   - installs prompt and CLI tools from the Ubuntu archive (starship, zoxide, eza, fzf, ...)
#   - installs the JetBrainsMono Nerd Font for the current user
#   - installs the bash configuration from shell/ to ~/.config/cppdev-shell and
#     sources it from a marked block at the end of ~/.bashrc
#   - on KDE: adds a "C++ Dev" Konsole profile (Catppuccin Mocha) and makes it the default
#   - points the VS Code integrated terminal at the Nerd Font so prompt glyphs render
#
# Usage:
#   ./setup-shell.sh              apply
#   ./setup-shell.sh --check      show what would change, change nothing
#   ./setup-shell.sh --uninstall  remove the ~/.bashrc block and restore the Konsole default
#
# Optional environment variables (1/0):
#   INSTALL_SHELL_PACKAGES=1        apt-install missing CLI tools (needs sudo)
#   INSTALL_NERD_FONT=1             download and install JetBrainsMono Nerd Font
#   CONFIGURE_KONSOLE=1             write the Konsole profile and colour scheme
#   SET_KONSOLE_DEFAULT=1           make the profile Konsole's default
#   CONFIGURE_VSCODE_TERMINAL_FONT=1  set terminal.integrated.fontFamily if it is unset
#   CHECK_ONLY=0                    same as --check

INSTALL_SHELL_PACKAGES="${INSTALL_SHELL_PACKAGES:-1}"
INSTALL_NERD_FONT="${INSTALL_NERD_FONT:-1}"
CONFIGURE_KONSOLE="${CONFIGURE_KONSOLE:-1}"
SET_KONSOLE_DEFAULT="${SET_KONSOLE_DEFAULT:-1}"
CONFIGURE_VSCODE_TERMINAL_FONT="${CONFIGURE_VSCODE_TERMINAL_FONT:-1}"
CHECK_ONLY="${CHECK_ONLY:-0}"
UNINSTALL=0

NERD_FONT_VERSION="v3.4.0"
NERD_FONT_ARCHIVE="JetBrainsMono.tar.xz"
NERD_FONT_SHA256="ef552a3e638f25125c6ad4c51176a6adcdce295ab1d2ffacf0db060caf8c1582"
NERD_FONT_FAMILY="JetBrainsMono Nerd Font"
FALLBACK_FONT_FAMILY="Hack"

SHELL_PACKAGES=(
    starship zoxide eza bat fd-find fzf ripgrep git-delta direnv bash-completion lazygit
)

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
INSTALL_DIR="${CONFIG_HOME}/cppdev-shell"
BASHRC="${HOME}/.bashrc"
BLOCK_BEGIN="# >>> cppdev-shell (managed by wsl-dev-setup/setup-shell.sh) >>>"
BLOCK_END="# <<< cppdev-shell <<<"
KONSOLE_PROFILE_NAME="C++ Dev"
KONSOLE_PROFILE_FILE="CppDev.profile"
KONSOLE_SCHEME_FILE="CatppuccinMocha.colorscheme"
KONSOLE_PREVIOUS_DEFAULT_FILE="${INSTALL_DIR}/konsole-previous-default"

CURRENT_STEP="startup"
WARNINGS=()
BACKUP_STAMP="$(date +%Y%m%d-%H%M%S)"

trap 'printf "\n\033[1;31mERROR:\033[0m step \"%s\" failed (line %s)\n" "$CURRENT_STEP" "$LINENO" >&2' ERR

log() { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
ok() { printf '\033[1;32m✔\033[0m %s\n' "$*"; }
plan() { printf '\033[1;36m•\033[0m would %s\n' "$*"; }
warn() {
    WARNINGS+=("$*")
    printf '\033[1;33mWARNING:\033[0m %s\n' "$*" >&2
}
die() {
    printf '\n\033[1;31mERROR:\033[0m %s\n' "$*" >&2
    exit 1
}
command_exists() { command -v "$1" >/dev/null 2>&1; }
is_wsl() { grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null; }
checking() { [[ "$CHECK_ONLY" == "1" ]]; }

backup_file() {
    local file="$1"
    [[ -e "$file" ]] || return 0
    cp -p -- "$file" "${file}.bak-${BACKUP_STAMP}"
    ok "Backed up ${file} to ${file}.bak-${BACKUP_STAMP}"
}

parse_args() {
    local arg
    for arg in "$@"; do
        case "$arg" in
            --check) CHECK_ONLY=1 ;;
            --uninstall) UNINSTALL=1 ;;
            -h | --help)
                sed -n '4,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
                exit 0
                ;;
            *) die "Unknown argument: ${arg} (try --help)" ;;
        esac
    done

    local name
    for name in INSTALL_SHELL_PACKAGES INSTALL_NERD_FONT CONFIGURE_KONSOLE SET_KONSOLE_DEFAULT \
        CONFIGURE_VSCODE_TERMINAL_FONT CHECK_ONLY; do
        [[ "${!name}" =~ ^[01]$ ]] || die "${name} must be 0 or 1."
    done
}

# ------------------------------------------------------------------- packages
install_packages() {
    CURRENT_STEP="install shell packages"
    [[ "$INSTALL_SHELL_PACKAGES" == "1" ]] || return 0
    command_exists apt-get || {
        warn "apt-get not found; skipping package installation."
        return 0
    }

    local package missing=() unavailable=()
    for package in "${SHELL_PACKAGES[@]}"; do
        if [[ "$(dpkg-query -W -f='${Status}' "$package" 2>/dev/null || true)" == "install ok installed" ]]; then
            continue
        fi
        if apt-cache show "$package" >/dev/null 2>&1; then
            missing+=("$package")
        else
            unavailable+=("$package")
        fi
    done

    if ((${#unavailable[@]} > 0)); then
        warn "Not packaged for this Ubuntu release (skipped): ${unavailable[*]}"
    fi
    if ((${#missing[@]} == 0)); then
        ok "Shell packages already installed"
        return 0
    fi

    local install_cmd="sudo apt-get install -y --no-install-recommends ${missing[*]}"
    if checking; then
        plan "run: ${install_cmd}"
        return 0
    fi
    if [[ -t 0 ]] || sudo -n true 2>/dev/null; then
        log "Installing: ${missing[*]}"
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
        ok "Shell packages installed"
    else
        warn "sudo needs a terminal here. Run this, then open a new shell: ${install_cmd}"
    fi
}

# Ubuntu installs bat as batcat and fd as fdfind; expose the usual names.
link_short_names() {
    CURRENT_STEP="link bat and fd"
    local pair real short
    for pair in "batcat:bat" "fdfind:fd"; do
        real="${pair%%:*}"
        short="${pair##*:}"
        command_exists "$real" || continue
        command_exists "$short" && continue
        if checking; then
            plan "link ~/.local/bin/${short} -> $(command -v "$real")"
            continue
        fi
        mkdir -p "${HOME}/.local/bin"
        ln -sfn "$(command -v "$real")" "${HOME}/.local/bin/${short}"
        ok "Linked ~/.local/bin/${short} -> ${real}"
    done
}

# ----------------------------------------------------------------------- font
nerd_font_installed() {
    command_exists fc-list || return 1
    # Captured first: with pipefail, grep -q closing the pipe early would fail the test.
    local families
    families="$(fc-list : family 2>/dev/null || true)"
    [[ "$families" == *"$NERD_FONT_FAMILY"* ]]
}

# True when the font is installed, or when a check-only run would install it.
nerd_font_expected() {
    nerd_font_installed || { checking && [[ "$INSTALL_NERD_FONT" == "1" ]]; }
}

install_nerd_font() {
    CURRENT_STEP="install nerd font"
    [[ "$INSTALL_NERD_FONT" == "1" ]] || return 0
    if nerd_font_installed; then
        ok "${NERD_FONT_FAMILY} already installed"
        return 0
    fi

    local url="https://github.com/ryanoasis/nerd-fonts/releases/download/${NERD_FONT_VERSION}/${NERD_FONT_ARCHIVE}"
    local font_dir="${DATA_HOME}/fonts/JetBrainsMonoNerdFont"
    if checking; then
        plan "download ${url} (sha256 verified) into ${font_dir}"
        return 0
    fi
    if ! command_exists curl || ! command_exists fc-cache; then
        warn "curl and fontconfig are required to install the Nerd Font; skipping."
        return 0
    fi

    local tmp
    tmp="$(mktemp -d)"
    log "Downloading ${NERD_FONT_FAMILY} ${NERD_FONT_VERSION}"
    if ! curl -fsSL --retry 3 -o "${tmp}/${NERD_FONT_ARCHIVE}" "$url"; then
        rm -rf -- "$tmp"
        warn "Could not download ${url}; prompt glyphs will not render until a Nerd Font is installed."
        return 0
    fi
    if ! printf '%s  %s\n' "$NERD_FONT_SHA256" "${tmp}/${NERD_FONT_ARCHIVE}" | sha256sum --check --status; then
        rm -rf -- "$tmp"
        die "Checksum mismatch for ${NERD_FONT_ARCHIVE}; refusing to install it."
    fi
    mkdir -p "$font_dir"
    tar -xJf "${tmp}/${NERD_FONT_ARCHIVE}" -C "$font_dir" --wildcards --no-same-owner '*.ttf'
    rm -rf -- "$tmp"
    fc-cache -f "$font_dir" >/dev/null
    ok "Installed ${NERD_FONT_FAMILY} to ${font_dir}"
    if is_wsl; then
        warn "WSL: terminals render with Windows fonts. Install ${NERD_FONT_FAMILY} on Windows too and select it in Windows Terminal."
    fi
}

terminal_font_family() {
    if nerd_font_expected; then
        printf '%s\n' "$NERD_FONT_FAMILY"
    else
        printf '%s\n' "$FALLBACK_FONT_FAMILY"
    fi
}

# --------------------------------------------------------------- shell config
install_shell_config() {
    CURRENT_STEP="install shell configuration"
    local file src dst changed=0
    for file in init.bash cpp-dev.bash starship.toml; do
        src="${SCRIPT_DIR}/shell/${file}"
        dst="${INSTALL_DIR}/${file}"
        [[ -r "$src" ]] || die "Missing ${src}; run this script from a full checkout."
        if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
            continue
        fi
        changed=1
        if checking; then
            plan "install ${dst}"
            continue
        fi
        mkdir -p "$INSTALL_DIR"
        install -m 0644 "$src" "$dst"
    done

    if [[ ! -e "${INSTALL_DIR}/local.bash" ]]; then
        if checking; then
            plan "create ${INSTALL_DIR}/local.bash for personal overrides"
        else
            mkdir -p "$INSTALL_DIR"
            cat >"${INSTALL_DIR}/local.bash" <<'EOF'
# Personal shell overrides. Sourced last by init.bash; setup-shell.sh never overwrites it.
# Examples:
#   export CPPDEV_CXX=g++            # compiler used by cmk / cxxrun
#   export CPPDEV_CXX_STD=c++26
#   export CPPDEV_KONSOLE_SEMANTIC=0 # disable Konsole prompt marks
EOF
        fi
    fi

    if ! checking; then
        if ((changed)); then ok "Installed shell configuration to ${INSTALL_DIR}"; else ok "Shell configuration already current"; fi
    fi
}

configure_bashrc() {
    CURRENT_STEP="configure ~/.bashrc"
    if [[ -f "$BASHRC" ]] && grep -qF "$BLOCK_BEGIN" "$BASHRC"; then
        ok "${BASHRC} already sources the shell configuration"
        return 0
    fi
    if checking; then
        plan "append a marked block to ${BASHRC} that sources ${INSTALL_DIR}/init.bash"
        return 0
    fi
    backup_file "$BASHRC"
    local separator=""
    [[ -s "$BASHRC" ]] && separator=$'\n'
    {
        printf '%s' "$separator"
        printf '%s\n' "$BLOCK_BEGIN"
        # shellcheck disable=SC2016 # written literally; expanded when ~/.bashrc runs
        printf '[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/cppdev-shell/init.bash" ] && . "${XDG_CONFIG_HOME:-$HOME/.config}/cppdev-shell/init.bash"\n'
        printf '%s\n' "$BLOCK_END"
    } >>"$BASHRC"
    ok "Added the cppdev-shell block to ~/.bashrc"
}

# -------------------------------------------------------------------- konsole
kde_tool() {
    local tool
    for tool in "$1"6 "$1"5; do
        if command_exists "$tool"; then
            printf '%s\n' "$tool"
            return 0
        fi
    done
    return 1
}

configure_konsole() {
    CURRENT_STEP="configure konsole"
    [[ "$CONFIGURE_KONSOLE" == "1" ]] || return 0
    if ! command_exists konsole; then
        return 0
    fi

    local konsole_dir="${DATA_HOME}/konsole"
    local profile="${konsole_dir}/${KONSOLE_PROFILE_FILE}"
    local scheme="${konsole_dir}/${KONSOLE_SCHEME_FILE}"
    local font editor_lines="" tmp
    font="$(terminal_font_family)"
    if command_exists code; then
        # Ctrl+click on path:line:col in compiler output opens it in VS Code.
        editor_lines=$'TextEditorCmd=6\nTextEditorCmdCustom=code --goto PATH:LINE:COLUMN\n'
    fi

    tmp="$(mktemp)"
    cat >"$tmp" <<EOF
[Appearance]
AntiAliasFonts=true
BoldIntense=true
ColorScheme=${KONSOLE_SCHEME_FILE%.colorscheme}
Font=${font},11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
LineSpacing=1
UseFontLineChararacters=true

[Cursor Options]
CursorShape=1

[General]
Name=${KONSOLE_PROFILE_NAME}
Parent=FALLBACK/
LocalTabTitleFormat=%d : %n
RemoteTabTitleFormat=(%u) %H
StartInCurrentSessionDir=true
TerminalColumns=140
TerminalMargin=6
TerminalRows=40

[Interaction Options]
${editor_lines}TrimTrailingSpacesInSelectedText=true
UnderlineFilesEnabled=true

[Scrolling]
HighlightScrolledLines=false
HistoryMode=1
HistorySize=100000

[Terminal Features]
BlinkingCursorEnabled=false
EOF

    if checking; then
        cmp -s "${SCRIPT_DIR}/konsole/${KONSOLE_SCHEME_FILE}" "$scheme" || plan "install ${scheme}"
        cmp -s "$tmp" "$profile" || plan "write Konsole profile ${profile} (font: ${font})"
    else
        mkdir -p "$konsole_dir"
        install -m 0644 "${SCRIPT_DIR}/konsole/${KONSOLE_SCHEME_FILE}" "$scheme"
        if cmp -s "$tmp" "$profile"; then
            ok "Konsole profile \"${KONSOLE_PROFILE_NAME}\" already current"
        else
            install -m 0644 "$tmp" "$profile"
            ok "Wrote Konsole profile \"${KONSOLE_PROFILE_NAME}\" (font: ${font})"
        fi
    fi
    rm -f -- "$tmp"

    [[ "$SET_KONSOLE_DEFAULT" == "1" ]] || return 0
    local kread kwrite current
    if ! kread="$(kde_tool kreadconfig)" || ! kwrite="$(kde_tool kwriteconfig)"; then
        warn "kwriteconfig not found; choose \"${KONSOLE_PROFILE_NAME}\" in Konsole > Settings > Manage Profiles."
        return 0
    fi
    current="$("$kread" --file konsolerc --group "Desktop Entry" --key DefaultProfile 2>/dev/null || true)"
    if [[ "$current" == "$KONSOLE_PROFILE_FILE" ]]; then
        ok "\"${KONSOLE_PROFILE_NAME}\" is already the default Konsole profile"
        return 0
    fi
    if checking; then
        plan "make \"${KONSOLE_PROFILE_NAME}\" the default Konsole profile (currently: ${current:-system default})"
        return 0
    fi
    mkdir -p "$INSTALL_DIR"
    printf '%s\n' "$current" >"$KONSOLE_PREVIOUS_DEFAULT_FILE"
    "$kwrite" --file konsolerc --group "Desktop Entry" --key DefaultProfile "$KONSOLE_PROFILE_FILE"
    ok "\"${KONSOLE_PROFILE_NAME}\" is now the default Konsole profile (was: ${current:-system default})"
}

# -------------------------------------------------------------------- vs code
# The starship prompt uses Nerd Font glyphs. VS Code's integrated terminal uses
# the editor font unless terminal.integrated.fontFamily is set, so set it when
# (and only when) the user has not chosen a terminal font themselves.
configure_vscode_terminal_font() {
    CURRENT_STEP="configure vs code terminal font"
    [[ "$CONFIGURE_VSCODE_TERMINAL_FONT" == "1" ]] || return 0
    local hint="set \"terminal.integrated.fontFamily\": \"'${NERD_FONT_FAMILY}', monospace\" in VS Code settings"
    if is_wsl; then
        warn "WSL: VS Code settings live on Windows. After installing the font there, ${hint}."
        return 0
    fi
    nerd_font_expected || return 0
    command_exists python3 || return 0

    local settings found=0
    for settings in "${CONFIG_HOME}/Code/User/settings.json" "${CONFIG_HOME}/Code - Insiders/User/settings.json" \
        "${CONFIG_HOME}/VSCodium/User/settings.json"; do
        [[ -d "$(dirname -- "$settings")" ]] || continue
        found=1
        local result
        result="$(
            python3 - "$settings" "'${NERD_FONT_FAMILY}', monospace" "$CHECK_ONLY" "$BACKUP_STAMP" <<'PY'
import json, os, shutil, sys

path, family, check_only, stamp = sys.argv[1:5]
key = "terminal.integrated.fontFamily"
data = {}
if os.path.exists(path):
    try:
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
        data = json.loads(text) if text.strip() else {}
    except (OSError, ValueError):
        print("unparsed")
        sys.exit(0)
    if not isinstance(data, dict):
        print("unparsed")
        sys.exit(0)
if key in data:
    print("kept")
    sys.exit(0)
if check_only == "1":
    print("would-set")
    sys.exit(0)
if os.path.exists(path):
    shutil.copy2(path, f"{path}.bak-{stamp}")
data[key] = family
with open(path, "w", encoding="utf-8") as handle:
    json.dump(data, handle, indent=4)
    handle.write("\n")
print("set")
PY
        )"
        case "$result" in
            set) ok "Set the VS Code terminal font in ${settings} (backup alongside)" ;;
            kept) ok "VS Code terminal font already chosen in ${settings}; left unchanged" ;;
            would-set) plan "set terminal.integrated.fontFamily in ${settings}" ;;
            *) warn "${settings} has comments or is not plain JSON; to render prompt glyphs, ${hint}." ;;
        esac
    done
    ((found)) || true
}

# ------------------------------------------------------------------ uninstall
uninstall() {
    CURRENT_STEP="uninstall"
    if [[ -f "$BASHRC" ]] && grep -qF "$BLOCK_BEGIN" "$BASHRC"; then
        backup_file "$BASHRC"
        local tmp
        tmp="$(mktemp)"
        awk -v begin="$BLOCK_BEGIN" -v end="$BLOCK_END" '
            $0 == begin { skipping = 1; next }
            $0 == end { skipping = 0; next }
            !skipping { print }
        ' "$BASHRC" >"$tmp"
        cat "$tmp" >"$BASHRC"
        rm -f -- "$tmp"
        ok "Removed the cppdev-shell block from ~/.bashrc"
    else
        ok "${BASHRC} has no cppdev-shell block"
    fi

    local kread kwrite current previous=""
    if command_exists konsole && kread="$(kde_tool kreadconfig)" && kwrite="$(kde_tool kwriteconfig)"; then
        current="$("$kread" --file konsolerc --group "Desktop Entry" --key DefaultProfile 2>/dev/null || true)"
        if [[ "$current" == "$KONSOLE_PROFILE_FILE" ]]; then
            [[ -r "$KONSOLE_PREVIOUS_DEFAULT_FILE" ]] && previous="$(<"$KONSOLE_PREVIOUS_DEFAULT_FILE")"
            if [[ -n "$previous" ]]; then
                "$kwrite" --file konsolerc --group "Desktop Entry" --key DefaultProfile "$previous"
            else
                "$kwrite" --file konsolerc --group "Desktop Entry" --key DefaultProfile --delete
            fi
            ok "Restored the default Konsole profile (${previous:-system default})"
        fi
    fi

    cat <<EOF

Left in place (remove by hand if you want them gone):
  ${INSTALL_DIR}
  ${DATA_HOME}/konsole/${KONSOLE_PROFILE_FILE} and ${KONSOLE_SCHEME_FILE}
  ${DATA_HOME}/fonts/JetBrainsMonoNerdFont
  installed apt packages and the VS Code terminal font setting
EOF
}

show_summary() {
    CURRENT_STEP="summary"
    if ((${#WARNINGS[@]} > 0)); then
        log "Warnings recap"
        local index=1 warning
        for warning in "${WARNINGS[@]}"; do
            printf '  %d) %s\n' "$index" "$warning"
            ((index++)) || true
        done
    fi
    if checking; then
        printf '\nCheck only: nothing was changed.\n'
        return 0
    fi
    cat <<'EOF'

Shell setup complete. Open a new terminal tab (or run: source ~/.bashrc), then try:
  cpphelp          list the C++ workflow helpers
  cmk && cmb       configure and build the CMake project you are in
EOF
}

main() {
    parse_args "$@"
    if [[ "$UNINSTALL" == "1" ]]; then
        uninstall
        return 0
    fi
    log "C++ shell setup$(checking && printf ' (check only)' || true)"
    install_packages
    link_short_names
    install_nerd_font
    install_shell_config
    configure_bashrc
    configure_konsole
    configure_vscode_terminal_font
    show_summary
}

main "$@"
