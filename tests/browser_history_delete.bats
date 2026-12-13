#!/usr/bin/env bats

load 'helpers/common'

setup_file() {
    mole_test_setup_home browser-history-home
}

teardown_file() {
    mole_test_teardown_home
}

setup() {
    PROFILE="$HOME/Library/Application Support/Google/Chrome/Default"
    mkdir -p "$PROFILE"
    local name
    for name in "History" "Visited Links" "Bookmarks" "Cookies" "Login Data" "Preferences"; do
        echo data > "$PROFILE/$name"
    done
}

# $1 is the status of the mocked pgrep: 0 running, 1 closed, 2 probe failed.
run_history() {
    local pgrep_rc="$1" call="$2"
    # shellcheck disable=SC2016  # Expanded by the inner shell.
    run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 MOLE_LANG=en /bin/bash -c '
        source "$1/bin/browser_history.sh"
        eval "pgrep() { return $2; }"
        eval "$3"
    ' _ "$PROJECT_ROOT" "$pgrep_rc" "$call"
}

@test "browser history deletion keeps bookmarks, cookies, passwords and settings" {
    run_history 1 delete_browser_history
    [ "$status" -eq 0 ] || { echo "$output"; return 1; }
    [ ! -e "$PROFILE/History" ] || return 1
    [ ! -e "$PROFILE/Visited Links" ] || return 1
    local name
    for name in "Bookmarks" "Cookies" "Login Data" "Preferences"; do
        [ -f "$PROFILE/$name" ] || return 1
    done
}

@test "browser history is kept while the browser runs or the check fails" {
    local rc
    for rc in 0 2; do
        run_history "$rc" delete_browser_history
        [ -f "$PROFILE/History" ] || return 1
    done
}

@test "browser history dry run and non-terminal run delete nothing" {
    run_history 1 "main --dry-run"
    [ "$status" -eq 0 ] || { echo "$output"; return 1; }
    [ -f "$PROFILE/History" ] || return 1
    run_history 1 main
    [ "$status" -eq 1 ] || { echo "$output"; return 1; }
    [ -f "$PROFILE/History" ] || return 1
}

@test "Safari history is deleted only when admin access proves it closed" {
    local safari="$HOME/Library/Safari" name
    mkdir -p "$safari"
    for name in History.db History.db-wal Downloads.plist Bookmarks.plist; do
        echo data > "$safari/$name"
    done
    local idle='lsof() { return 1; }; run_with_timeout() { shift; "$@"; }; '
    local admin='ensure_sudo_session() { return 0; }; '

    # No admin access, then a database that is open: nothing of Safari goes.
    run_history 1 "$idle delete_browser_history"
    [ -f "$safari/History.db" ] && [ -f "$safari/Downloads.plist" ] || return 1
    run_history 1 "$idle $admin _mole_paths_have_open_handle() { return 0; }; delete_browser_history"
    [ -f "$safari/History.db" ] && [ -f "$safari/Downloads.plist" ] || return 1

    run_history 1 "$idle $admin _mole_paths_have_open_handle() { return 1; }; delete_browser_history"
    [ "$status" -eq 0 ] || { echo "$output"; return 1; }
    [ ! -e "$safari/History.db" ] || return 1
    [ ! -e "$safari/History.db-wal" ] || return 1
    [ ! -e "$safari/Downloads.plist" ] || return 1
    [ -f "$safari/Bookmarks.plist" ] || return 1
}
