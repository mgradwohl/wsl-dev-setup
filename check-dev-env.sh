#!/usr/bin/env bash
set -uo pipefail

# Reports the C++ toolchain this machine actually has: each tool's version,
# the minimum it is held to, and where it resolves on PATH. Changes nothing.
#
# Usage:
#   ./check-dev-env.sh
#
# Exit status is 1 when a required tool is missing or too old, 0 otherwise.
# Recommended and optional rows never fail the check.
#
# Optional environment variables:
#   LLVM_VERSION=23         LLVM major the clang tools must be at or above
#   MIN_CMAKE_VERSION=3.29  and likewise MIN_NINJA_VERSION, MIN_CCACHE_VERSION,
#                           MIN_GIT_VERSION, MIN_PYTHON_VERSION
#   NO_COLOR=1              plain output

MIN_LLVM_VERSION="${LLVM_VERSION:-23}"
MIN_CMAKE_VERSION="${MIN_CMAKE_VERSION:-3.29}"
MIN_NINJA_VERSION="${MIN_NINJA_VERSION:-1.11}"
MIN_CCACHE_VERSION="${MIN_CCACHE_VERSION:-4.9.1}"
MIN_GIT_VERSION="${MIN_GIT_VERSION:-2.30}"
MIN_PYTHON_VERSION="${MIN_PYTHON_VERSION:-3.14}"

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    RED=$'\033[1;31m' GREEN=$'\033[1;32m' YELLOW=$'\033[1;33m' DIM=$'\033[2m' BOLD=$'\033[1m' NC=$'\033[0m'
else
    RED="" GREEN="" YELLOW="" DIM="" BOLD="" NC=""
fi

FAILED=0
WARNED=0
LLVM_MAJORS=()

# version_ge ACTUAL MINIMUM
version_ge() {
    [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n 1)" == "$2" ]]
}

# First dotted number in a tool's version output. The output is captured
# before matching so an early-exiting reader cannot fail the pipeline.
tool_version() {
    local output
    output="$("$@" 2>&1 || true)"
    [[ "$output" =~ ([0-9]+(\.[0-9]+)+) ]] || [[ "$output" =~ ([0-9]+) ]] || return 1
    printf '%s\n' "${BASH_REMATCH[1]}"
}

# row STATE NAME VERSION NOTE PATH   (STATE: ok | warn | fail)
row() {
    local state="$1" name="$2" version="$3" note="$4" path="$5" mark colour
    case "$state" in
        ok) mark="✔" colour="$GREEN" ;;
        warn)
            mark="!" colour="$YELLOW"
            WARNED=1
            ;;
        *)
            mark="✘" colour="$RED"
            FAILED=1
            ;;
    esac
    printf '%s%s%s %s%-18s%s %-10s %-22s %s%s%s\n' \
        "$colour" "$mark" "$NC" "$BOLD" "$name" "$NC" "${version:--}" "$note" "$DIM" "$path" "$NC"
}

# check LEVEL NAME MINIMUM COMMAND [VERSION_ARG]
# LEVEL is required, recommended or optional. An empty MINIMUM only checks presence.
check() {
    local level="$1" name="$2" minimum="$3" cmd="$4" version_arg="${5:---version}"
    local path version problem="fail"
    [[ "$level" == "required" ]] || problem="warn"

    path="$(command -v "$cmd" 2>/dev/null || true)"
    if [[ -z "$path" ]]; then
        if [[ "$level" == "optional" ]]; then
            printf '%s-%s %s%-18s%s %-10s %s\n' "$DIM" "$NC" "$BOLD" "$name" "$NC" "-" "${DIM}not installed (optional)${NC}"
        else
            row "$problem" "$name" "" "not found ($level)" ""
        fi
        return 1
    fi

    version="$(tool_version "$cmd" "$version_arg" || true)"
    if [[ -n "$minimum" ]]; then
        if [[ -z "$version" ]]; then
            row "$problem" "$name" "?" "need >= $minimum" "$path"
            return 1
        fi
        if ! version_ge "$version" "$minimum"; then
            row "$problem" "$name" "$version" "need >= $minimum" "$path"
            return 1
        fi
        row ok "$name" "$version" ">= $minimum" "$path"
    else
        row ok "$name" "$version" "" "$path"
    fi
    return 0
}

# LLVM tools are held to the LLVM major and remembered for the skew check.
check_llvm() {
    local level="$1" name="$2" cmd="${3:-$2}" path version
    check "$level" "$name" "$MIN_LLVM_VERSION" "$cmd" || true
    path="$(command -v "$cmd" 2>/dev/null || true)"
    [[ -n "$path" ]] || return 0
    version="$(tool_version "$cmd" --version || true)"
    [[ -n "$version" ]] && LLVM_MAJORS+=("${name}=${version%%.*}")
    return 0
}

# compile_check LEVEL NAME NOTE FLAGS...   builds and runs a one-line program.
compile_check() {
    local level="$1" name="$2" note="$3" tmp problem="fail"
    shift 3
    [[ "$level" == "required" ]] || problem="warn"
    command -v clang++ >/dev/null 2>&1 || return 0
    tmp="$(mktemp -d)"
    if printf '#include <vector>\nint main() { std::vector<int> v{1, 2, 3}; return v.size() == 3 ? 0 : 1; }\n' |
        clang++ -x c++ -std=c++23 "$@" - -o "$tmp/probe" >/dev/null 2>&1 && "$tmp/probe"; then
        row ok "$name" "" "$note" ""
    else
        row "$problem" "$name" "" "does not build ($level)" "clang++ $*"
    fi
    rm -rf -- "$tmp"
}

section() { printf '\n%s%s%s\n' "$BOLD" "$1" "$NC"; }

main() {
    printf '%sC++ development environment check%s\n' "$BOLD" "$NC"

    section "Build tools"
    check required cmake "$MIN_CMAKE_VERSION" cmake || true
    check required ninja "$MIN_NINJA_VERSION" ninja || true
    check required git "$MIN_GIT_VERSION" git || true
    check recommended ccache "$MIN_CCACHE_VERSION" ccache || true
    check recommended python3 "$MIN_PYTHON_VERSION" python3 || true
    check recommended pkg-config "" pkg-config || true
    check optional mold "" mold || true

    section "LLVM ${MIN_LLVM_VERSION}+ toolchain"
    check_llvm required clang
    check_llvm required clang++
    check_llvm required clangd
    check_llvm required clang-format
    check_llvm required clang-tidy
    check_llvm required lld ld.lld
    check_llvm recommended lldb
    check_llvm recommended clang-scan-deps
    check_llvm recommended llvm-ar
    check_llvm recommended llvm-cov
    check_llvm recommended llvm-profdata
    check_llvm recommended llvm-symbolizer
    check recommended run-clang-tidy "" run-clang-tidy --help || true

    section "Compiler runtimes"
    compile_check required "libstdc++" "builds and runs"
    compile_check recommended "libc++" "builds and runs" -stdlib=libc++
    compile_check recommended "sanitizers" "ASan + UBSan link" -fsanitize=address,undefined
    compile_check recommended "lld link" "-fuse-ld=lld works" -fuse-ld=lld

    section "Debugging and terminal tools"
    check recommended gdb "" gdb || true
    check optional gh "" gh || true
    check optional starship "" starship || true
    check optional fzf "" fzf || true
    check optional ripgrep "" rg || true
    check optional zoxide "" zoxide || true
    check optional eza "" eza || true
    check optional delta "" delta || true
    check optional direnv "" direnv || true

    # One clang with another release's lldb or llvm-symbolizer is the usual
    # result of a partial update-alternatives registration.
    local entry major reference="" skew=()
    for entry in "${LLVM_MAJORS[@]}"; do
        major="${entry##*=}"
        [[ "${entry%%=*}" == "clang" ]] && reference="$major"
    done
    if [[ -n "$reference" ]]; then
        for entry in "${LLVM_MAJORS[@]}"; do
            [[ "${entry##*=}" == "$reference" ]] || skew+=("${entry%%=*} ${entry##*=}")
        done
    fi
    if ((${#skew[@]} > 0)); then
        WARNED=1
        printf '\n%sLLVM version skew:%s clang is %s, but: %s\n' "$YELLOW" "$NC" "$reference" "$(
            IFS=,
            printf '%s' "${skew[*]}" | sed 's/,/, /g'
        )"
        printf '  Rerun bootstrap-wsl-dev.sh to register every tool with update-alternatives.\n'
    fi

    printf '\n'
    if ((FAILED)); then
        printf '%sSome required tools are missing or out of date.%s Run ./bootstrap-wsl-dev.sh to install them.\n' "$RED" "$NC"
        return 1
    fi
    if ((WARNED)); then
        printf '%sAll required tools are present.%s Rows marked ! are recommended and worth fixing.\n' "$GREEN" "$NC"
    else
        printf '%sAll required tools are present.%s\n' "$GREEN" "$NC"
    fi
    return 0
}

main "$@"
