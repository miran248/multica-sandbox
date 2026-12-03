#!/bin/sh
# inject.sh — print one run's `project-memory` prompt section.
#
# index.ts runs this at run start with the run's working directory and puts the
# output into the `project-memory` prompt section. The store is two Multica
# documents per repository (spec 0004, D1); this script resolves the repository
# from a checkout under the working directory, reads the pair, prints the
# section — or prints nothing and exits 0 after exactly one line on stderr —
# and stamps the revision it read onto the ticket the run serves.
#
# Nothing here may fail a run. A missing checkout, a missing pair, a missing
# CLI, a refused connection, a malformed document or a refused stamp is a
# diagnostic and nothing more, never a non-zero exit.
#
# `MULTICA_MEMORY_DISABLE=1` returns before anything is read, stamped or logged,
# so the off arm differs from the on arm in exactly one observable: no section.

set -u

# The split budget (spec 0004, D7). A document over its budget is clipped to it
# with a line that says so; the check in `bin/memory` is what fails it.
FACTS_BUDGET=2560
LESSONS_BUDGET=1536

CLI=${MULTICA_CLI_PATH:-multica}

no_section() {
    printf 'project-memory: %s\n' "$*" >&2
    exit 0
}

# origin_slug and sanitize mirror the launcher's, which is how the credential
# layer keys a repository: `.git` stripped, credentials and a host-looking first
# segment dropped, then `<owner>/<repo>` lowercased with non-alphanumerics
# collapsed to `-`. The image cannot source the launcher, so the normal rules
# apply: change one, change the other.
sanitize() {
    printf '%s' "$1" \
        | LC_ALL=C tr '[:upper:]' '[:lower:]' \
        | LC_ALL=C sed -e 's/[^a-z0-9-]/-/g' -e 's/--*/-/g' -e 's/^-//' -e 's/-$//'
}

origin_slug() {
    url=$1
    url=${url%.git}
    url=${url#*://}
    case "$url" in
        *@*) url=${url#*@} ;;
    esac
    case "$url" in
        *:*) path=${url#*:} ;;
        *) path=$url ;;
    esac
    case "$path" in
        */*/*)
            first=${path%%/*}
            case "$first" in
                *.*) path=${path#*/} ;;
            esac
            ;;
    esac
    case "$path" in
        */*) owner=$(sanitize "${path%%/*}"); repo=$(sanitize "${path##*/}") ;;
        *) owner=""; repo=$(sanitize "$path") ;;
    esac
    if [ -n "$owner" ]; then
        printf '%s/%s' "$owner" "$repo"
    else
        printf '%s' "$repo"
    fi
}

# repository_url prints the remote of the run's checkout: the working directory
# itself, else a checkout directly below it — which is how the launcher mounts a
# run's directory. Sorted, so two checkouts resolve the same way every run.
repository_url() {
    workdir=$1
    for git in "$workdir/.git" "$workdir"/*/.git; do
        [ -e "$git" ] || continue
        dir=${git%/.git}
        url=$(git -C "$dir" config --get remote.origin.url 2>/dev/null) || continue
        [ -n "$url" ] || continue
        printf '%s\n' "$url"
        return 0
    done
    return 1
}

bytes() {
    printf '%s' "$1" | LC_ALL=C wc -c | tr -cd '0-9'
}

# clip prints the leading whole lines of a text that fit in a byte budget.
clip() {
    printf '%s' "$1" | LC_ALL=C awk -v max="$2" '
        {
            n = length($0) + 1
            if (used + n > max) exit
            printf "%s\n", $0
            used += n
        }
    '
}

# budgeted prints a document body capped at its budget, with one line naming the
# overrun when the document is over it.
budgeted() {
    text=$1
    budget=$2
    size=$(bytes "$text")
    if [ "$size" -le "$budget" ]; then
        printf '%s' "$text"
        return 0
    fi
    note="[over budget: $(bytes "$text") bytes; folded to $budget. Fold this document's entries before relying on the rest.]"
    room=$((budget - $(bytes "$note") - 1))
    [ "$room" -gt 0 ] || room=0
    printf '%s\n%s' "$(clip "$text" "$room")" "$note"
}

# doc_id prints the id of the one document titled exactly $1.
doc_id() {
    printf '%s' "$list" \
        | jq -r --arg t "$1" '[.. | objects | select((.title? // "") == $t) | .id? // empty] | first // empty' 2>/dev/null
}

# stamp writes this run's revision onto the ticket the run serves: both
# document revisions and a short hash of the text that was actually injected
# (spec 0004, D8). The key comes from the launcher's overlay; a chat run has no
# ticket and stamps nothing. A refused or failed write is one line in the run
# log and the run continues — the stamp is evidence, never a gate on delivery.
stamp() {
    [ -n "${MULTICA_TICKET:-}" ] || return 0
    digest=$1
    if [ -z "$digest" ]; then
        printf 'project-memory: cannot hash the injected text (sha256sum is missing); memory-revision not stamped on %s\n' \
            "$MULTICA_TICKET" >&2
        return 0
    fi
    $CLI issue metadata set "$MULTICA_TICKET" \
        --key memory-revision \
        --value "$facts_revision/$lessons_revision/$digest" \
        --type string --output json >/dev/null 2>&1 \
        || printf 'project-memory: could not stamp memory-revision on %s; the run continues\n' \
            "$MULTICA_TICKET" >&2
    return 0
}

# report_revision names the revision this run read on stderr, in one line: the
# root graph records the revision a run read on the run's row in its root, and
# this line is how the extension learns it (spec 0004, D9). The shape is a
# contract with `index.ts`; the reading is a diagnostic, so a run with no digest
# simply does not print it and the row reads `unstamped`.
report_revision() {
    [ -n "$1" ] || return 0
    printf 'project-memory: read revision %s/%s/%s\n' \
        "$facts_revision" "$lessons_revision" "$1" >&2
}

# read_doc sets doc_content and doc_revision from the document with id $1.
read_doc() {
    body=$($CLI doc get "$1" --output json 2>/dev/null) || return 1
    doc_content=$(printf '%s' "$body" | jq -r '.content // empty' 2>/dev/null) || return 1
    doc_revision=$(printf '%s' "$body" | jq -r '.revision // empty' 2>/dev/null) || return 1
    [ -n "$doc_content" ] || return 1
    [ -n "$doc_revision" ] || return 1
}

workdir=${1:-$PWD}

[ "${MULTICA_MEMORY_DISABLE:-}" = "1" ] && exit 0

command -v git >/dev/null 2>&1 || no_section "git is not available; no memory injected"
command -v jq >/dev/null 2>&1 || no_section "jq is not available; no memory injected"
command -v "$CLI" >/dev/null 2>&1 || no_section "the Multica CLI ($CLI) is not available; no memory injected"

url=$(repository_url "$workdir") \
    || no_section "no git checkout with a remote under $workdir; no memory injected"
slug=$(origin_slug "$url")
[ -n "$slug" ] || no_section "the remote $url does not name a repository; no memory injected"

list=$($CLI doc list --output json 2>/dev/null) \
    || no_section "cannot read the document list with $CLI; no memory injected"
printf '%s' "$list" | jq -e . >/dev/null 2>&1 \
    || no_section "cannot parse the document list from $CLI; no memory injected"

facts_title="memory — $slug (facts)"
lessons_title="memory — $slug (lessons)"

facts_id=$(doc_id "$facts_title")
[ -n "$facts_id" ] || no_section "$slug has no facts document; no memory injected"
lessons_id=$(doc_id "$lessons_title")
[ -n "$lessons_id" ] || no_section "$slug has no lessons document; no memory injected"

read_doc "$facts_id" \
    || no_section "cannot read $facts_title (the store is unreadable or malformed); no memory injected"
facts_content=$doc_content
facts_revision=$doc_revision

read_doc "$lessons_id" \
    || no_section "cannot read $lessons_title (the store is unreadable or malformed); no memory injected"
lessons_content=$doc_content
lessons_revision=$doc_revision

# The section is composed once and printed once, so the stamp hashes exactly
# the text the prompt carries: the harness trims the script's own trailing
# newline, and the body below is what remains of it.
section=$(
    printf 'Curated project memory for %s — the facts and lessons earlier runs proved and cited. Facts: revision %s (%s of %s bytes). Lessons: revision %s (%s of %s bytes). Every entry names its source ticket and verification status; re-verify anything that is not marked verified by execution.\n\n' \
        "$slug" \
        "$facts_revision" "$(bytes "$facts_content")" "$FACTS_BUDGET" \
        "$lessons_revision" "$(bytes "$lessons_content")" "$LESSONS_BUDGET"
    printf '## Facts — revision %s\n\n%s\n\n' "$facts_revision" "$(budgeted "$facts_content" "$FACTS_BUDGET")"
    printf '## Lessons — revision %s\n\n%s\n' "$lessons_revision" "$(budgeted "$lessons_content" "$LESSONS_BUDGET")"
)
printf '%s\n' "$section"
digest=$(printf '%s' "$section" | sha256sum 2>/dev/null | cut -c1-12)
report_revision "$digest"
stamp "$digest"
