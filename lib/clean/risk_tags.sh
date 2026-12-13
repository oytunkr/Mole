#!/bin/bash
# Risk labels for the cleanup preview shown before the confirmation. Read-only:
# the labels come from the section and the path, never from file contents, and
# change nothing about what gets deleted.

# Print "level<TAB>path<TAB>note" for every entry of a preview list.
# R = personal data, gone for good; Y = check it (also anything unrecognised);
# G = a cache, log or temporary file that is normally recreated.
mole_classify_preview_list() {
    MOLE_RISK_HOME="$2" LC_ALL=C awk '
        BEGIN { home = ENVIRON["MOLE_RISK_HOME"] "/" }
        /^=== .* ===$/ { section = tolower(substr($0, 5, length($0) - 8)); next }
        /^\// {
            path = $0; note = ""
            at = index($0, "  # ")
            if (at) { path = substr($0, 1, at - 1); note = substr($0, at + 4) }
            gsub(/[[:cntrl:]]/, "?", path)
            gsub(/[[:cntrl:]]/, "?", note)
            low = tolower(path) "/"
            rel = index(path, home) == 1 ? substr(path, length(home) + 1) "/" : ""

            if (low ~ /\/\.trash(es)?\// || low ~ /\/mobilesync\/backup\// || section ~ /backup|time machine/)
                level = "R"
            else if (low ~ /\/__pycache__\//)
                level = "G"
            else if (rel ~ /^(Documents|Desktop|Downloads|Pictures|Movies|Music|Library\/Mobile Documents|Library\/CloudStorage)\//)
                level = "R"
            else if (section ~ /leftover|large file/ || low ~ /model/ || note ~ /[0-9]GB/)
                level = "Y"
            else if (low ~ /\/(caches?|cache_data|cacheddata|[a-z]*gpucache|code cache|logs?|_logs|tmp|temporaryitems|go-build)\// || low ~ /\.log\/$/)
                level = "G"
            else
                level = "Y"
            printf "%s\t%s\t%s\n", level, path, note
        }
    ' "$1"
}

# Show the labelled summary for the preview list in $1; the whole labelled list
# is written next to it as clean-risk.txt.
# shellcheck disable=SC2153  # Colors come from lib/core/base.sh.
mole_print_risk_summary() {
    local list="$1" lang="$2"
    local report="${list%/*}/clean-risk.txt"
    local red="PERMANENT LOSS" yellow="CHECK" green="RECREATED" more="more in" items="items"
    local unavailable="Risk labels are unavailable, review the list above yourself."
    local outside="Tools that clean with their own command (Homebrew, npm, pip, Go) may not be listed here."
    if [[ "$lang" == "tr" ]]; then
        red="GERİ GELMEZ" yellow="KONTROL EDİN" green="YENİDEN OLUŞUR" more="satır daha:" items="öğe"
        unavailable="Risk etiketleri çıkarılamadı, yukarıdaki listeyi kendiniz kontrol edin."
        outside="Kendi komutuyla temizlenen araçlar (Homebrew, npm, pip, Go) bu listede olmayabilir."
    fi

    echo ""
    if [[ ! -r "$list" ]] ||
        ! (
            umask 077
            mole_classify_preview_list "$list" "$MOLE_USER_HOME" > "$report"
        ) 2> /dev/null; then
        echo -e "${YELLOW}${ICON_WARNING}${NC} $unavailable"
        return 0
    fi

    local level label color count limit path note
    for level in R Y G; do
        case "$level" in
            R) label="$red" color="$RED" limit=50 ;;
            Y) label="$yellow" color="$YELLOW" limit=30 ;;
            G) label="$green" color="$GREEN" limit=0 ;;
        esac
        count=$(LC_ALL=C awk -F '\t' -v level="$level" '$1 == level { n++ } END { print n + 0 }' "$report")
        echo -e "${color}● ${label}${NC}: $count $items"
        [[ $limit -gt 0 && $count -gt 0 ]] || continue
        while IFS=$'\t' read -r _ path note; do
            printf '    %s  (%s)\n' "$(mole_tilde_path "$path")" "$note"
        done < <(LC_ALL=C awk -F '\t' -v level="$level" -v limit="$limit" '$1 == level && n++ < limit' "$report")
        if [[ $count -gt $limit ]]; then
            echo -e "    ${GRAY}+$((count - limit)) $more $(mole_tilde_path "$report")${NC}"
        fi
    done
    echo -e "${GRAY}${outside}${NC}"
}
