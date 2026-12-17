# shellcheck shell=bash
# no-python-path.sh — sourced by tests that need a machine without python3.
# make_no_python_path <dir>: fill <dir> with links to the basic tools the scripts use, but not
# python3 and not any scanner. Use it as the whole PATH.

make_no_python_path() {
    local dir="$1" tool found
    mkdir -p "$dir"
    for tool in bash env sh cat grep sed awk head tail tr cut sort find dirname basename mktemp rm mv cp \
        mkdir ls date wc php; do
        found="$(command -v "$tool" 2>/dev/null)" || continue
        case "$found" in /*) ln -sf "$found" "$dir/$tool" ;; esac
    done
}
