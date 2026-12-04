#!/bin/sh
# inject.sh — print one run's `project-memory` prompt section.
#
# index.ts runs this at run start with the run's working directory and puts the
# output into the `project-memory` prompt section. The store is two Multica
# documents per repository (spec 0004, D1); this script resolves the repository
# from a checkout under the working directory — or, when the run has none yet,
# from the repository the run's project names — reads the pair, prints the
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

# The issue the run serves, fetched at most once: the ticket, the project and
# the repository a run with no checkout is resolved against all come from it.
# `issue_note` is what to say when there is no issue to read.
issue_fetched=
issue_body=
issue_note=

# daemon_issue prints the issue id the Multica daemon recorded for this run.
# `.multica/daemon_task_context.json` is the daemon's own note in the run's
# working directory and the first source the launcher reads the ticket from
# (spec 0003, "the Ticket key"); a run launched by the daemon's local runtime —
# an agent workspace run — is given no `MULTICA_TICKET`, so this is the source
# it has.
daemon_issue() {
    marker=$1/.multica/daemon_task_context.json
    [ -f "$marker" ] || return 1
    jq -r '.issue_id // empty' "$marker" 2>/dev/null || return 1
}

# fetch_issue sets issue_body from the issue the run serves and succeeds when it
# read one. The marker's id comes first, then the ticket the launcher exported;
# a chat run has neither and sets issue_note instead.
fetch_issue() {
    if [ -z "$issue_fetched" ]; then
        issue_fetched=1
        issue_note="no ticket names the run's project"
        id=$(daemon_issue "$1") || id=
        [ -n "$id" ] || id=${MULTICA_TICKET:-}
        if [ -n "$id" ]; then
            issue_note="$CLI cannot read the issue $id"
            body=$($CLI issue get "$id" --output json 2>/dev/null) || body=
            if [ -n "$body" ] && printf '%s' "$body" | jq -e . >/dev/null 2>&1; then
                issue_body=$body
                issue_note=
            fi
        fi
    fi
    [ -n "$issue_body" ]
}

# ticket_key prints the ticket the run serves in the lowercase key form: the
# launcher's overlay when it exported one, else the marker's issue resolved to
# its identifier — the same rule the launcher applies (spec 0003, "the Ticket
# key"; spec 0004, D8). Nothing is printed for a run that serves no ticket: a
# chat run stamps no revision.
ticket_key() {
    if [ -n "${MULTICA_TICKET:-}" ]; then
        printf '%s' "$MULTICA_TICKET"
        return 0
    fi
    fetch_issue "$1" || return 1
    ident=$(printf '%s' "$issue_body" | jq -r '.identifier // empty' 2>/dev/null) || return 1
    [ -n "$ident" ] || return 1
    printf '%s' "$ident" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

# project_repository sets url to the repository the run's project names, when it
# names exactly one. An agent workspace run starts in an empty working directory
# and creates its checkout afterwards, so at injection there is no checkout to
# read the repository from; the project its ticket is filed against is where the
# repository is named instead (spec 0004, D1). Two or more repositories name no
# single store, so that is a diagnostic rather than a guess.
project_repository() {
    fetch_issue "$1" || {
        url_note="$url_note and $issue_note"
        return 1
    }
    project=$(printf '%s' "$issue_body" | jq -r '.project_id // empty' 2>/dev/null) || project=
    [ -n "$project" ] || {
        url_note="$url_note and its ticket names no project"
        return 1
    }
    resources=$($CLI project resource list "$project" --output json 2>/dev/null) || resources=
    if ! printf '%s' "$resources" | jq -e . >/dev/null 2>&1; then
        url_note="$url_note and its project's resources cannot be read"
        return 1
    fi
    urls=$(printf '%s' "$resources" | jq -r '[.[]? | select(.resource_type == "github_repo") | .resource_ref.url? // empty] | .[]' 2>/dev/null) || urls=
    count=$(printf '%s\n' "$urls" | grep -c '[^[:space:]]')
    if [ "$count" -ne 1 ]; then
        if [ "$count" -eq 0 ]; then
            url_note="$url_note and its project names no repository"
        else
            url_note="$url_note and its project names $count repositories"
        fi
        return 1
    fi
    url=$urls
}

# resolve_url sets url from the run's checkout, else from the repository the
# run's project names; url_note says why there is none when neither resolves.
# Both resolvers assign url directly: a command substitution would run them in
# a subshell, and the note they leave behind would die with it.
resolve_url() {
    url=$(repository_url "$1") || url=
    [ -n "$url" ] && return 0
    url_note="no git checkout with a remote under $1"
    project_repository "$1"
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
# (spec 0004, D8). The key is the launcher's overlay when it exported one, else
# the daemon marker's issue; a chat run has no ticket and stamps nothing. A
# refused or failed write is one line in the run log and the run continues —
# the stamp is evidence, never a gate on delivery.
stamp() {
    [ -n "$ticket" ] || return 0
    digest=$1
    if [ -z "$digest" ]; then
        printf 'project-memory: cannot hash the injected text (sha256sum is missing); memory-revision not stamped on %s\n' \
            "$ticket" >&2
        return 0
    fi
    $CLI issue metadata set "$ticket" \
        --key memory-revision \
        --value "$facts_revision/$lessons_revision/$digest" \
        --type string --output json >/dev/null 2>&1 \
        || printf 'project-memory: could not stamp memory-revision on %s; the run continues\n' \
            "$ticket" >&2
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

ticket=$(ticket_key "$workdir") || ticket=

if ! resolve_url "$workdir"; then
    no_section "$url_note; no memory injected"
fi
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
