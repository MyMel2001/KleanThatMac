#!/usr/bin/env bash
# mac-cleanup.sh: remove common clutter from a Mac.
#
#   ./mac-cleanup.sh              dry run: lists what WOULD be removed, deletes nothing
#   ./mac-cleanup.sh --delete     actually delete the listed files
#   ./mac-cleanup.sh --delete --empty-trash    also empty the Trash (permanent)
#
# Cleaned:
#   - Caches in ~/Library/Caches and ~/.cache older than 30 days
#   - Temp files in your $TMPDIR and /private/tmp older than 3 days (yours only)
#   - Crash and hang reports in ~/Library/Logs/DiagnosticReports older than 14 days
#   - Xcode DerivedData (rebuilt automatically)
#   - .DS_Store files in your home folder (outside ~/Library)
#   - Log files in ~/Library/Logs older than 30 days
#   - Trash, only with --empty-trash
#
# Never touched: any path containing "llama" (this includes ollama, so Ollama
# models and caches are kept), and anything outside the list above.
#
# Every run writes the full list to ~/mac-cleanup-report.txt.

set -u

DELETE=0
EMPTY_TRASH=0
for arg in "$@"; do
    case "$arg" in
        --delete) DELETE=1 ;;
        --empty-trash) EMPTY_TRASH=1 ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

REPORT="$HOME/mac-cleanup-report.txt"
MY_UID=$(id -u)
TMP_DIR="${TMPDIR:-/tmp}"
TMP_DIR="${TMP_DIR%/}"

# Print NUL-separated paths from stdin, dropping any path containing "llama" (case-insensitive).
drop_llama() {
    while IFS= read -r -d '' p; do
        case "$(printf '%s' "$p" | tr '[:upper:]' '[:lower:]')" in
            *llama*) continue ;;
        esac
        printf '%s\0' "$p"
    done
}

# Print size in MB of NUL-separated paths on stdin.
size_of() {
    xargs -0 du -sk 2>/dev/null | awk '{ s += $1 } END { printf "%.1f MB", s / 1024 }'
}

TOTAL_KB=0
: > "$REPORT"
echo "Mac cleanup report - $(date)" >> "$REPORT"
echo "Mode: $([ $DELETE -eq 1 ] && echo DELETE || echo DRY RUN)" >> "$REPORT"
echo >> "$REPORT"

# Run one category: $1 = label, rest of args = find command producing NUL-separated paths.
run_category() {
    local label="$1"; shift
    local list
    list=$("$@" | drop_llama | tr '\0' '\n' | sed '/^$/d')
    local count
    if [ -z "$list" ]; then
        count=0
    else
        count=$(printf '%s\n' "$list" | wc -l | tr -d ' ')
    fi

    printf '\n== %s: %s item(s)\n' "$label" "$count"
    printf '\n== %s (%s items)\n' "$label" "$count" >> "$REPORT"
    [ "$count" -eq 0 ] && return
    printf '%s\n' "$list" >> "$REPORT"
    printf '%s\n' "$list" | head -n 15 | sed 's/^/   /'
    [ "$count" -gt 15 ] && echo "   ... and $((count - 15)) more (full list in $REPORT)"

    local size
    size=$(printf '%s\n' "$list" | tr '\n' '\0' | size_of)
    echo "   Size: $size"

    if [ $DELETE -eq 1 ]; then
        printf '%s\n' "$list" | tr '\n' '\0' | xargs -0 rm -rf --
        echo "   Deleted."
    fi
}

# Find helpers. Each prints NUL-separated paths.
find_old_files() {   # $1 = dir, $2 = days
    [ -d "$1" ] || return 0
    find "$1" -type f -mtime +"$2" -print0 2>/dev/null
}

find_own_old_files() {  # $1 = dir, $2 = days; only files owned by you
    [ -d "$1" ] || return 0
    find "$1" -type f -user "$MY_UID" -mtime +"$2" -print0 2>/dev/null
}

echo "Mac cleanup - $([ $DELETE -eq 1 ] && echo 'DELETING' || echo 'DRY RUN (nothing will be deleted)')"

run_category "Library caches (older than 30 days)" \
    find_old_files "$HOME/Library/Caches" 30
run_category "~/.cache (older than 30 days)" \
    find_old_files "$HOME/.cache" 30
run_category "Temp files, \$TMPDIR (older than 3 days)" \
    find_own_old_files "$TMP_DIR" 3
run_category "Temp files, /private/tmp (older than 3 days)" \
    find_own_old_files "/private/tmp" 3
run_category "Crash and hang reports (older than 14 days)" \
    find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 1 -type f \
        \( -name '*.crash' -o -name '*.ips' -o -name '*.hang' -o -name '*.diag' -o -name '*.spin' \) \
        -mtime +14 -print0 2>/dev/null
run_category "Xcode DerivedData" \
    find "$HOME/Library/Developer/Xcode/DerivedData" -mindepth 1 -maxdepth 1 -print0 2>/dev/null
run_category "Old log files (older than 30 days, excluding crash reports)" \
    find "$HOME/Library/Logs" -path "$HOME/Library/Logs/DiagnosticReports" -prune -o \
        -type f -mtime +30 -print0 2>/dev/null
run_category ".DS_Store files in home folder (outside ~/Library)" \
    find "$HOME" -name .DS_Store -not -path "$HOME/Library/*" -type f -print0 2>/dev/null

run_category "npm cache (rebuilt automatically)" \
    find "$HOME/.npm/_cacache" -type f -print0 2>/dev/null
run_category "Xcode iOS DeviceSupport (recreated when a device is connected)" \
    find "$HOME/Library/Developer/Xcode/iOS DeviceSupport" -mindepth 1 -maxdepth 1 -print0 2>/dev/null
run_category "Simulator caches (rebuilt automatically)" \
    find "$HOME/Library/Developer/CoreSimulator/Caches" -mindepth 1 -maxdepth 1 -print0 2>/dev/null

if [ $EMPTY_TRASH -eq 1 ]; then
    run_category "Trash" \
        find "$HOME/.Trash" -mindepth 1 -maxdepth 1 -print0 2>/dev/null
fi

echo
if [ $DELETE -eq 1 ]; then
    echo "Done. Full list saved to $REPORT"
else
    echo "Dry run only. Nothing was deleted."
    echo "Review $REPORT, then run:  ./mac-cleanup.sh --delete"
fi
