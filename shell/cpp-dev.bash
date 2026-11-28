# shellcheck shell=bash
# C++ / CMake workflow helpers. Sourced by init.bash. Run `cpphelp` for a summary.
#
# Build directories follow <project>/build/<config>. Directories created by
# VS Code CMake Tools (build/, out/build/<preset>/) are picked up as well, so
# the terminal and the editor can share one build tree.
#
# Tunables (set in ~/.config/cppdev-shell/local.bash):
#   CPPDEV_CC / CPPDEV_CXX            compilers for cmk          (clang / clang++)
#   CPPDEV_CXX_STD                    standard for cxxrun        (c++23)
#   CPPDEV_LINK_COMPILE_COMMANDS=0    do not link compile_commands.json into the project root

declare -gA _CPPDEV_ACTIVE 2>/dev/null || true

_cppdev_err() { printf '\033[1;31mcppdev:\033[0m %s\n' "$*" >&2; }
_cppdev_say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# Project root: the git toplevel when it has a CMakeLists.txt, otherwise the
# nearest ancestor directory that has one.
_cppdev_root() {
    local top dir
    if top="$(git rev-parse --show-toplevel 2>/dev/null)" && [[ -f "$top/CMakeLists.txt" ]]; then
        printf '%s\n' "$top"
        return 0
    fi
    dir="$PWD"
    while [[ -n "$dir" ]]; do
        if [[ -f "$dir/CMakeLists.txt" ]]; then
            printf '%s\n' "$dir"
            return 0
        fi
        dir="${dir%/*}"
    done
    _cppdev_err "no CMakeLists.txt found in $PWD or any parent directory"
    return 1
}

# Lists configured build directories for a project, newest first.
_cppdev_builddirs() {
    local root="$1" cache
    local caches=()
    for cache in "$root"/build/CMakeCache.txt "$root"/build/*/CMakeCache.txt "$root"/out/build/*/CMakeCache.txt; do
        [[ -f "$cache" ]] && caches+=("$cache")
    done
    ((${#caches[@]})) || return 0
    # shellcheck disable=SC2012 # paths come from globs above; ls -t gives mtime order
    ls -t -- "${caches[@]}" | while IFS= read -r cache; do
        printf '%s\n' "${cache%/CMakeCache.txt}"
    done
}

# Active build directory: the one chosen with cmk/cmuse in this shell, else the
# most recently configured one.
_cppdev_builddir() {
    local root="$1" dir
    dir="${_CPPDEV_ACTIVE[$root]:-}"
    if [[ -n "$dir" && -f "$dir/CMakeCache.txt" ]]; then
        printf '%s\n' "$dir"
        return 0
    fi
    dir="$(_cppdev_builddirs "$root" | head -n 1)"
    [[ -n "$dir" ]] || return 1
    printf '%s\n' "$dir"
}

_cppdev_link_compile_commands() {
    local root="$1" dir="$2"
    [[ "${CPPDEV_LINK_COMPILE_COMMANDS:-1}" == "1" ]] || return 0
    [[ -f "$dir/compile_commands.json" ]] || return 0
    # Never replace a real file; only create or retarget our own symlink.
    if [[ -L "$root/compile_commands.json" || ! -e "$root/compile_commands.json" ]]; then
        ln -sfn -- "$dir/compile_commands.json" "$root/compile_commands.json"
    fi
}

_cppdev_presets() {
    local root="$1"
    [[ -f "$root/CMakePresets.json" || -f "$root/CMakeUserPresets.json" ]] || return 0
    (cd -- "$root" && cmake --list-presets 2>/dev/null) | sed -n 's/^ *"\([^"]*\)".*/\1/p'
}

# cmk [config|preset] [extra cmake args...]
# Configure. config is debug (default), release, relwithdebinfo, minsizerel,
# asan (ASan+UBSan) or tsan. Anything else is treated as a CMake preset name.
cmk() {
    local root config dir build_type san_flags=""
    root="$(_cppdev_root)" || return 1
    config="${1:-}"
    if (($#)); then shift; fi

    if [[ -z "$config" ]]; then
        local presets
        presets="$(_cppdev_presets "$root")"
        if [[ -n "$presets" ]] && command -v fzf >/dev/null 2>&1; then
            config="$(printf '%s\n' "$presets" | fzf --prompt='configure preset> ' --height=40%)" || return 130
        else
            config="debug"
        fi
    fi

    case "${config,,}" in
        debug) build_type="Debug" ;;
        release) build_type="Release" ;;
        relwithdebinfo) build_type="RelWithDebInfo" ;;
        minsizerel) build_type="MinSizeRel" ;;
        asan)
            build_type="Debug"
            san_flags="-fsanitize=address,undefined -fno-omit-frame-pointer"
            ;;
        tsan)
            build_type="RelWithDebInfo"
            san_flags="-fsanitize=thread -fno-omit-frame-pointer"
            ;;
        *)
            _cppdev_say "cmake --preset $config"
            (cd -- "$root" && cmake --preset "$config" "$@") || return
            dir="$(_cppdev_builddirs "$root" | head -n 1)"
            if [[ -n "$dir" ]]; then
                _CPPDEV_ACTIVE[$root]="$dir"
                _cppdev_link_compile_commands "$root" "$dir"
            fi
            return 0
            ;;
    esac

    dir="$root/build/${config,,}"
    local args=(
        -S "$root" -B "$dir" -G Ninja --no-warn-unused-cli
        "-DCMAKE_BUILD_TYPE=$build_type"
        "-DCMAKE_C_COMPILER=${CPPDEV_CC:-clang}"
        "-DCMAKE_CXX_COMPILER=${CPPDEV_CXX:-clang++}"
        -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
    )
    if command -v ccache >/dev/null 2>&1; then
        args+=(-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache)
    fi
    if command -v mold >/dev/null 2>&1; then
        args+=(-DCMAKE_LINKER_TYPE=MOLD)
    elif command -v ld.lld >/dev/null 2>&1; then
        args+=(-DCMAKE_LINKER_TYPE=LLD)
    fi
    if [[ -n "$san_flags" ]]; then
        args+=(
            "-DCMAKE_C_FLAGS=$san_flags" "-DCMAKE_CXX_FLAGS=$san_flags"
            "-DCMAKE_EXE_LINKER_FLAGS=$san_flags" "-DCMAKE_SHARED_LINKER_FLAGS=$san_flags"
        )
    fi

    _cppdev_say "configuring ${config,,} in ${dir/#$HOME/\~}"
    cmake "${args[@]}" "$@" || return
    _CPPDEV_ACTIVE[$root]="$dir"
    _cppdev_link_compile_commands "$root" "$dir"
}

# Resolve the active build directory, configuring a debug tree if none exists.
_cppdev_ensure_builddir() {
    local root="$1" dir
    if ! dir="$(_cppdev_builddir "$root")"; then
        cmk debug >&2 || return
        dir="$(_cppdev_builddir "$root")" || return
    fi
    printf '%s\n' "$dir"
}

# cmb [target...]  build the active build directory.
cmb() {
    local root dir
    root="$(_cppdev_root)" || return 1
    dir="$(_cppdev_ensure_builddir "$root")" || return
    if (($#)); then
        cmake --build "$dir" --target "$@"
    else
        cmake --build "$dir"
    fi
}

# cmt [ctest args...]  build, then run tests.
cmt() {
    local root dir
    root="$(_cppdev_root)" || return 1
    dir="$(_cppdev_ensure_builddir "$root")" || return
    cmake --build "$dir" || return
    ctest --test-dir "$dir" --output-on-failure "$@"
}

# Executables produced in a build directory, relative paths.
_cppdev_executables() {
    local dir="$1"
    find "$dir" -type f -executable \
        -not -path '*/CMakeFiles/*' -not -path '*/_deps/*' \
        -not -name '*.so' -not -name '*.so.*' -not -name '*.sh' -not -name '*.py' \
        -printf '%P\n' 2>/dev/null | sort
}

# Prints the path of the executable for a target name, or lets you pick one.
_cppdev_find_exe() {
    local dir="$1" name="${2:-}" matches
    if [[ -n "$name" ]]; then
        matches="$(_cppdev_executables "$dir" | awk -v n="$name" -F/ '$NF == n')"
    else
        matches="$(_cppdev_executables "$dir")"
    fi
    if [[ -z "$matches" ]]; then
        _cppdev_err "no executable${name:+ named $name} found under $dir"
        return 1
    fi
    if [[ "$matches" == *$'\n'* ]]; then
        if command -v fzf >/dev/null 2>&1; then
            matches="$(printf '%s\n' "$matches" | fzf --prompt='run> ' --height=40%)" || return 130
        else
            _cppdev_err "several executables match; name one of:"
            printf '  %s\n' "$matches" >&2
            return 1
        fi
    fi
    printf '%s/%s\n' "$dir" "$matches"
}

# cmr [target] [args...]  build a target and run it. With no target, pick one.
cmr() {
    local root dir exe target="${1:-}"
    root="$(_cppdev_root)" || return 1
    dir="$(_cppdev_ensure_builddir "$root")" || return
    if (($#)); then shift; fi
    if [[ -n "$target" ]]; then
        cmake --build "$dir" --target "$target" || return
    else
        cmake --build "$dir" || return
    fi
    exe="$(_cppdev_find_exe "$dir" "$target")" || return
    _cppdev_say "${exe/#$HOME/\~} $*"
    "$exe" "$@"
}

# cmdbg [target] [args...]  build a target and open it in gdb (or lldb).
cmdbg() {
    local root dir exe target="${1:-}"
    root="$(_cppdev_root)" || return 1
    dir="$(_cppdev_ensure_builddir "$root")" || return
    if (($#)); then shift; fi
    if [[ -n "$target" ]]; then
        cmake --build "$dir" --target "$target" || return
    else
        cmake --build "$dir" || return
    fi
    exe="$(_cppdev_find_exe "$dir" "$target")" || return
    if command -v gdb >/dev/null 2>&1; then
        command gdb -q --args "$exe" "$@"
    elif command -v lldb >/dev/null 2>&1; then
        lldb -- "$exe" "$@"
    else
        _cppdev_err "neither gdb nor lldb is installed"
        return 1
    fi
}

# cmuse [dir]  choose the active build directory for this shell.
cmuse() {
    local root dir dirs
    root="$(_cppdev_root)" || return 1
    if [[ -n "${1:-}" ]]; then
        if [[ -f "$root/build/$1/CMakeCache.txt" ]]; then
            dir="$root/build/$1"
        else
            dir="$(realpath -- "$1" 2>/dev/null)"
        fi
    else
        dirs="$(_cppdev_builddirs "$root")"
        if [[ -z "$dirs" ]]; then
            _cppdev_err "no configured build directories; run cmk first"
            return 1
        fi
        if command -v fzf >/dev/null 2>&1; then
            dir="$(printf '%s\n' "$dirs" | fzf --prompt='build dir> ' --height=40%)" || return 130
        else
            printf '%s\n' "$dirs"
            return 0
        fi
    fi
    if [[ ! -f "$dir/CMakeCache.txt" ]]; then
        _cppdev_err "$dir is not a configured build directory"
        return 1
    fi
    _CPPDEV_ACTIVE[$root]="$dir"
    _cppdev_link_compile_commands "$root" "$dir"
    _cppdev_say "active build directory: ${dir/#$HOME/\~}"
}

# cmclean [--purge]  clean the active build directory, or delete it with --purge.
cmclean() {
    local root dir
    root="$(_cppdev_root)" || return 1
    dir="$(_cppdev_builddir "$root")" || {
        _cppdev_err "nothing to clean"
        return 1
    }
    if [[ "${1:-}" == "--purge" ]]; then
        # Only ever delete a configured build tree that lives inside the project.
        if [[ "$dir" != "$root"/* || ! -f "$dir/CMakeCache.txt" ]]; then
            _cppdev_err "refusing to delete $dir"
            return 1
        fi
        rm -rf -- "$dir"
        unset "_CPPDEV_ACTIVE[$root]"
        _cppdev_say "removed ${dir/#$HOME/\~}"
    else
        cmake --build "$dir" --target clean
    fi
}

# cxxrun file.cpp [args...]  compile one file with warnings + sanitizers and run it.
cxxrun() {
    if [[ -z "${1:-}" || ! -f "$1" ]]; then
        _cppdev_err "usage: cxxrun file.cpp [args...]"
        return 2
    fi
    local src="$1" out status
    shift
    out="$(mktemp "${TMPDIR:-/tmp}/cxxrun.XXXXXX")" || return
    if "${CPPDEV_CXX:-clang++}" "-std=${CPPDEV_CXX_STD:-c++23}" -Wall -Wextra -Wpedantic -g -O1 \
        -fsanitize=address,undefined -fno-omit-frame-pointer "$src" -o "$out"; then
        "$out" "$@"
        status=$?
    else
        status=$?
    fi
    rm -f -- "$out"
    return "$status"
}

_cppdev_source_regex='\.(c|h|cc|cpp|cxx|hh|hpp|hxx|ipp|tpp|ixx|cppm)$'

# cfmt [--all]  clang-format the C/C++ files you changed (or every tracked one).
cfmt() {
    local root files
    root="$(git rev-parse --show-toplevel 2>/dev/null)" || {
        _cppdev_err "cfmt works inside a git repository"
        return 1
    }
    if [[ "${1:-}" == "--all" ]]; then
        files="$(git -C "$root" ls-files | grep -E "$_cppdev_source_regex")"
    else
        files="$({
            git -C "$root" diff --name-only --diff-filter=d HEAD 2>/dev/null
            git -C "$root" ls-files --others --exclude-standard
        } | sort -u | grep -E "$_cppdev_source_regex")"
    fi
    if [[ -z "$files" ]]; then
        _cppdev_say "no C/C++ files to format"
        return 0
    fi
    (cd -- "$root" && printf '%s\n' "$files" | xargs -d '\n' clang-format -i) || return
    _cppdev_say "formatted $(printf '%s\n' "$files" | wc -l) file(s)"
}

# ctidy [files or regexes...]  clang-tidy using the active build's compile database.
ctidy() {
    local root dir runner
    root="$(_cppdev_root)" || return 1
    dir="$(_cppdev_ensure_builddir "$root")" || return
    runner="$(compgen -c run-clang-tidy | sort -V | tail -n 1)"
    if [[ -z "$runner" ]]; then
        _cppdev_err "run-clang-tidy is not installed"
        return 1
    fi
    (cd -- "$root" && "$runner" -quiet -p "$dir" "$@")
}

cpphelp() {
    cat <<'EOF'
C++ workflow helpers (run from anywhere inside a CMake project)

  cmk [config|preset] [cmake args]  configure: debug (default), release, relwithdebinfo,
                                    minsizerel, asan, tsan, or a CMake preset name
  cmb [target...]                   build the active build directory
  cmt [ctest args]                  build, then run tests
  cmr [target] [args]               build and run an executable (fuzzy pick with no target)
  cmdbg [target] [args]             build and debug in gdb / lldb
  cmuse [dir]                       switch the active build directory
  cmclean [--purge]                 clean, or delete the active build directory
  cxxrun file.cpp [args]            compile one file with ASan + UBSan and run it
  cfmt [--all]                      clang-format changed (or all tracked) C/C++ files
  ctidy [files]                     clang-tidy against the active compile database

Navigation and search
  z <dir> / zi                      jump to a frequent directory (zoxide)
  cdr                               cd to the git repository root
  Ctrl-R / Ctrl-T / Alt-C           fuzzy history / files / directories (fzf)
  ll, la, lt                        long, all, and tree listings (eza)
  gs, gd, gl, lg                    git status / diff / log / lazygit

Konsole
  Ctrl+click a path or file:line:col in compiler output to open it in VS Code
  Ctrl+Shift+PgUp / PgDn            jump between prompts

Overrides: ~/.config/cppdev-shell/local.bash
EOF
}

# ----------------------------------------------------------------- completion
_cppdev_complete_cmk() {
    local cur="${COMP_WORDS[COMP_CWORD]}" root words="debug release relwithdebinfo minsizerel asan tsan"
    ((COMP_CWORD == 1)) || return 0
    if root="$(_cppdev_root 2>/dev/null)"; then
        words+=" $(_cppdev_presets "$root" | tr '\n' ' ')"
    fi
    mapfile -t COMPREPLY < <(compgen -W "$words" -- "$cur")
}

_cppdev_complete_targets() {
    local cur="${COMP_WORDS[COMP_CWORD]}" root dir targets
    root="$(_cppdev_root 2>/dev/null)" || return 0
    dir="$(_cppdev_builddir "$root")" || return 0
    [[ -f "$dir/build.ninja" ]] || return 0
    targets="$(ninja -C "$dir" -t targets all 2>/dev/null |
        sed -n 's/^\([A-Za-z0-9_.+-]*\): .*/\1/p' | grep -vE '\.(o|a|so|ninja|txt|cmake)$|^cmake_|^edit_cache$|^rebuild_cache$')"
    mapfile -t COMPREPLY < <(compgen -W "$targets" -- "$cur")
}

_cppdev_complete_first_target() {
    ((COMP_CWORD == 1)) || {
        mapfile -t COMPREPLY < <(compgen -f -- "${COMP_WORDS[COMP_CWORD]}")
        return 0
    }
    _cppdev_complete_targets
}

complete -F _cppdev_complete_cmk cmk
complete -F _cppdev_complete_targets cmb
complete -o filenames -F _cppdev_complete_first_target cmr cmdbg
