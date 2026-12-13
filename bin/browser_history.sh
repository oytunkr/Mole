#!/bin/bash
# Delete the browsing history of Safari and Chromium-based browsers. Bookmarks, saved
# passwords, cookies and settings are never targeted. Deleting is permanent and
# needs a typed confirmation in a terminal.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/core/common.sh"

# "Folder|process name". Safari lives in ~/Library/Safari, the others under
# Application Support.
HISTORY_BROWSERS=(
    "Safari|Safari"
    "Google/Chrome|Google Chrome"
    "Microsoft Edge|Microsoft Edge"
    "BraveSoftware/Brave-Browser|Brave Browser"
)
HISTORY_FILE_NAMES=(
    "History" "History-journal" "Visited Links"
    "Top Sites" "Top Sites-journal" "Shortcuts" "Shortcuts-journal"
    "Network Action Predictor" "Network Action Predictor-journal"
)

# The write-ahead files go before the database, so a partial failure never
# leaves an old log beside a new database.
SAFARI_FILE_NAMES=(
    "History.db-wal" "History.db-shm" "History.db" "Downloads.plist" "TopSites.plist"
)

say() {
    if [[ "$(mole_ui_lang)" == "tr" ]]; then
        printf '%s\n' "$2"
    else
        printf '%s\n' "$1"
    fi
}

# Only a clear "no such process" counts as closed.
browser_is_closed() {
    local rc=0
    pgrep -x "$1" > /dev/null 2>&1 || rc=$?
    [[ $rc -eq 1 ]] || return 1
    [[ "$1" != "Safari" ]] || safari_database_is_idle
}

# A system helper can hold Safari's database after Safari quits. lsof exits 1
# with no output when nothing has it open; anything else counts as in use.
safari_database_is_idle() {
    local db="$HOME/Library/Safari/History.db" out rc=0
    [[ -e "$db" ]] || return 0
    out=$(run_with_timeout 10 lsof -t -- "$db" 2> /dev/null) || rc=$?
    [[ $rc -eq 1 && -z "$out" ]]
}

# Print the history files of one browser, one per line, from its profiles.
browser_history_files() {
    local root="$HOME/Library/Application Support/$1" profile name
    if [[ "$1" == "Safari" ]]; then
        for name in "${SAFARI_FILE_NAMES[@]}"; do
            profile="$HOME/Library/Safari/$name"
            [[ -f "$profile" && ! -L "$profile" ]] && printf '%s\n' "$profile"
        done
        return 0
    fi
    for profile in "$root/Default" "$root/Profile "*; do
        [[ -d "$profile" && ! -L "$profile" ]] || continue
        for name in "${HISTORY_FILE_NAMES[@]}"; do
            [[ -f "$profile/$name" && ! -L "$profile/$name" ]] && printf '%s\n' "$profile/$name"
        done
    done
    return 0
}

# The shared deletion guard keeps a database it cannot prove closed, and that
# proof needs admin access. All Safari files must pass before any is deleted.
safari_history_is_deletable() {
    local file
    ensure_sudo_session "Checking that nothing holds Safari history needs admin access" || return 1
    while IFS= read -r file; do
        validate_path_for_deletion "$file" 2> /dev/null || return 1
    done < <(browser_history_files "Safari")
}

delete_browser_history() {
    local entry folder process file removed=0 failed=0
    for entry in "${HISTORY_BROWSERS[@]}"; do
        folder="${entry%%|*}" process="${entry#*|}"
        [[ -n "$(browser_history_files "$folder")" ]] || continue
        # Checked again here: the browser may have been opened meanwhile.
        if ! browser_is_closed "$process"; then
            say "Skipped $process: running or its history is in use." "$process atlandı: açık veya geçmişi kullanımda."
            continue
        fi
        if [[ "$folder" == "Safari" ]] && ! safari_history_is_deletable; then
            say "Skipped Safari: could not verify its history is closed. Use Safari > History > Clear History." \
                "Safari atlandı: geçmişin kapalı olduğu doğrulanamadı. Safari > Geçmiş > Geçmişi Sil'i kullanın."
            stop_sudo_session
            continue
        fi
        while IFS= read -r file; do
            if safe_remove "$file" true; then
                removed=$((removed + 1))
            else
                failed=$((failed + 1))
            fi
        done < <(browser_history_files "$folder")
        [[ "$folder" != "Safari" ]] || stop_sudo_session
    done
    say "Deleted $removed files, $failed failed." "$removed dosya silindi, $failed silinemedi."
    [[ $failed -eq 0 ]]
}

main() {
    local dry_run=false
    case "${1:-}" in
        "") ;;
        "--dry-run" | "-n") dry_run=true ;;
        "--help" | "-h")
            echo "Usage: mo browser-history [--dry-run]"
            echo ""
            echo "Permanently delete Safari, Chrome, Edge and Brave browsing and download history."
            echo "Bookmarks, passwords and cookies are kept."
            return 0
            ;;
        *)
            echo "Unknown option for mo browser-history: $1" >&2
            return 1
            ;;
    esac

    export MOLE_CURRENT_COMMAND="browser-history"
    echo ""
    say "Browser History" "Tarayıcı Geçmişi"
    echo ""

    local entry folder process count found=0 ready=0
    if [[ -d "$HOME/Library/Safari" ]] && ! ls "$HOME/Library/Safari" > /dev/null 2>&1; then
        say "  Safari: no access. Give Terminal Full Disk Access in System Settings." \
            "  Safari: erişim yok. Sistem Ayarları'ndan Terminal'e Tam Disk Erişimi verin."
    fi
    for entry in "${HISTORY_BROWSERS[@]}"; do
        folder="${entry%%|*}" process="${entry#*|}"
        count=$(browser_history_files "$folder" | grep -c . || true)
        [[ $count -gt 0 ]] || continue
        found=$((found + 1))
        if browser_is_closed "$process"; then
            ready=$((ready + 1))
            say "  $process: $count history files" "  $process: $count geçmiş dosyası"
        else
            say "  $process: running or in use, quit it (Cmd+Q) and retry shortly" \
                "  $process: açık veya kullanımda, kapatıp (Cmd+Q) biraz sonra tekrar deneyin"
        fi
    done
    if [[ $found -eq 0 ]]; then
        say "No browser history found." "Tarayıcı geçmişi bulunamadı."
        return 0
    fi

    echo ""
    say "Deleted: browsing history, download list, address bar suggestions." \
        "Silinecek: gezinme geçmişi, indirme listesi, adres çubuğu önerileri."
    say "Kept: bookmarks, passwords, cookies, downloaded files." \
        "Kalacak: yer imleri, şifreler, çerezler, indirilen dosyalar."
    say "With sync on, history may stay in your account or come back." \
        "Eşitleme açıksa geçmiş hesabınızda kalabilir veya geri gelebilir."
    say "Safari with iCloud sync may get history back. Firefox is not covered." \
        "iCloud eşitlemesi Safari geçmişini geri getirebilir. Firefox kapsam dışı."

    if [[ "$dry_run" == "true" ]]; then
        say "Dry run, nothing was deleted." "Önizleme, hiçbir şey silinmedi."
        return 0
    fi
    [[ $ready -gt 0 ]] || return 0
    if [[ ! -t 0 || ! -t 1 ]]; then
        say "A terminal is needed to confirm, nothing was deleted." \
            "Onay için terminal gerekli, hiçbir şey silinmedi." >&2
        return 1
    fi

    local expected="yes" answer=""
    echo ""
    if [[ "$(mole_ui_lang)" == "tr" ]]; then
        expected="evet"
        printf "KALICI silmek için evet yazıp Enter'a basın (başka her şey iptal): "
    else
        printf 'Type yes and press Enter to delete PERMANENTLY (anything else cancels): '
    fi
    drain_pending_input
    IFS= read -r answer || answer=""
    if [[ "$answer" != "$expected" ]]; then
        say "Canceled, nothing was deleted." "İptal edildi, hiçbir şey silinmedi."
        return 0
    fi
    trap stop_sudo_session EXIT
    delete_browser_history
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
