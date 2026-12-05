#!/bin/sh
# tests/memory.sh — the project-memory writer and its check.
#
# Every case drives `image/agent/baseline/agent/bin/memory` through its process
# boundary: a fake `multica` CLI that serves the store from fixture documents
# and applies an edit with the real CLI's anchored semantics (the quoted text
# must occur exactly once, and nothing else is rewritten). The assertions read
# what landed in the documents, what the check accepts or rejects, the exit
# status and the diagnostic. No network, no Docker and no sandbox.

set -u

HERE=$(cd "$(dirname "$0")" && pwd -P) || exit 1
REPO=$(cd "$HERE/.." && pwd -P) || exit 1
MEMORY=${MULTICA_MEMORY_BIN:-$REPO/image/agent/baseline/agent/bin/memory}
REPO_KEY=miran248/multica-sandbox

WORK=$(mktemp -d "${TMPDIR:-/tmp}/sbx-memory-tests.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' 0

PASS=0
FAIL=0

ok() {
    PASS=$((PASS + 1))
    printf 'ok - %s\n' "$1"
}

not_ok() {
    FAIL=$((FAIL + 1))
    printf 'not ok - %s\n' "$1"
}

check() {
    label=$1
    shift
    if "$@"; then
        ok "$label"
    else
        not_ok "$label"
    fi
}

file_bytes() {
    LC_ALL=C wc -c < "$1" | tr -cd '0-9'
}

# ---------------------------------------------------------------------------
# The fake CLI. The store is two JSON documents in $FAKE_DOC_DIR and a list in
# $FAKE_DOC_LIST, in the shapes the real CLI prints.
# ---------------------------------------------------------------------------

mkdir -p "$WORK/bin"
FAKE=$WORK/bin/multica
cat > "$FAKE" <<'FAKE_CLI'
#!/bin/sh
# A fake `multica` for the memory checks: `doc list`, `doc get` and `doc edit`.
# `doc edit` applies the real CLI's rule -- the quoted text must occur exactly
# once in the live document, and only that text is replaced.
set -u

DOC_DIR=${FAKE_DOC_DIR:?}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/fake-multica.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' 0

printf '%s\n' "$*" >> "${MULTICA_LOG:-/dev/null}"

[ "${FAKE_MULTICA_FAIL:-0}" = 1 ] && exit 1

case "${1:-} ${2:-}" in
    "doc list")
        cat "${FAKE_DOC_LIST:?}"
        ;;
    "issue list")
        # The project's tickets, paged and status-filtered the way the server
        # does: the fixture is one array, FAKE_PAGE_MAX caps a page below what
        # the audit asks for so the offset loop is exercised.
        limit=100
        offset=0
        status=
        shift 2
        while [ $# -gt 0 ]; do
            case $1 in
                --limit) limit=$2; shift 2 ;;
                --offset) offset=$2; shift 2 ;;
                --status) status=$2; shift 2 ;;
                *) shift ;;
            esac
        done
        cap=${FAKE_PAGE_MAX:-100}
        [ "$limit" -le "$cap" ] || limit=$cap
        jq -c --arg limit "$limit" --argjson offset "$offset" --arg status "$status" '
            (if $status == "" then . else map(select(.status == $status)) end) as $all
            | {issues: $all[$offset:($offset + ($limit | tonumber))],
               total: ($all | length), limit: ($limit | tonumber), offset: $offset,
               has_more: (($offset + ($limit | tonumber)) < ($all | length))}' \
            "${FAKE_ISSUES:?}" 2>/dev/null || exit 1
        ;;
    "issue timeline")
        [ $# -ge 3 ] || exit 2
        [ -f "${FAKE_TIMELINE_DIR:?}/$3.json" ] || exit 1
        cat "$FAKE_TIMELINE_DIR/$3.json"
        ;;
    "issue usage")
        [ $# -ge 3 ] || exit 2
        [ -f "${FAKE_USAGE_DIR:?}/$3.json" ] || exit 1
        cat "$FAKE_USAGE_DIR/$3.json"
        ;;
    "doc get")
        [ $# -ge 3 ] || exit 2
        [ -f "$DOC_DIR/$3.json" ] || exit 1
        cat "$DOC_DIR/$3.json"
        ;;
    "doc create")
        # A document the command opened itself — a root is created on first use.
        title= folder= content_file=
        shift 2
        while [ $# -gt 0 ]; do
            case $1 in
                --title) title=$2; shift 2 ;;
                --folder) folder=$2; shift 2 ;;
                --content-file) content_file=$2; shift 2 ;;
                --message) shift 2 ;;
                --output) shift 2 ;;
                *) printf 'fake multica: unsupported argument %s\n' "$1" >&2; exit 2 ;;
            esac
        done
        [ -n "$title" ] && [ -n "$content_file" ] && [ -f "$content_file" ] || exit 2
        id="doc-$(( $(jq -r '(.docs // []) | length' "${FAKE_DOC_LIST:?}") + 1 ))"
        jq -n --arg id "$id" --arg title "$title" --arg folder "$folder" \
            --rawfile content "$content_file" \
            '{id:$id,title:$title,revision:1,folder_id:$folder,content:$content}' \
            > "$DOC_DIR/$id.json" || exit 1
        jq --arg id "$id" --arg title "$title" --arg folder "$folder" \
            '.docs = ((.docs // []) + [{id:$id,title:$title,revision:1,folder_id:$folder}])' \
            "$FAKE_DOC_LIST" > "$DOC_DIR/.list" || exit 1
        mv "$DOC_DIR/.list" "$FAKE_DOC_LIST"
        [ -z "${FAKE_CREATE_LOG:-}" ] || printf '%s\n' "$title" >> "$FAKE_CREATE_LOG"
        printf '{"id":"%s","title":"%s"}\n' "$id" "$title"
        ;;
    "doc folder")
        title=
        shift 2
        case ${1:-} in
            create) shift ;;
            *) printf 'fake multica: unsupported doc folder %s\n' "${1:-}" >&2; exit 2 ;;
        esac
        while [ $# -gt 0 ]; do
            case $1 in
                --title) title=$2; shift 2 ;;
                --parent) shift 2 ;;
                --output) shift 2 ;;
                *) printf 'fake multica: unsupported argument %s\n' "$1" >&2; exit 2 ;;
            esac
        done
        [ -n "$title" ] || exit 2
        id="folder-$title"
        jq --arg id "$id" --arg title "$title" \
            '.folders = ((.folders // []) + [{id:$id,title:$title}])' \
            "${FAKE_DOC_LIST:?}" > "$DOC_DIR/.list" || exit 1
        mv "$DOC_DIR/.list" "$FAKE_DOC_LIST"
        [ -z "${FAKE_CREATE_LOG:-}" ] || printf 'folder %s\n' "$title" >> "$FAKE_CREATE_LOG"
        printf '{"id":"%s","title":"%s"}\n' "$id" "$title"
        ;;
    "doc edit")
        [ $# -ge 3 ] || exit 2
        id=$3
        shift 3
        old= new=
        while [ $# -gt 0 ]; do
            case $1 in
                --old-file) [ $# -ge 2 ] || exit 2; old=$2; shift 2 ;;
                --new-file) [ $# -ge 2 ] || exit 2; new=$2; shift 2 ;;
                --message) [ $# -ge 2 ] || exit 2; shift 2 ;;
                --output) [ $# -ge 2 ] || exit 2; shift 2 ;;
                *) printf 'fake multica: unsupported argument %s\n' "$1" >&2; exit 2 ;;
            esac
        done
        [ -n "$old" ] && [ -n "$new" ] || exit 2
        [ -f "$DOC_DIR/$id.json" ] || exit 1
        # The record the checks assert on: an append must quote the end marker
        # alone, never the document.
        if [ -n "${FAKE_EDIT_LOG:-}" ]; then
            cat "$old" >> "$FAKE_EDIT_LOG"
        fi
        # A sibling run's append landing between this run's read and its edit:
        # the sibling wrote through the same anchor, so the marker is still
        # there exactly once and both entries must survive.
        if [ -n "${FAKE_CONCURRENT_ENTRY:-}" ]; then
            jq -j '.content // empty' "$DOC_DIR/$id.json" > "$TMP/sibling"
            awk -v e="$FAKE_CONCURRENT_ENTRY" -v marker='end of memory' '
                $0 == marker { printf "%s\n\n", e }
                { print }
            ' "$TMP/sibling" > "$TMP/sibling-edit" || exit 1
            jq --rawfile c "$TMP/sibling-edit" '.content = $c | .revision = (.revision + 1)' \
                "$DOC_DIR/$id.json" > "$TMP/sibling-doc.json" || exit 1
            mv "$TMP/sibling-doc.json" "$DOC_DIR/$id.json"
        fi
        jq -j '.content // empty' "$DOC_DIR/$id.json" > "$TMP/content"
        awk -v cf="$TMP/content" -v of="$old" -v nf="$new" -v out="$TMP/edited" '
        function slurp(f,   line, s) {
            s = ""
            while ((getline line < f) > 0) s = s line "\n"
            close(f)
            return s
        }
        BEGIN {
            content = slurp(cf)
            o = slurp(of)
            n = slurp(nf)
            if (o == "") {
                print "doc edit: the quoted text is empty" > "/dev/stderr"
                exit 2
            }
            rest = content
            result = ""
            count = 0
            while ((i = index(rest, o)) > 0 && count < 2) {
                result = result substr(rest, 1, i - 1) n
                rest = substr(rest, i + length(o))
                count++
            }
            if (count == 0) {
                print "doc edit: the quoted text is gone" > "/dev/stderr"
                exit 1
            }
            if (count > 1) {
                print "doc edit: the quoted text appears more than once" > "/dev/stderr"
                exit 1
            }
            printf "%s", result rest > out
        }' || exit 1
        jq --rawfile c "$TMP/edited" '.content = $c | .revision = ((.revision // 0) + 1)' \
            "$DOC_DIR/$id.json" > "$TMP/doc.json" || exit 1
        mv "$TMP/doc.json" "$DOC_DIR/$id.json"
        jq -n --arg id "$id" --slurpfile d "$DOC_DIR/$id.json" \
            '{id: $id, revision: $d[0].revision}'
        ;;
    *)
        exit 2
        ;;
esac
FAKE_CLI
chmod 0755 "$FAKE"

# ---------------------------------------------------------------------------
# Store fixtures.
# ---------------------------------------------------------------------------

# use_store <dir> — point the fake CLI at one store.
use_store() {
    FAKE_DOC_DIR=$1/docs
    FAKE_DOC_LIST=$1/list.json
    export FAKE_DOC_DIR FAKE_DOC_LIST
}

# publish <dir> — build the JSON the CLI serves from <dir>/content/*.md.
publish() {
    dir=$1
    mkdir -p "$dir/docs"
    jq -n --rawfile c "$dir/content/facts.md" \
        '{id:"facts-id",title:"memory — miran248/multica-sandbox (facts)",revision:1,content:$c}' \
        > "$dir/docs/facts-id.json"
    jq -n --rawfile c "$dir/content/lessons.md" \
        '{id:"lessons-id",title:"memory — miran248/multica-sandbox (lessons)",revision:1,content:$c}' \
        > "$dir/docs/lessons-id.json"
    jq -n '{folders:[{id:"memory-folder",title:"memory"}],
            docs:[{id:"facts-id",title:"memory — miran248/multica-sandbox (facts)",revision:1,folder_id:"memory-folder"},
                  {id:"lessons-id",title:"memory — miran248/multica-sandbox (lessons)",revision:1,folder_id:"memory-folder"}]}' \
        > "$dir/list.json"
}

# good_store <dir> — a well-formed pair: two facts (one with a wrapped claim)
# and one lesson, in the shape this repository's own store uses.
good_store() {
    dir=$1
    mkdir -p "$dir/content"
    cat > "$dir/content/facts.md" <<'FACTS'
# Facts — miran248/multica-sandbox

## F1 — The check is shellcheck plus two shell suites

claim: The checks are shellcheck over every shell file plus tests/run.sh and
tests/image.sh, and neither suite needs Docker.
verified by: `shellcheck ... && tests/run.sh && tests/image.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02

## F2 — The image's versions have one source

claim: Every version and checksum the build uses lives in image/manifest.json.
verified by: `multica-pi-sbx image check` accepting the manifest
source: MIR-372
status: verified by execution
date: 2026-12-02

end of memory
FACTS
    cat > "$dir/content/lessons.md" <<'LESSONS'
# Lessons — miran248/multica-sandbox

## L1 — A seed gate keyed on a marker's existence ignores later images

trigger: an image change that must reach a directory seeded by an earlier image
rule: gate the seed on the image digest, not on the marker's presence
predicted: an existing agent dir keeps the old baseline forever
observed: the marker was written but never compared, so a new extension never
reached a seat whose dir already existed
source: MIR-372
status: observed in review
date: 2026-12-02

end of memory
LESSONS
    publish "$dir"
}

# variant <name> <facts|lessons> — copy the good store and rewrite one document
# from stdin; used for every malformed-store case.
variant() {
    dir=$WORK/$1
    cp -R "$GOOD" "$dir"
    cat > "$dir/content/$2.md"
    rm -rf "$dir/docs"
    publish "$dir"
    use_store "$dir"
}

# padded <file> <target bytes> <facts|lessons> — a single-entry document padded
# to a target size, so an append can be proven to cross the sizes this store
# used to cap at.
padded() {
    out=$1
    target=$2
    kind=$3
    if [ "$kind" = facts ]; then
        heading='# Facts — miran248/multica-sandbox'
        entry='## F1 — A padded fact document'
        lead='claim: '
        rest='verified by: nothing; the padding exists only to make the document large\nsource: MIR-372\nstatus: verified by execution\ndate: 2026-12-02'
    else
        heading='# Lessons — miran248/multica-sandbox'
        entry='## L1 — A padded lesson document'
        lead='rule: '
        rest='trigger: nothing; the padding exists only to make the document large\npredicted: the size is not exercised\nobserved: the size is exercised\nsource: MIR-372\nstatus: observed in review\ndate: 2026-12-02'
    fi
    printf '%s\n\n%s\n\n' "$heading" "$entry" > "$out"
    base=$(file_bytes "$out")
    tail=$(printf '%b\n\nend of memory\n' "$rest")
    tail_len=$(printf '%s' "$tail" | LC_ALL=C wc -c | tr -cd '0-9')
    pad=$((target - base - tail_len - 8))
    [ "$pad" -gt 0 ] || pad=1
    awk -v lead="$lead" -v n="$pad" \
        'BEGIN { s = ""; for (i = 0; i < n; i++) s = s "x"; printf "%s%s\n", lead, s }' >> "$out"
    printf '%s\n' "$tail" >> "$out"
}

# content_of <dir> <facts|lessons> — the document's text.
content_of() {
    jq -r '.content' "$1/docs/$2-id.json"
}

# refresh <dir> — materialize the live documents beside their seed, so the
# assertions read what a later run would be served.
refresh() {
    for doc in facts lessons; do
        jq -j '.content // empty' "$1/docs/$doc-id.json" > "$1/content/$doc.md"
    done
}

# revision_of <dir> <facts|lessons> — the document's revision.
revision_of() {
    jq -r '.revision' "$1/docs/$2-id.json"
}

# ---------------------------------------------------------------------------
# Running the command under test.
# ---------------------------------------------------------------------------

mkdir -p "$WORK/checkout"
git -C "$WORK/checkout" init -q
git -C "$WORK/checkout" remote add origin "https://github.com/$REPO_KEY.git"

MULTICA_CLI_PATH=$FAKE
FAKE_EDIT_LOG=$WORK/edits.log
MULTICA_LOG=$WORK/multica.log
export MULTICA_CLI_PATH FAKE_EDIT_LOG MULTICA_LOG

# memory [args] — run the command from the checkout, which is how a run calls
# it: no --repo, the repository resolved from the remote.
memory() {
    ( cd "$WORK/checkout" && "$MEMORY" "$@" ) > "$WORK/out" 2> "$WORK/err"
    STATUS=$?
    OUT=$(cat "$WORK/out")
    ERR=$(cat "$WORK/err")
}

# help_of <file> [args] — write the command's own --help to <file>, and its
# status to HELP_STATUS. The help is the interface a run and an operator are
# promised, so the assertions read what the command prints, never the file that
# prints it: a dispatch can regress while the source still reads correctly.
help_of() {
    help_file=$1
    shift
    ( cd "$WORK/checkout" && "$MEMORY" "$@" --help ) > "$help_file" 2>&1
    HELP_STATUS=$?
}

# fails <label> <needle> — the command exited non-zero and said why.
fails() {
    label=$1
    needle=$2
    if [ "$STATUS" -eq 0 ]; then
        not_ok "$label: exited 0: $OUT"
    elif ! printf '%s' "$ERR" | grep -Fq -e "$needle"; then
        not_ok "$label: the diagnostic does not carry \"$needle\": $ERR"
    else
        ok "$label"
    fi
}

# broken <label> <doc> <entry> <cause> — check fails, naming the entry and the
# cause, on the store the stdin document builds.
broken() {
    label=$1
    doc=$2
    entry_needle=$3
    cause_needle=$4
    name=$(printf '%s' "$label" | tr ' /' '__')
    variant "$name" "$doc"
    memory check
    fails "$label" "$entry_needle"
    if printf '%s' "$ERR" | grep -Fq -e "$cause_needle"; then
        ok "$label (the cause is named)"
    else
        not_ok "$label (the cause is named): $ERR"
    fi
}

check "the command is executable" test -x "$MEMORY"
check "the command is a shell script" grep -Fq '#!/bin/sh' "$MEMORY"

# The store has no byte cap (spec 0004, D7, amended by MIR-407). The cases
# below assert the end state that removal names: a document larger than the
# sizes the store used to enforce passes check, an append that crosses them
# lands, and no readback names a budget. tests/image.sh asserts the same for
# injection, which carries each document whole.

# ---------------------------------------------------------------------------
# check: a well-formed store passes, and every broken one names its entry.
# ---------------------------------------------------------------------------

GOOD=$WORK/good
good_store "$GOOD"
use_store "$GOOD"

memory check
if [ "$STATUS" -eq 0 ] && [ -z "$ERR" ]; then
    ok "check accepts a well-formed store"
else
    not_ok "check accepts a well-formed store: $ERR"
fi
check "check reports each document by title and revision" \
    grep -Fq 'memory — miran248/multica-sandbox (lessons) — revision 1' "$WORK/out"
check "check counts the entries" grep -Fq '2 entries' "$WORK/out"

check "check resolves the repository from the checkout's remote" \
    grep -Fq "$REPO_KEY" "$WORK/out"

# A field that wraps over several lines is a curated entry, not a broken one:
# the good store's F1 claim and L1 observation both wrap and check passes.

broken "check fails an entry with no source ticket" facts 'entry F2' 'no source ticket' <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — The check is shellcheck plus two shell suites

claim: The checks are shellcheck plus tests/run.sh and tests/image.sh.
verified by: `shellcheck ... && tests/run.sh && tests/image.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02

## F2 — A fact nobody can attribute

claim: The entrypoint seeds the agent dir from the image.
verified by: `image/entrypoint.sh`
status: verified by execution
date: 2026-12-02

end of memory
EOF

broken "check fails a lesson with no status" lessons 'entry L1' 'no verification status' <<'EOF'
# Lessons — miran248/multica-sandbox

## L1 — A lesson with no status

trigger: a review finding that is not recorded as a class
rule: record the status of every lesson
predicted: an entry nobody can trust
observed: the lesson was written without a status
source: MIR-372
date: 2026-12-02

end of memory
EOF

broken "check fails a status outside the two" facts 'entry F1' 'observed in review' <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — A fact with an invented status

claim: The check is shellcheck plus tests/run.sh.
verified by: `tests/run.sh`
source: MIR-372
status: probably true
date: 2026-12-02

end of memory
EOF

broken "check fails an entry with no date" facts 'entry F1' 'no date' <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — A fact with no date

claim: The check is shellcheck plus tests/run.sh.
verified by: `tests/run.sh`
source: MIR-372
status: verified by execution

end of memory
EOF

broken "check fails a lesson with no observation" lessons 'entry L1' 'no observation' <<'EOF'
# Lessons — miran248/multica-sandbox

## L1 — A lesson with no observation

trigger: a finding recorded without what it produced
rule: record every part of the lesson
predicted: a lesson nobody can act on
source: MIR-372
status: observed in review
date: 2026-12-02

end of memory
EOF

broken "check fails a source that is not a ticket key" facts 'entry F1' 'is not a ticket key' <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — A fact attributed to a branch

claim: The check is shellcheck plus tests/run.sh.
verified by: `tests/run.sh`
source: main
status: verified by execution
date: 2026-12-02

end of memory
EOF

broken "check fails a heading that is not an entry number" facts 'entry 1' 'the heading is not' <<'EOF'
# Facts — miran248/multica-sandbox

## 1 — A heading with no kind letter

claim: The check is shellcheck plus tests/run.sh.
verified by: `tests/run.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02

end of memory
EOF

broken "check fails an unknown field" facts 'entry F1' 'an unknown field' <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — A fact with a field the shape has no room for

claim: The check is shellcheck plus tests/run.sh.
verified by: `tests/run.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02
confidence: high

end of memory
EOF

broken "check fails a document with no end marker" facts 'end marker, so an append has no anchor' 'has no anchor' <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — A fact in a document that lost its anchor

claim: The check is shellcheck plus tests/run.sh.
verified by: `tests/run.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02
EOF

broken "check fails a document with two end markers" facts 'end markers' 'anchors on exactly one' <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — A fact with a stray anchor

claim: The check is shellcheck plus tests/run.sh.
verified by: `tests/run.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02

end of memory

end of memory
EOF

broken "check fails a fact filed in the lessons document" lessons 'entry F1' 'the heading is not' <<'EOF'
# Lessons — miran248/multica-sandbox

## F1 — A fact in the wrong document

claim: The check is shellcheck plus tests/run.sh.
verified by: `tests/run.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02

end of memory
EOF

broken "check fails a re-added tombstoned entry" facts 'entry F3' 'a re-added tombstoned entry' <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — The check is shellcheck plus two shell suites

claim: The checks are shellcheck plus tests/run.sh and tests/image.sh.
verified by: `shellcheck ... && tests/run.sh && tests/image.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02

## F2 — (tombstone) The seed gate is keyed on the marker's presence

tombstone: The seed gate is keyed on the marker's presence
evicted: 2
source: MIR-372

## F3 — The seed gate is keyed on the marker's presence

claim: The seed gate is keyed on the marker's presence.
verified by: `image/entrypoint.sh`
source: MIR-372
status: verified by execution
date: 2026-12-02

end of memory
EOF

# No cap: a document larger than the 2,560 / 1,536 bytes the store used to be
# capped at passes check, and the readback prints the size it holds rather than
# a budget it sits under.
FAT_FACTS=$WORK/fat-facts
mkdir -p "$FAT_FACTS/content"
padded "$FAT_FACTS/content/facts.md" 2700 facts
cp "$GOOD/content/lessons.md" "$FAT_FACTS/content/lessons.md"
publish "$FAT_FACTS"
use_store "$FAT_FACTS"
check "the fat facts fixture is past the old 2,560-byte cap" \
    test "$(file_bytes "$FAT_FACTS/content/facts.md")" -gt 2560
memory check
check "check accepts a facts document past the old cap" test "$STATUS" -eq 0
check "the readback states the facts size" \
    grep -Eq '\(facts\) — revision 1, [0-9]+ bytes, [0-9]+ entries' "$WORK/out"
check "the readback names no budget" \
    test "$(printf '%s%s' "$OUT" "$ERR" | grep -ci 'budget')" -eq 0

FAT_LESSONS=$WORK/fat-lessons
mkdir -p "$FAT_LESSONS/content"
cp "$GOOD/content/facts.md" "$FAT_LESSONS/content/facts.md"
padded "$FAT_LESSONS/content/lessons.md" 1700 lessons
publish "$FAT_LESSONS"
use_store "$FAT_LESSONS"
check "the fat lessons fixture is past the old 1,536-byte cap" \
    test "$(file_bytes "$FAT_LESSONS/content/lessons.md")" -gt 1536
memory check
check "check accepts a lessons document past the old cap" test "$STATUS" -eq 0
check "the readback states the lessons size" \
    grep -Eq '\(lessons\) — revision 1, [0-9]+ bytes, [0-9]+ entries' "$WORK/out"

# A tombstone on its own, and a folded entry that keeps both source tickets, are
# both well-formed: folding is a curator's act on content, not a size rule.
FOLDED=$WORK/folded
mkdir -p "$FOLDED/content"
cat > "$FOLDED/content/facts.md" <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — The check is shellcheck plus two shell suites

claim: The checks are shellcheck plus tests/run.sh and tests/image.sh.
verified by: `shellcheck ... && tests/run.sh && tests/image.sh`
source: MIR-372, MIR-373
status: verified by execution
date: 2026-12-02

end of memory
EOF
cp "$GOOD/content/lessons.md" "$FOLDED/content/lessons.md"
publish "$FOLDED"
use_store "$FOLDED"
memory check
check "a folded entry with both source tickets passes check" test "$STATUS" -eq 0
check "folding reduced the document" \
    test "$(file_bytes "$FOLDED/content/facts.md")" -lt "$(file_bytes "$GOOD/content/facts.md")"

TOMBSTONE=$WORK/tombstone
mkdir -p "$TOMBSTONE/content"
cat > "$TOMBSTONE/content/facts.md" <<'EOF'
# Facts — miran248/multica-sandbox

## F1 — (tombstone) The seed gate is keyed on the marker's presence

tombstone: The seed gate is keyed on the marker's presence
evicted: 2
source: MIR-372

end of memory
EOF
cp "$GOOD/content/lessons.md" "$TOMBSTONE/content/lessons.md"
publish "$TOMBSTONE"
use_store "$TOMBSTONE"
memory check
check "a tombstone on its own passes check" test "$STATUS" -eq 0

# The store cannot be read at all: the check says so and fails.
FAKE_MULTICA_FAIL=1
export FAKE_MULTICA_FAIL
memory check
fails "check fails when the CLI cannot answer" 'cannot read the document list'
unset FAKE_MULTICA_FAIL

# ---------------------------------------------------------------------------
# append: one attributed entry, anchored on the end marker.
# ---------------------------------------------------------------------------

APPEND=$WORK/append
good_store "$APPEND"
use_store "$APPEND"
: > "$FAKE_EDIT_LOG"

memory append-fact \
    --title 'The entrypoint seeds the agent dir from the image digest' \
    --claim 'The entrypoint re-seeds the agent dir when SBX_IMAGE_DIGEST differs from .sbx-seed.' \
    --verified 'tests/image.sh: an older digest gains the extension' \
    --source MIR-373
check "append-fact exits 0" test "$STATUS" -eq 0
refresh "$APPEND"
check "append-fact names the entry it wrote" grep -Fq 'appended F3' "$WORK/out"
check "the fact landed with its heading" \
    grep -Fq '## F3 — The entrypoint seeds the agent dir from the image digest' "$APPEND/content/facts.md"
check "the fact carries the command that proved it" \
    grep -Fq 'verified by: tests/image.sh: an older digest gains the extension' "$APPEND/content/facts.md"
check "the fact carries its source ticket" \
    grep -Fq 'source: MIR-373' "$APPEND/content/facts.md"
check "the fact carries the status of a proven fact" \
    grep -Fq 'status: verified by execution' "$APPEND/content/facts.md"
check "the fact carries today's date" \
    grep -Fq "date: $(date -u +%Y-%m-%d)" "$APPEND/content/facts.md"
check "the first fact is intact after the append" \
    grep -Fq 'claim: The checks are shellcheck over every shell file plus tests/run.sh and' "$APPEND/content/facts.md"
check "the end marker is still the last line" \
    test "$(tail -n 1 "$APPEND/content/facts.md")" = 'end of memory'
check "the document's revision advanced" test "$(revision_of "$APPEND" facts)" -eq 2
check "the append quoted the end marker alone, never the document" \
    test "$(tr -d '\n' < "$FAKE_EDIT_LOG")" = 'end of memory'

# The appended document is one the check accepts.
memory check
check "the store still passes check after an append" test "$STATUS" -eq 0

# A second append leaves the first intact and takes the next number.
memory append-fact \
    --title 'A second fact lands beside the first' \
    --claim 'Two appends leave both entries in the document.' \
    --verified 'tests/memory.sh: two appends, both entries read back' \
    --source MIR-373
refresh "$APPEND"
check "a second append exits 0" test "$STATUS" -eq 0
check "the second append takes the next number" grep -Fq 'appended F4' "$WORK/out"
check "the first appended fact survives the second append" \
    grep -Fq '## F3 — The entrypoint seeds the agent dir from the image digest' "$APPEND/content/facts.md"
check "both appended facts are present" \
    test "$(LC_ALL=C grep -c '^## F' "$APPEND/content/facts.md")" -eq 4

# A lesson appends to the other document with a reviewer's status.
memory append-lesson \
    --title 'A check must not learn an output shape by creating the object' \
    --trigger 'a test that creates a real workspace object to learn its JSON shape' \
    --rule 'carry the shape as a fixture and let the code tolerate the documented fields' \
    --predicted 'the test passes but leaves objects nobody can delete' \
    --observed 'an unremovable duplicate folder was left in the workspace' \
    --source MIR-373
refresh "$APPEND"
check "append-lesson exits 0" test "$STATUS" -eq 0
check "the lesson takes the next number" grep -Fq 'appended L2' "$WORK/out"
check "the lesson carries the reviewer's status" \
    grep -Fq 'status: observed in review' "$APPEND/content/lessons.md"
check "the lesson carries all four parts" \
    grep -Fq 'predicted: the test passes but leaves objects nobody can delete' "$APPEND/content/lessons.md"
check "the facts document was not touched by a lesson append" \
    test "$(revision_of "$APPEND" facts)" -eq 3

# The document store hands a document back without a trailing newline; an
# append must work there too, which is where the live store is.
NOEOL=$WORK/no-eol
cp -R "$GOOD" "$NOEOL"
rm -rf "$NOEOL/docs"
printf '%s' "$(cat "$GOOD/content/facts.md")" > "$NOEOL/content/facts.md"
publish "$NOEOL"
use_store "$NOEOL"
check "the no-newline fixture really ends without one" \
    test -n "$(tail -c 1 "$NOEOL/content/facts.md")"
memory append-fact \
    --title 'An append to a document that ends without a newline' \
    --claim 'The anchor works whether or not the document ends with a newline.' \
    --verified 'tests/memory.sh: a document with no trailing newline' \
    --source MIR-373
refresh "$NOEOL"
check "an append to a document with no trailing newline exits 0" test "$STATUS" -eq 0
check "the entry landed above the marker" \
    grep -Fq '## F3 — An append to a document that ends without a newline' "$NOEOL/content/facts.md"
check "the marker is still the last line there" \
    test "$(tail -n 1 "$NOEOL/content/facts.md")" = 'end of memory'
memory check
check "the no-newline store passes check after an append" test "$STATUS" -eq 0

# An append that crosses the sizes the store used to cap at lands, writes the
# entry and reports the document's new size (spec 0004, D7, amended by MIR-407).
BUDGET=$WORK/past-old-facts-cap
mkdir -p "$BUDGET/content"
padded "$BUDGET/content/facts.md" 2400 facts
cp "$GOOD/content/lessons.md" "$BUDGET/content/lessons.md"
publish "$BUDGET"
use_store "$BUDGET"
before=$(revision_of "$BUDGET" facts)
memory append-fact \
    --title 'A fact that no longer has to fit' \
    --claim 'The document is past the size the store used to cap at, and the append lands anyway.' \
    --verified 'tests/memory.sh: an append past the old 2,560-byte cap' \
    --source MIR-407
check "an append past the old 2,560-byte cap lands" test "$STATUS" -eq 0
check "the entry is in the document" \
    test "$(content_of "$BUDGET" facts | grep -c '^## F2 — A fact that no longer has to fit')" -eq 1
check "the document is past the old cap" \
    test "$(content_of "$BUDGET" facts | LC_ALL=C wc -c | tr -cd '0-9')" -gt 2560
check "the append bumped the revision" \
    test "$(revision_of "$BUDGET" facts)" -gt "$before"
check "the readback states the size the append produced" \
    grep -Eq '\(facts\): appended F2 — .* \([0-9]+ bytes, 2 entries now\)' "$WORK/out"

# The lessons document was capped smaller and behaves the same way.
BUDGET_LESSONS=$WORK/past-old-lessons-cap
mkdir -p "$BUDGET_LESSONS/content"
cp "$GOOD/content/facts.md" "$BUDGET_LESSONS/content/facts.md"
padded "$BUDGET_LESSONS/content/lessons.md" 1400 lessons
publish "$BUDGET_LESSONS"
use_store "$BUDGET_LESSONS"
before=$(revision_of "$BUDGET_LESSONS" lessons)
memory append-lesson \
    --title 'A lesson that no longer has to fit' \
    --trigger 'a lessons document already past the size the store used to cap at' \
    --rule 'append it and read the size, rather than fold to make room' \
    --predicted 'a finding that does not fit is never recorded' \
    --observed 'the append landed and the readback named the new size' \
    --source MIR-407
check "a lesson append past the old 1,536-byte cap lands" test "$STATUS" -eq 0
check "the lesson is in the document" \
    test "$(content_of "$BUDGET_LESSONS" lessons | grep -c '^## L2 — A lesson that no longer has to fit')" -eq 1
check "the lessons document is past the old cap" \
    test "$(content_of "$BUDGET_LESSONS" lessons | LC_ALL=C wc -c | tr -cd '0-9')" -gt 1536
check "the lesson append bumped the revision" \
    test "$(revision_of "$BUDGET_LESSONS" lessons)" -gt "$before"

# A tombstoned subject cannot be re-introduced by an append.
use_store "$TOMBSTONE"
memory append-fact \
    --title 'The seed gate is keyed on the marker'"'"'s presence' \
    --claim 'The seed gate is keyed on the marker presence.' \
    --verified 'tests/memory.sh: a tombstoned subject' \
    --source MIR-373
fails "an append of a tombstoned subject refuses" 'is tombstoned'
check "the tombstoned append wrote nothing" \
    test "$(LC_ALL=C grep -c '^## F' "$TOMBSTONE/content/facts.md")" -eq 1

# A document whose anchor is missing cannot be appended to.
NOANCHOR=$WORK/noanchor
cp -R "$GOOD" "$NOANCHOR"
rm -rf "$NOANCHOR/docs"
grep -v -F -e 'end of memory' "$GOOD/content/facts.md" > "$NOANCHOR/content/facts.md"
publish "$NOANCHOR"
use_store "$NOANCHOR"
memory append-fact \
    --title 'Nothing anchors this append' \
    --claim 'The document has no end marker, so an append has nothing to anchor on.' \
    --verified 'tests/memory.sh: a document with no anchor' \
    --source MIR-373
fails "an append to a document with no anchor refuses" 'end markers'

# Two appends at the same moment: a sibling lands its entry after this run has
# read the document, and both must survive. The fake writes the sibling's entry
# in through the same anchor before applying the requested edit.
CONCURRENT=$WORK/concurrent
good_store "$CONCURRENT"
use_store "$CONCURRENT"
FAKE_CONCURRENT_ENTRY='## F3 — A fact a sibling run appended

claim: A sibling run appended this fact while the first run was reading.
verified by: tests/memory.sh, a concurrent append
source: MIR-373
status: verified by execution
date: 2026-12-02'
export FAKE_CONCURRENT_ENTRY
memory append-fact \
    --title 'A fact that races a sibling run' \
    --claim 'The anchor keeps both entries when two runs append at once.' \
    --verified 'tests/memory.sh: two appends, one marker' \
    --source MIR-373
unset FAKE_CONCURRENT_ENTRY
refresh "$CONCURRENT"
check "an append that races a sibling still exits 0" test "$STATUS" -eq 0
check "the racing append is present" \
    grep -Fq '## F3 — A fact that races a sibling run' "$CONCURRENT/content/facts.md"
check "the sibling's racing append is present too" \
    grep -Fq '## F3 — A fact a sibling run appended' "$CONCURRENT/content/facts.md"
memory check
check "a store two runs appended to at once still passes check" test "$STATUS" -eq 0

# A repository with no store says which document is missing instead of writing
# a store of its own.
EMPTY=$WORK/empty
mkdir -p "$EMPTY/docs"
jq -n '{folders:[],docs:[]}' > "$EMPTY/list.json"
use_store "$EMPTY"
memory append-fact \
    --title 'A fact for a repository with no store' \
    --claim 'A repository with no memory documents cannot be appended to.' \
    --verified 'tests/memory.sh: an absent store' \
    --source MIR-373
fails "an append to a repository with no store refuses" 'no facts document'
check "the refusal names the title the curator must create" \
    grep -Fq 'memory — miran248/multica-sandbox (facts)' "$WORK/err"
memory check
fails "check on a repository with no store fails" 'no facts document'

# ---------------------------------------------------------------------------
# Usage: nothing enters the store without the parts the shape requires.
# ---------------------------------------------------------------------------

use_store "$APPEND"
before=$(revision_of "$APPEND" facts)

memory append-fact \
    --title 'A fact with no source' \
    --claim 'An entry with no source ticket is not an entry.' \
    --verified 'tests/memory.sh'
check "an append with no --source is a usage error" test "$STATUS" -eq 2
check "the usage error names --source" grep -Fq -- '--source is required' "$WORK/err"

memory append-fact \
    --title 'A fact with a bad source' \
    --claim 'The source must be a ticket key.' \
    --verified 'tests/memory.sh' \
    --source not-a-ticket
check "an append with a non-ticket source is a usage error" test "$STATUS" -eq 2
check "the usage error names the bad source" grep -Fq 'is not a ticket key' "$WORK/err"

memory append-fact \
    --title 'A fact with no claim' \
    --verified 'tests/memory.sh' \
    --source MIR-373
check "an append with no --claim is a usage error" test "$STATUS" -eq 2
check "the usage error names --claim" grep -Fq -- '--claim is required' "$WORK/err"

memory append-lesson \
    --title 'A lesson with no rule' \
    --trigger 'a trigger' \
    --predicted 'a prediction' \
    --observed 'an observation' \
    --source MIR-373
check "an append with no --rule is a usage error" test "$STATUS" -eq 2
check "the usage error names --rule" grep -Fq -- '--rule is required' "$WORK/err"

memory append-fact \
    --title 'A fact on two lines' \
    --claim 'a claim
and a second line' \
    --verified 'tests/memory.sh' \
    --source MIR-373
check "an append with a multi-line field is a usage error" test "$STATUS" -eq 2
check "the usage error says the field is one line" grep -Fq 'must be one line' "$WORK/err"

check "no usage error wrote to the document" test "$(revision_of "$APPEND" facts)" -eq "$before"

memory frobnicate
check "an unknown command is a usage error" test "$STATUS" -eq 2

# ---------------------------------------------------------------------------
# read: the pair as injection carries it, and --repo instead of a checkout.
# ---------------------------------------------------------------------------

use_store "$GOOD"
memory read
check "read exits 0" test "$STATUS" -eq 0
check "read names both documents and their revisions" \
    grep -Fq 'memory — miran248/multica-sandbox (facts) — revision 1' "$WORK/out"
check "read states how many bytes and entries the facts document holds" \
    grep -Eq '\(facts\) — revision 1, [0-9]+ bytes, 2 entries' "$WORK/out"
check "read states how many bytes and entries the lessons document holds" \
    grep -Eq '\(lessons\) — revision 1, [0-9]+ bytes, 1 entries' "$WORK/out"
check "read names no budget" \
    test "$(printf '%s%s' "$OUT" "$ERR" | grep -ci 'budget')" -eq 0
check "read carries the facts text" \
    grep -Fq 'The checks are shellcheck over every shell file' "$WORK/out"
check "read carries the lessons text" \
    grep -Fq 'gate the seed on the image digest' "$WORK/out"

mkdir -p "$WORK/elsewhere"
( cd "$WORK/elsewhere" && "$MEMORY" check --repo "$REPO_KEY" ) > "$WORK/out" 2> "$WORK/err"
check "--repo names the repository outside a checkout" test $? -eq 0

( cd "$WORK/elsewhere" && "$MEMORY" check ) > "$WORK/out" 2> "$WORK/err"
check "check without a checkout or --repo is a failure" test $? -ne 0
check "the failure says how to name the repository" \
    grep -Fq -- '--repo' "$WORK/err"

# ---------------------------------------------------------------------------
# The seats' write discipline: two append, three do not.
# ---------------------------------------------------------------------------

ROLES=$REPO/image/agent/roles
check "the implementer overlay names the only writer" \
    grep -Fq 'agent/bin/memory' "$ROLES/implementer/agent/APPEND_SYSTEM.md"
check "the implementer overlay states what must hold before an append" \
    grep -Fq 'only when all of this holds' "$ROLES/implementer/agent/APPEND_SYSTEM.md"
check "the implementer overlay names the append command and its source ticket" \
    grep -Fq -- '--source <this ticket>' "$ROLES/implementer/agent/APPEND_SYSTEM.md"
check "the reviewer overlay gates a lesson on a blocking finding" \
    grep -Fq 'only when you write a blocking finding' "$ROLES/reviewer/agent/APPEND_SYSTEM.md"
check "the reviewer overlay writes the class, not the instance" \
    grep -Fq 'never append the instance' "$ROLES/reviewer/agent/APPEND_SYSTEM.md"
check "the reviewer overlay names the append command" \
    grep -Fq 'append-lesson' "$ROLES/reviewer/agent/APPEND_SYSTEM.md"
for role in planner release general; do
    check "the $role overlay appends nothing" \
        grep -Fq 'you append nothing' "$ROLES/$role/agent/APPEND_SYSTEM.md"
done

# ---------------------------------------------------------------------------
# audit: the readback that joins a ticket's revision stamp to the review
# outcome the platform already records.
#
# The fixture mirrors the shape of the records the epic's baseline was measured
# on: 39 delivered (`done`) tickets, 13 of them with at least one review
# send-back, 22 send-backs in all, plus one ticket that was started and
# cancelled before it ever reached review. The recorded baseline — "13 of 40
# delivered tickets ... 22 send-backs, 0.55 per ticket" — counted that cancelled
# ticket in its denominator; the audit counts the delivered column, so the same
# records read 39 and 0.56. The reconciliation is stated in `docs/README.md`,
# and the checks below pin the three copies of the reading (the help, the docs
# and this fixture) so they cannot drift apart again.
# ---------------------------------------------------------------------------

AUDIT=$WORK/audit
mkdir -p "$AUDIT/timeline" "$AUDIT/usage"
jq -n '([range(1; 40) as $n
        | {id: ("issue-" + ($n | tostring)),
           identifier: ("MIR-" + ($n | tostring)),
           status: "done",
           metadata: {}}]
    + [{id: "issue-cancelled", identifier: "MIR-102",
        status: "cancelled", metadata: {}}])' > "$AUDIT/issues.json"
for n in $(seq 1 39); do
    # 13 tickets carry at least one send-back: 1..9 carry two, 10..13 carry one.
    back=0
    [ "$n" -le 13 ] && back=1
    [ "$n" -le 9 ] && back=2
    jq -n --argjson b "$back" '
        [{type: "activity", action: "created", details: {}},
         {type: "activity", action: "status_changed", details: {from: "todo", to: "in_progress"}}]
        + [range(0; $b) | {type: "activity", action: "status_changed",
                           details: {from: "in_review", to: "in_progress"}}]
        + [{type: "activity", action: "status_changed",
            details: {from: "in_review", to: "awaiting_merge"}}]' \
        > "$AUDIT/timeline/issue-$n.json"
    jq -n --argjson n "$n" \
        '{total_input_tokens: ($n * 100), total_output_tokens: ($n * 10),
          total_cache_read_tokens: ($n * 1000), task_count: 1,
          terminal_task_count: 1}' > "$AUDIT/usage/issue-$n.json"
done
# The one ticket the recorded baseline counted and the audit does not: started,
# cancelled before review, never delivered, and therefore not a delivered ticket.
jq -n '[{type: "activity", action: "created", details: {}},
        {type: "activity", action: "status_changed", details: {from: "backlog", to: "todo"}},
        {type: "activity", action: "status_changed", details: {from: "todo", to: "in_progress"}},
        {type: "activity", action: "status_changed", details: {from: "in_progress", to: "cancelled"}}]' \
    > "$AUDIT/timeline/issue-cancelled.json"
jq -n '{total_input_tokens: 10, total_output_tokens: 1, total_cache_read_tokens: 100}' \
    > "$AUDIT/usage/issue-cancelled.json"
FAKE_ISSUES=$AUDIT/issues.json
FAKE_TIMELINE_DIR=$AUDIT/timeline
FAKE_USAGE_DIR=$AUDIT/usage
export FAKE_ISSUES FAKE_TIMELINE_DIR FAKE_USAGE_DIR

: > "$MULTICA_LOG"
memory audit proj-baseline
check "audit exits 0" test "$STATUS" -eq 0
check "audit names its columns" grep -Fq 'MEMORY REVISION' "$WORK/out"
check "audit prints one line per delivered ticket" \
    test "$(grep -c '^MIR-' "$WORK/out")" -eq 39
check "audit scopes the list to the project" grep -Fq 'proj-baseline' "$MULTICA_LOG"
check "audit reads the project's delivered tickets" grep -Fq -- '--status done' "$MULTICA_LOG"
check "audit counts the delivered column, so the cancelled ticket is not a row" \
    test -z "$(grep -F 'MIR-102' "$WORK/out")"
check "audit reproduces the documented reading of the recorded records" \
    grep -Fq 'summary: 39 delivered tickets, 13 with at least one send-back, 22 send-backs, 0.56 per ticket, 39 unstamped' "$WORK/out"
check "the reading the audit prints is the one the docs state" \
    grep -Fq '39 delivered tickets, 13 with at least one send-back, 22 send-backs, 0.56 per ticket' "$REPO/docs/README.md"
help_of "$WORK/help.txt"
check "the reading the audit prints is the one the help states" \
    grep -Fq '39 delivered tickets, 13 with at least one send-back, 22 send-backs, 0.56 per ticket' \
    "$WORK/help.txt"
check "a ticket with no stamp is reported, not omitted" \
    test "$(awk '$1 == "MIR-30" { print $2 }' "$WORK/out")" = unstamped
check "the send-back count comes from the timeline" \
    test "$(awk '$1 == "MIR-1" { print $3 }' "$WORK/out")" -eq 2
check "a ticket with one send-back counts one" \
    test "$(awk '$1 == "MIR-13" { print $3 }' "$WORK/out")" -eq 1
check "a ticket with none counts none" \
    test "$(awk '$1 == "MIR-14" { print $3 }' "$WORK/out")" -eq 0
check "the token counts come from usage" \
    grep -Fq '100 in / 10 out / 1000 cache-read' "$WORK/out"
check "the audit writes nothing" \
    test -z "$(grep -E 'doc edit|metadata set' "$MULTICA_LOG")"

# The stamp column: the revision injection wrote is printed verbatim, and the
# summary's unstamped count follows the records rather than a constant.
STAMPED=$WORK/audit-stamped
cp -R "$AUDIT" "$STAMPED"
jq 'map(if .identifier == "MIR-7" or .identifier == "MIR-39"
        then .metadata = {"memory-revision": "5/6/000000000007"} else . end)' \
    "$AUDIT/issues.json" > "$STAMPED/issues.json"
FAKE_ISSUES=$STAMPED/issues.json
memory audit proj-baseline
check "a stamped ticket prints the stamp injection wrote" \
    test "$(awk '$1 == "MIR-7" { print $2 }' "$WORK/out")" = 5/6/000000000007
check "the unstamped count follows the stamps" \
    grep -Fq '37 unstamped' "$WORK/out"
FAKE_ISSUES=$AUDIT/issues.json

# More delivered tickets than one page: the audit advances the offset rather
# than reporting the first page as the whole project.
: > "$MULTICA_LOG"
FAKE_PAGE_MAX=25
export FAKE_PAGE_MAX
memory audit proj-baseline
unset FAKE_PAGE_MAX
check "a paged project still prints every ticket" \
    test "$(grep -c '^MIR-' "$WORK/out")" -eq 39
check "the audit pages with an offset" grep -Fq -- '--offset 25' "$MULTICA_LOG"
check "the audit stops at the last page" \
    test -z "$(grep -F 'issue list' "$MULTICA_LOG" | grep -F -- '--offset 50')"

# What counts as a send-back: a review status back to its own progress status,
# matched by stem so a workflow's spec or human pair counts and a mismatched
# one does not.
RULE=$WORK/audit-rule
mkdir -p "$RULE/timeline" "$RULE/usage"
jq -n '[900, 901, 902, 903, 904]
    | map({id: ("rule-" + tostring), identifier: ("MIR-" + tostring),
           status: "done", metadata: {}})' > "$RULE/issues.json"
rule_timeline() {
    jq -n --arg from "$2" --arg to "$3" '
        [{type: "activity", action: "priority_changed", details: {}},
         {type: "activity", action: "task_completed", details: {}},
         {type: "activity", action: "status_changed", details: {from: $from, to: $to}}]' \
        > "$RULE/timeline/$1.json"
}
rule_timeline rule-900 in_review in_progress
rule_timeline rule-901 spec_review spec_progress
rule_timeline rule-902 human_review in_progress
rule_timeline rule-903 todo in_progress
rule_timeline rule-904 in_review awaiting_merge
for n in 900 901 902 903 904; do
    jq -n '{total_input_tokens: 1, total_output_tokens: 1, total_cache_read_tokens: 1}' \
        > "$RULE/usage/rule-$n.json"
done
FAKE_ISSUES=$RULE/issues.json
FAKE_TIMELINE_DIR=$RULE/timeline
FAKE_USAGE_DIR=$RULE/usage
export FAKE_ISSUES FAKE_TIMELINE_DIR FAKE_USAGE_DIR

memory audit proj-rule
check "a review status back to its own progress status is one send-back" \
    test "$(awk '$1 == "MIR-900" { print $3 }' "$WORK/out")" -eq 1
check "a spec review send-back is the same transition" \
    test "$(awk '$1 == "MIR-901" { print $3 }' "$WORK/out")" -eq 1
check "a review status back to a different progress status is not a send-back" \
    test "$(awk '$1 == "MIR-902" { print $3 }' "$WORK/out")" -eq 0
check "a status change that is not out of a review status is not a send-back" \
    test "$(awk '$1 == "MIR-903" { print $3 }' "$WORK/out")" -eq 0
check "a review status that did not go back is not a send-back" \
    test "$(awk '$1 == "MIR-904" { print $3 }' "$WORK/out")" -eq 0
check "the rule's summary counts two send-backs over five tickets" \
    grep -Fq 'summary: 5 delivered tickets, 2 with at least one send-back, 2 send-backs, 0.40 per ticket, 5 unstamped' "$WORK/out"

# A ticket whose outcome cannot be read is `?` in its column, and the readback
# carries on: one unreadable record does not hide the others. The row is not
# silently folded into the arithmetic — the summary names it, so a broken join
# cannot read as a healthy zero.
rm -f "$RULE/timeline/rule-904.json"
memory audit proj-rule
check "an unreadable timeline does not stop the readback" test "$STATUS" -eq 0
check "the unreadable column is a question mark" \
    test "$(awk '$1 == "MIR-904" { print $3 }' "$WORK/out")" = '?'
check "the other rows still print" test "$(grep -c '^MIR-' "$WORK/out")" -eq 5
check "the summary names the unreadable timeline" \
    grep -Fq '1 timelines unreadable' "$WORK/out"
check "an unreadable row is not counted as a healthy send-back zero" \
    grep -Fq 'summary: 5 delivered tickets, 2 with at least one send-back, 2 send-backs, 0.40 per ticket, 5 unstamped, 1 timelines unreadable' "$WORK/out"

rm -f "$RULE/usage/rule-900.json"
memory audit proj-rule
check "an unreadable usage record is a question mark in its column" \
    test "$(awk '$1 == "MIR-900" { print $4 }' "$WORK/out")" = '?'
check "the summary names the unreadable usage" \
    grep -Fq '1 usage records unreadable' "$WORK/out"

# Nothing readable at all: the summary says so instead of reporting a healthy
# zero over a join that never happened.
rm -f "$RULE"/timeline/*.json "$RULE"/usage/*.json
memory audit proj-rule
check "a wholly unreadable project still exits 0" test "$STATUS" -eq 0
check "every unreadable row is named in the summary" \
    grep -Fq 'summary: 5 delivered tickets, 0 with at least one send-back, 0 send-backs, 0.00 per ticket, 5 unstamped, 5 timelines unreadable, 5 usage records unreadable' "$WORK/out"

jq -n '[]' > "$WORK/audit-empty.json"
FAKE_ISSUES=$WORK/audit-empty.json
memory audit proj-empty
check "an empty project is a summary of zero, not a failure" test "$STATUS" -eq 0
check "the empty summary divides by zero safely" \
    grep -Fq 'summary: 0 delivered tickets, 0 with at least one send-back, 0 send-backs, 0.00 per ticket, 0 unstamped' "$WORK/out"

memory audit
check "audit without a project is a usage error" test "$STATUS" -eq 2
check "the usage error asks for the project" grep -Fq 'audit needs a project' "$WORK/err"

help_of "$WORK/help.txt"
# The verb list is the USAGE block, not the prose further down that repeats the
# same command: a help that lost the line but kept the paragraph still tells an
# operator nothing they can type.
sed -n '/^USAGE/,/^$/p' "$WORK/help.txt" > "$WORK/help-usage.txt"
check "the help documents the audit" \
    grep -Fq 'memory audit <project>' "$WORK/help-usage.txt"

# The stamp the audit reads is proven twice over, behaviourally: the fixture
# below is stamped under the key injection writes and the audit prints it, and
# tests/image.sh asserts injection stamps that key.

# ---------------------------------------------------------------------------
# The root graph (spec 0004, D9 and D10).
#
# A root is a chat session, a ticket or an epic; its document holds one row per
# run and the artifacts that run produced. Evidence is appended beside the run's
# session file while the run is alive, and a fold publishes it — from a run that
# survived and from a sweep over the transcripts of one that did not.
#
# The store here holds no memory documents at all, on purpose: the graph reads
# and writes no store content (D12), so nothing below may need one.
# ---------------------------------------------------------------------------

# roots_store <dir> — an empty knowledge base for the graph to write roots into.
roots_store() {
    dir=$1
    mkdir -p "$dir/docs" "$dir/sessions"
    jq -n '{folders:[],docs:[]}' > "$dir/list.json"
    use_store "$dir"
}

# root_content <dir> <title> — the document the graph opened for a root.
root_content() {
    id=$(jq -r --arg title "$2" '.docs[] | select(.title == $title) | .id' "$1/list.json")
    jq -r '.content' "$1/docs/$id.json"
}

# root_ids <dir> <title> — how many documents carry one title.
root_ids() {
    jq -r --arg title "$2" '[.docs[] | select(.title == $title)] | length' "$1/list.json"
}

# evidence_header <file> — the run's header line.
evidence_header() {
    head -n 1 "$1"
}

# transcript <file> <session-id> <parent> <last-timestamp>
#
# A minimal Pi transcript: a session header carrying the id and, for a
# sub-agent, the session that started it; one tool call; and a final record
# whose timestamp and error state the caller chooses.
transcript() {
    file=$1
    sid=$2
    parent=$3
    ended=$4
    errored=$5
    if [ -n "$parent" ]; then
        printf '{"type":"session","version":3,"id":"%s","timestamp":"2026-12-03T14:39:00.000Z","cwd":"/work","parentSession":"%s"}\n' \
            "$sid" "$parent" > "$file"
    else
        printf '{"type":"session","version":3,"id":"%s","timestamp":"2026-12-03T14:39:00.000Z","cwd":"/work"}\n' \
            "$sid" > "$file"
    fi
    printf '{"type":"message","id":"a1","parentId":null,"timestamp":"2026-12-03T14:39:59.000Z","message":{"role":"assistant","content":[{"type":"toolCall","toolCallId":"t1","toolName":"fetch_content","input":{"url":"https://example.com/one"}}],"timestamp":1}}\n' \
        >> "$file"
    if [ "$errored" = yes ]; then
        printf '{"type":"message","id":"b2","parentId":"a1","timestamp":"%s","message":{"role":"toolResult","toolCallId":"t1","toolName":"fetch_content","isError":true,"content":[{"type":"text","text":"aborted"}],"timestamp":2}}\n' \
            "$ended" >> "$file"
    else
        printf '{"type":"message","id":"b2","parentId":"a1","timestamp":"%s","message":{"role":"assistant","content":[{"type":"text","text":"done"}],"stopReason":"stop","timestamp":2}}\n' \
            "$ended" >> "$file"
    fi
}

R=$WORK/roots
roots_store "$R"
SESSIONS=$R/sessions

# A run with no session file keeps its evidence under the agent dir; point that
# at the fixture, so the checks never write into a real one.
SBX_AGENT_DIR=$WORK/agent
export SBX_AGENT_DIR

MULTICA_TICKET=mir-375
export MULTICA_TICKET

# --- a run opens its evidence where the crash will leave it -----------------

transcript "$SESSIONS/2026-12-03T14-40-00_run1.jsonl" run1 "" 2026-12-03T14:40:02.000Z no
memory roots begin --session "$SESSIONS/2026-12-03T14-40-00_run1.jsonl" \
    --seat implementer --revision 5/6/1a2b3c4d5e6f
EVIDENCE=$OUT
check "begin exits 0" test "$STATUS" -eq 0
check "begin names the evidence file it opened" \
    test "$EVIDENCE" = "$SESSIONS/2026-12-03T14-40-00_run1.jsonl.evidence"
check "the evidence file is beside the run's session file" test -f "$EVIDENCE"
check "the evidence header names the root the ticket resolves" \
    grep -Fq '"root":"ticket:mir-375"' "$EVIDENCE"
check "the evidence header names the seat" grep -Fq '"seat":"implementer"' "$EVIDENCE"
check "the evidence header records the revision the run read" \
    grep -Fq '"revision":"5/6/1a2b3c4d5e6f"' "$EVIDENCE"
check "the run id is the session's own id" grep -Fq '"run":"run1"' "$EVIDENCE"
check "the evidence header points at the transcript the sweep will read" \
    grep -Fq "\"session\":\"$SESSIONS/2026-12-03T14-40-00_run1.jsonl\"" "$EVIDENCE"

memory roots begin --session "$SESSIONS/2026-12-03T14-40-00_run1.jsonl" --seat implementer
check "a second begin for the same run reuses its evidence file" test "$OUT" = "$EVIDENCE"
check "a second begin writes no second header" test "$(grep -c '"run":' "$EVIDENCE")" -eq 1

# --- artifacts are appended at fetch time, once per source ------------------

memory roots artifact --evidence "$EVIDENCE" --value https://example.com/a \
    --what fetch_content --at 2026-12-03T14:40:00Z
check "an artifact is appended to the run's evidence file" \
    grep -Fq '"value":"https://example.com/a"' "$EVIDENCE"
memory roots artifact --evidence "$EVIDENCE" --value https://example.com/a --what fetch_content
check "a source fetched twice is one library row" \
    test "$(grep -c 'example.com/a' "$EVIDENCE")" -eq 1
memory roots artifact --evidence "$EVIDENCE" --value /work/report.json --kind path --what write
check "a written path is an artifact of its own kind" \
    grep -Fq '"kind":"path","value":"/work/report.json"' "$EVIDENCE"
check "the artifact carries what it was and when" \
    grep -Fq '"what":"fetch_content"},"at":"2026-12-03T14:40:00Z"' "$EVIDENCE"

memory roots artifact --evidence "$WORK/nowhere.evidence" --value https://example.com/x
fails "an artifact for a run that never began is refused" 'no evidence file'

# --- the run's own status, written once -------------------------------------

memory roots finish --evidence "$EVIDENCE"
check "finish records the status the run claims" grep -Fq '"status":"completed"' "$EVIDENCE"
memory roots finish --evidence "$EVIDENCE" --status failed
check "a second finish does not overwrite the first status" \
    test "$(grep -c '"status":' "$EVIDENCE")" -eq 1
memory roots finish --evidence "$EVIDENCE" --status orphaned
fails "a run may not claim orphaned by itself" 'never claims orphaned'

# --- a fold publishes the run into its root ---------------------------------

FAKE_CREATE_LOG=$WORK/root-creates.log
export FAKE_CREATE_LOG
: > "$FAKE_CREATE_LOG"

memory roots fold --evidence "$EVIDENCE"
check "fold exits 0" test "$STATUS" -eq 0
check "the root document is created on first use" \
    test "$(root_ids "$R" 'root — ticket:mir-375')" -eq 1
check "the root lives in the roots folder" \
    test "$(jq -r '[.folders[] | select(.title == "roots")] | length' "$R/list.json")" -eq 1
check "the roots folder is created once" test "$(grep -c '^folder roots$' "$FAKE_CREATE_LOG")" -eq 1
root_content "$R" 'root — ticket:mir-375' > "$WORK/root-ticket.md"
check "the root document carries one row for the run" \
    test "$(grep -c '^run: ' "$WORK/root-ticket.md")" -eq 1
check "the row names the seat, the run, the status and the revision read" \
    grep -Fq 'run: seat=implementer id=run1 status=completed revision=5/6/1a2b3c4d5e6f artifacts=2' \
    "$WORK/root-ticket.md"
check "the run's artifacts are in its root" \
    grep -Fq 'artifact: url https://example.com/a — fetch_content — 2026-12-03T14:40:00Z' \
    "$WORK/root-ticket.md"
check "a written path is in its root too" \
    grep -Fq 'artifact: path /work/report.json — write — ' "$WORK/root-ticket.md"
check "the root document has exactly one end marker" \
    test "$(grep -c -x 'end of root' "$WORK/root-ticket.md")" -eq 1

cp "$WORK/root-ticket.md" "$WORK/root-ticket-before.md"
memory roots fold --evidence "$EVIDENCE"
root_content "$R" 'root — ticket:mir-375' > "$WORK/root-ticket.md"
check "folding the same evidence twice changes nothing" \
    cmp -s "$WORK/root-ticket-before.md" "$WORK/root-ticket.md"
check "it says so rather than folding silently" grep -Fq 'already recorded' "$WORK/out"

memory roots artifact --evidence "$EVIDENCE" --value https://example.com/late --what fetch_content
memory roots fold --evidence "$EVIDENCE"
root_content "$R" 'root — ticket:mir-375' > "$WORK/root-ticket.md"
check "a run that gathered more rewrites its own row" \
    grep -Fq 'id=run1 status=completed revision=5/6/1a2b3c4d5e6f artifacts=3' "$WORK/root-ticket.md"
check "the rewritten row is still one row" \
    test "$(grep -c '^run: ' "$WORK/root-ticket.md")" -eq 1
check "the rest of the document is left alone" grep -Fq 'artifact: url https://example.com/a ' "$WORK/root-ticket.md"

# --- three kinds of root, each one document, each reused --------------------

transcript "$SESSIONS/2026-12-03T14-40-00_chat9.jsonl" chat9 "" 2026-12-03T14:40:03.000Z no
unset MULTICA_TICKET
memory roots begin --session "$SESSIONS/2026-12-03T14-40-00_chat9.jsonl" --seat general
CHAT_EVIDENCE=$OUT
check "a chat run resolves to a chat root" grep -Fq '"root":"chat:chat9"' "$CHAT_EVIDENCE"
memory roots finish --evidence "$CHAT_EVIDENCE"
memory roots fold --evidence "$CHAT_EVIDENCE"
check "a chat session resolves to one root document" \
    test "$(root_ids "$R" 'root — chat:chat9')" -eq 1
memory roots fold --evidence "$CHAT_EVIDENCE"
check "and reuses it" test "$(root_ids "$R" 'root — chat:chat9')" -eq 1

EPIC_EVIDENCE=$("$MEMORY" roots begin --root epic:mir-383 --run epicrun --seat planner)
check "an epic-scoped run resolves to an epic root" grep -Fq '"root":"epic:mir-383"' "$EPIC_EVIDENCE"
memory roots finish --evidence "$EPIC_EVIDENCE"
memory roots fold --evidence "$EPIC_EVIDENCE"
memory roots fold --evidence "$EPIC_EVIDENCE"
check "an epic resolves to one root document, created once" \
    test "$(root_ids "$R" 'root — epic:mir-383')" -eq 1
check "three roots are three documents" test "$(jq -r '.docs | length' "$R/list.json")" -eq 3
check "the roots folder is still created once" \
    test "$(grep -c '^folder roots$' "$FAKE_CREATE_LOG")" -eq 1

memory roots begin --root nope:x
fails "a root kind outside chat, ticket and epic is refused" 'a root is chat, ticket or epic'
memory roots begin --root ticket:
fails "a root with no id is refused" 'needs an id'

# --- the reference crash, replayed ------------------------------------------
#
# A sub-agent torn down 261 ms after its parent's final record, with eighteen
# fetched sources in its transcript. The child wrote no status of its own — it
# was not there to — so the sweep classifies it, and its sources are still
# reachable from the root it belonged to.

CRASH=$WORK/crash
mkdir -p "$CRASH"
PARENT=$CRASH/parent.jsonl
transcript "$PARENT" parent1 "" 2026-12-03T14:40:01.402Z no
CHILD=$CRASH/child.jsonl
transcript "$CHILD" child1 "$PARENT" 2026-12-03T14:40:01.663Z yes
CHILD_EVIDENCE=$CRASH/child.jsonl.evidence
"$MEMORY" roots begin --session "$CHILD" --root ticket:mir-375 --seat implementer \
    --revision 5/6/1a2b3c4d5e6f > /dev/null
for n in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18; do
    "$MEMORY" roots artifact --evidence "$CHILD_EVIDENCE" \
        --value "https://example.com/source-$n" --what fetch_content \
        --at 2026-12-03T14:40:00Z
done
check "the child registered eighteen sources" \
    test "$(grep -c 'source-' "$CHILD_EVIDENCE")" -eq 18
check "the child wrote no status of its own" \
    test "$(grep -c '"status":' "$CHILD_EVIDENCE")" -eq 0

memory roots sweep --sessions "$CRASH"
check "the sweep exits 0" test "$STATUS" -eq 0
root_content "$R" 'root — ticket:mir-375' > "$WORK/root-crash.md"
check "the torn-down run is reachable from its root" grep -Fq 'id=child1' "$WORK/root-crash.md"
check "it is marked orphaned, not failed" \
    grep -Fq 'run: seat=implementer id=child1 status=orphaned revision=5/6/1a2b3c4d5e6f artifacts=18' \
    "$WORK/root-crash.md"
check "the delta to the parent's last record is recorded" grep -Fq 'delta=261' "$WORK/root-crash.md"
check "its eighteen sources are attached to the root" \
    test "$(grep -c 'artifact: url https://example.com/source-' "$WORK/root-crash.md")" -eq 18
check "no run is marked failed" test "$(grep -c 'status=failed' "$WORK/root-crash.md")" -eq 0

# The sweep is idempotent: the same transcripts produce the same document.
cp "$WORK/root-crash.md" "$WORK/root-crash-before.md"
memory roots sweep --sessions "$CRASH"
root_content "$R" 'root — ticket:mir-375' > "$WORK/root-crash.md"
check "sweeping twice produces the same root document" \
    cmp -s "$WORK/root-crash-before.md" "$WORK/root-crash.md"
check "sweeping twice adds no row" test "$(grep -c '^run: ' "$WORK/root-crash.md")" -eq 2
check "the sweep reports what it read" grep -Fq 'already recorded' "$WORK/out"

# --- a status a run wrote itself is never overwritten -----------------------

OWN=$WORK/own-status
mkdir -p "$OWN"
transcript "$OWN/failed.jsonl" failed1 "" 2026-12-03T14:41:00.000Z yes
OWN_EVIDENCE=$OWN/failed.jsonl.evidence
"$MEMORY" roots begin --session "$OWN/failed.jsonl" --root ticket:mir-376 > /dev/null
"$MEMORY" roots finish --evidence "$OWN_EVIDENCE" --status failed > /dev/null
memory roots sweep --sessions "$OWN"
root_content "$R" 'root — ticket:mir-376' > "$WORK/root-own.md"
check "a status the run wrote is what the ledger keeps" grep -Fq 'id=failed1 status=failed' "$WORK/root-own.md"
check "the sweep did not reclassify it" test "$(grep -c 'status=completed' "$WORK/root-own.md")" -eq 0

# --- classification without a claimed status --------------------------------

CLASSIFY=$WORK/classify
mkdir -p "$CLASSIFY"
# An error far from its parent's end is the run's own failure, not teardown.
transcript "$CLASSIFY/late-parent.jsonl" lateparent "" 2026-12-03T14:30:00.000Z no
transcript "$CLASSIFY/late.jsonl" late1 "$CLASSIFY/late-parent.jsonl" 2026-12-03T14:41:00.000Z yes
"$MEMORY" roots begin --session "$CLASSIFY/late.jsonl" --root ticket:mir-377 > /dev/null
# A run that ended cleanly is completed.
transcript "$CLASSIFY/clean.jsonl" clean1 "" 2026-12-03T14:41:05.000Z no
"$MEMORY" roots begin --session "$CLASSIFY/clean.jsonl" --root ticket:mir-378 > /dev/null
memory roots sweep --sessions "$CLASSIFY"
root_content "$R" 'root — ticket:mir-377' > "$WORK/root-late.md"
check "an error far from the parent's end is failed, not orphaned" \
    grep -Fq 'id=late1 status=failed' "$WORK/root-late.md"
check "and records no teardown delta" test "$(grep -c 'delta=' "$WORK/root-late.md")" -eq 0
root_content "$R" 'root — ticket:mir-378' > "$WORK/root-clean.md"
check "a run that ended cleanly is completed" grep -Fq 'id=clean1 status=completed' "$WORK/root-clean.md"

# An interrupted run did not finish, however cleanly its transcript ends: the
# stop reason the platform records is what says so, and the run's own hook does
# not claim a status for an aborted session.
cat > "$CLASSIFY/aborted.jsonl" <<'ABORTED'
{"type":"session","version":3,"id":"aborted1","timestamp":"2026-12-03T14:39:00.000Z","cwd":"/work"}
{"type":"message","id":"a1","parentId":null,"timestamp":"2026-12-03T14:41:10.000Z","message":{"role":"assistant","content":[{"type":"text","text":"partial"}],"stopReason":"aborted","timestamp":2}}
ABORTED
"$MEMORY" roots begin --session "$CLASSIFY/aborted.jsonl" --root ticket:mir-381 > /dev/null
memory roots sweep --sessions "$CLASSIFY"
root_content "$R" 'root — ticket:mir-381' > "$WORK/root-aborted.md"
check "an aborted run is not recorded completed" \
    grep -Fq 'id=aborted1 status=failed' "$WORK/root-aborted.md"

# --- a run that fetched and registered nothing is a finding -----------------

LOST=$WORK/lost
mkdir -p "$LOST"
transcript "$LOST/lost.jsonl" lost1 "" 2026-12-03T14:42:00.000Z no
"$MEMORY" roots begin --session "$LOST/lost.jsonl" --root ticket:mir-379 > /dev/null
memory roots sweep --sessions "$LOST"
check "the finding names the run" grep -Fq 'run lost1' "$WORK/err"
check "the finding names the root" grep -Fq 'root — ticket:mir-379' "$WORK/err"
check "the finding says what was missing" grep -Fq 'registered none' "$WORK/err"
root_content "$R" 'root — ticket:mir-379' > "$WORK/root-lost.md"
check "the run is still recorded, with no artifacts" \
    grep -Fq 'id=lost1 status=completed revision=unstamped artifacts=0' "$WORK/root-lost.md"

# --- a torn final line loses nothing before it ------------------------------

TORN=$WORK/torn
mkdir -p "$TORN"
transcript "$TORN/torn.jsonl" torn1 "" 2026-12-03T14:42:30.000Z no
TORN_EVIDENCE=$TORN/torn.jsonl.evidence
"$MEMORY" roots begin --session "$TORN/torn.jsonl" --root ticket:mir-380 > /dev/null
"$MEMORY" roots artifact --evidence "$TORN_EVIDENCE" --value https://example.com/kept --what fetch_content > /dev/null
printf '{"artifact":{"kind":"url","valu' >> "$TORN_EVIDENCE"
memory roots fold --evidence "$TORN_EVIDENCE"
check "a truncated final line does not stop the fold" test "$STATUS" -eq 0
root_content "$R" 'root — ticket:mir-380' > "$WORK/root-torn.md"
check "everything written before the tear survives" \
    grep -Fq 'artifact: url https://example.com/kept' "$WORK/root-torn.md"

# --- the sweep refuses to classify a run that may still be alive ------------

memory roots sweep --sessions "$CLASSIFY" --min-age 3600
check "a run younger than --min-age is left for a later sweep" \
    grep -Fq 'skipped' "$WORK/out"

# --- a default sweep looks where the runs actually ran ----------------------
#
# The launcher mounts a run's own session directory and hands Pi its file, so the
# transcript — and the evidence beside it — is not always under the agent dir. A
# sweep with no --sessions has to find it anyway, which is what `begin` recording
# the directory is for.

OUTSIDE=$WORK/outside/sessions
mkdir -p "$OUTSIDE"
OUTSIDE_P=$(cd "$OUTSIDE" && pwd -P)
transcript "$OUTSIDE/r1.jsonl" outside1 "" 2026-12-03T14:43:00.000Z no
"$MEMORY" roots begin --session "$OUTSIDE/r1.jsonl" --root ticket:mir-382 > /dev/null
"$MEMORY" roots begin --session "$OUTSIDE/r1.jsonl" --root ticket:mir-382 > /dev/null
check "begin records the directory it put the evidence in" \
    grep -Fqx "$OUTSIDE_P" "$SBX_AGENT_DIR/agent/roots/evidence-dirs"
check "a directory is recorded once, however many runs open evidence in it" \
    test "$(grep -c -F -x "$OUTSIDE_P" "$SBX_AGENT_DIR/agent/roots/evidence-dirs")" -eq 1
memory roots sweep
check "a sweep with no --sessions exits 0" test "$STATUS" -eq 0
root_content "$R" 'root — ticket:mir-382' > "$WORK/root-outside.md"
check "a default sweep finds evidence left outside the agent dir" \
    grep -Fq 'id=outside1 status=completed' "$WORK/root-outside.md"
check "and says how many directories it walked" grep -Fq 'directories' "$WORK/out"

# --- a default sweep always walks the agent dir as itself -------------------
#
# The dirs file is a list of lines, but `agent_dir` prints a path fragment with
# no newline for the callers that compose it into a larger path. Written
# straight into the list it glued the agent dir to the first registered
# directory; with a registry of one entry that left a single path that names
# nothing, and a bare sweep died instead of folding the agent dir's evidence.

SAVED_AGENT_DIR=$SBX_AGENT_DIR
SBX_AGENT_DIR=$WORK/sweep-agent
export SBX_AGENT_DIR
SWEEP_SESSIONS=$WORK/one-registry/sessions
mkdir -p "$SWEEP_SESSIONS" "$SBX_AGENT_DIR/agent/roots"
SWEEP_AGENT_EVIDENCE=$SBX_AGENT_DIR/agent/roots/agentrun.evidence
transcript "$SWEEP_SESSIONS/agentrun.jsonl" agentrun "" 2026-12-03T15:00:02.000Z no
transcript "$SWEEP_SESSIONS/outsiderun.jsonl" outsiderun "" 2026-12-03T15:01:02.000Z no
"$MEMORY" roots begin --evidence "$SWEEP_AGENT_EVIDENCE" \
    --session "$SWEEP_SESSIONS/agentrun.jsonl" --root ticket:mir-390 > /dev/null
"$MEMORY" roots begin --session "$SWEEP_SESSIONS/outsiderun.jsonl" \
    --root ticket:mir-391 > /dev/null
SWEEP_SESSIONS_P=$(cd "$SWEEP_SESSIONS" && pwd -P)
printf '%s\n' "$SWEEP_SESSIONS_P" > "$SBX_AGENT_DIR/agent/roots/evidence-dirs"
memory roots sweep
check "a bare sweep with a one-entry registry exits 0" test "$STATUS" -eq 0
root_content "$R" 'root — ticket:mir-390' > "$WORK/root-agent-dir.md"
check "a bare sweep folds evidence under the agent dir" \
    grep -Fq 'id=agentrun status=completed' "$WORK/root-agent-dir.md"
root_content "$R" 'root — ticket:mir-391' > "$WORK/root-one-registry.md"
check "and folds evidence under the one registered directory" \
    grep -Fq 'id=outsiderun status=completed' "$WORK/root-one-registry.md"
check "and walked both directories" grep -Fq 'under 2 directories' "$WORK/out"

# Neither the agent dir nor anything in the registry exists: the refusal is
# still the answer, not a silent exit 0.
SBX_AGENT_DIR=$WORK/no-agent
memory roots sweep
fails "a bare sweep with nothing to walk still refuses" \
    'no session directory to sweep'

SBX_AGENT_DIR=$SAVED_AGENT_DIR
export SBX_AGENT_DIR

# --- a run's identity is its session, not the file it was written to --------
#
# `roots begin` runs from `before_agent_start`, before Pi has written the
# session header, so the id cannot come from the file: the caller passes the
# session id Pi already knows. Left to the file name, a sub-agent's row was
# keyed `session`, and the parent's and the child's blocks overwrote each other.

EARLY=$WORK/early
mkdir -p "$EARLY"
PARENT_ID=01a23c94-ed00-76f3-ae8e-85aa087949ac
CHILD_ID=01a23c96-44f5-7240-b1fc-54398dd643a6
# A file with no header at all: what `begin` sees in a real run.
: > "$EARLY/parent.jsonl"
: > "$EARLY/session.jsonl"

memory roots begin --session "$EARLY/parent.jsonl" --root "ticket:mir-372" \
    --run "$PARENT_ID" --seat implementer
PARENT_EARLY=$OUT
check "begin keys a run by the session id it was given" \
    grep -Fq "\"run\":\"$PARENT_ID\"" "$PARENT_EARLY"
memory roots begin --session "$EARLY/session.jsonl" --root "ticket:mir-372" \
    --run "$CHILD_ID" --seat implementer
CHILD_EARLY=$OUT
check "a second session of the same root is its own run" \
    grep -Fq "\"run\":\"$CHILD_ID\"" "$CHILD_EARLY"
check "neither falls back to the name of its file" \
    test "$(grep -h -c -e '"run":"parent"' -e '"run":"session"' "$PARENT_EARLY" "$CHILD_EARLY" | tr -cd '0-9')" -eq 0

# The header arrives later; the rows must already be keyed by their ids.
unset MULTICA_TICKET
: > "$EARLY/chat.jsonl"
memory roots begin --session "$EARLY/chat.jsonl" --run "$CHILD_ID" --seat general
CHAT_EARLY=$OUT
check "a chat root is the session id, before the header exists" \
    grep -Fq "\"root\":\"chat:$CHILD_ID\"" "$CHAT_EARLY"

"$MEMORY" roots artifact --evidence "$PARENT_EARLY" --value https://example.com/parent-a \
    --what fetch_content --at 2026-12-03T15:50:00Z
"$MEMORY" roots artifact --evidence "$CHILD_EARLY" --value https://example.com/child-b \
    --what fetch_content --at 2026-12-03T15:50:01Z
memory roots sweep --sessions "$EARLY"
check "the sweep exits 0" test "$STATUS" -eq 0
root_content "$R" 'root — ticket:mir-372' > "$WORK/root-early.md"
check "two runs of one root are two rows" \
    test "$(grep -c '^run: ' "$WORK/root-early.md")" -eq 2
check "the parent's row is keyed by its session id and keeps its artifact" \
    grep -Fq "run: seat=implementer id=$PARENT_ID status=" "$WORK/root-early.md"
check "the child's row is keyed by its own session id" \
    grep -Fq "id=$CHILD_ID" "$WORK/root-early.md"
check "the two rows carry their own artifacts" \
    test "$(grep -c 'artifact: url https://example.com/parent-a' "$WORK/root-early.md")" -eq 1
cp "$WORK/root-early.md" "$WORK/root-early-before.md"
memory roots sweep --sessions "$EARLY"
root_content "$R" 'root — ticket:mir-372' > "$WORK/root-early.md"
check "folding either again replaces neither" \
    cmp -s "$WORK/root-early-before.md" "$WORK/root-early.md"
check "and the child's artifact is still attached to the child" \
    grep -Fq 'artifact: url https://example.com/child-b' "$WORK/root-early.md"

# --- a sweep on the host reads the transcript the header names --------------
#
# The header keeps the session at the path it had inside the run's sandbox —
# Pi writes it under `/home/agent/.pi`, which on the host is the mounted agent
# dir. That string is not a path a host sweep can open, and the transcript it
# names is the file beside the evidence. The reference crash again, recorded the
# way a default `-p` run records it: torn down after a fetch, it must still fold
# orphaned rather than unknown.

HOSTED=$WORK/hosted
mkdir -p "$HOSTED/--work--"
HOSTED_RECORDED=/home/agent/.pi/agent/sessions/--work--/2026-12-03T15-45-00_hosted1.jsonl
transcript "$HOSTED/--work--/parent.jsonl" hostedparent "" 2026-12-03T15:50:03.882Z no
transcript "$HOSTED/--work--/2026-12-03T15-45-00_hosted1.jsonl" hosted1 \
    /home/agent/.pi/agent/sessions/--work--/parent.jsonl 2026-12-03T15:50:04.322Z yes
HOSTED_EVIDENCE=$HOSTED/--work--/2026-12-03T15-45-00_hosted1.jsonl.evidence
jq -cn --arg session "$HOSTED_RECORDED" \
    '{run:"hosted1", seat:"implementer", root:"ticket:mir-374",
      revision:"5/7/a5f4076c7216", session:$session,
      started:"2026-12-03T15:45:00Z"}' > "$HOSTED_EVIDENCE"
"$MEMORY" roots artifact --evidence "$HOSTED_EVIDENCE" --value https://example.com/hosted \
    --what fetch_content --at 2026-12-03T15:50:00Z
check "the header names a path no reader here has" test ! -f "$HOSTED_RECORDED"
memory roots sweep --sessions "$HOSTED"
check "a host sweep of the run exits 0" test "$STATUS" -eq 0
root_content "$R" 'root — ticket:mir-374' > "$WORK/root-hosted.md"
check "a run the host cannot find at its recorded path is classified anyway" \
    grep -Fq 'run: seat=implementer id=hosted1 status=orphaned revision=5/7/a5f4076c7216 artifacts=1' \
    "$WORK/root-hosted.md"
check "with the delta to its parent's last record" grep -Fq 'delta=440' "$WORK/root-hosted.md"
check "and the source it fetched" \
    grep -Fq 'artifact: url https://example.com/hosted' "$WORK/root-hosted.md"
check "not unknown" test "$(grep -c 'status=unknown' "$WORK/root-hosted.md")" -eq 0

# --- the nested layout a default `-p` run writes ----------------------------
#
# Pi keeps a sub-agent three levels inside its parent's directory: the child's
# transcript, and the evidence beside it, in
# `<sessions>/<parent>/<child>/run-0/`, while the parent's own transcript is one
# level under the sessions root, `<sessions>/<parent>.jsonl`. A parent is thus
# never beside its child's evidence, and a resolution that only looks there
# cannot reach it: the reference crash folded `failed` instead of `orphaned` on
# `sbx-pi:1.6.0-17`, from a child torn down one millisecond after its parent.

NESTED=$WORK/nested
NESTED_SESSIONS=$NESTED/sessions
NESTED_PARENT_ID=01a23cef-04f5-7e39-b17f-3b0a9b5c1e77
NESTED_CHILD_ID=01a23cef-54fe-7717-aa6a-413a750a9580
NESTED_RUN=$NESTED_SESSIONS/$NESTED_PARENT_ID/$NESTED_CHILD_ID/run-0
mkdir -p "$NESTED_RUN"
transcript "$NESTED_SESSIONS/$NESTED_PARENT_ID.jsonl" "$NESTED_PARENT_ID" "" \
    2026-12-03T17:24:16.668Z no
transcript "$NESTED_RUN/session.jsonl" "$NESTED_CHILD_ID" \
    "/home/agent/.pi/agent/sessions/$NESTED_PARENT_ID.jsonl" \
    2026-12-03T17:24:16.669Z yes
jq -cn --arg session "/home/agent/.pi/agent/sessions/$NESTED_PARENT_ID/$NESTED_CHILD_ID/run-0/session.jsonl" \
    '{run:"nested-child", seat:"implementer", root:"ticket:mir-393",
      revision:"5/7/a5f4076c7216", session:$session,
      started:"2026-12-03T17:24:00Z"}' \
    > "$NESTED_RUN/session.jsonl.evidence"
"$MEMORY" roots artifact --evidence "$NESTED_RUN/session.jsonl.evidence" \
    --value https://example.com/nested-1 --what fetch_content \
    --at 2026-12-03T17:24:10Z
"$MEMORY" roots artifact --evidence "$NESTED_RUN/session.jsonl.evidence" \
    --value https://example.com/nested-2 --what fetch_content \
    --at 2026-12-03T17:24:12Z
check "the nested evidence sits three levels under the sessions root" \
    test -f "$NESTED_SESSIONS/$NESTED_PARENT_ID/$NESTED_CHILD_ID/run-0/session.jsonl.evidence"
check "the parent's transcript is not beside its child's evidence" \
    test ! -f "$NESTED_RUN/$NESTED_PARENT_ID.jsonl"

# A parent that is nowhere under the sessions tree is not guessed at: the run
# it started is an error with no end to compare against, which is `failed`.
NESTED_GONE_PARENT=01a23cef-0aaa-7e39-b17f-3b0a9b5c1e77
NESTED_GONE_ID=01a23cef-7777-7717-aa6a-413a750a9580
NESTED_GONE=$NESTED_SESSIONS/$NESTED_GONE_PARENT/$NESTED_GONE_ID/run-0
mkdir -p "$NESTED_GONE"
transcript "$NESTED_GONE/session.jsonl" "$NESTED_GONE_ID" \
    "/home/agent/.pi/agent/sessions/$NESTED_GONE_PARENT.jsonl" \
    2026-12-03T17:25:00.000Z yes
jq -cn --arg session "/home/agent/.pi/agent/sessions/$NESTED_GONE_PARENT/$NESTED_GONE_ID/run-0/session.jsonl" \
    '{run:"nested-gone", seat:"implementer", root:"ticket:mir-394",
      revision:"5/7/a5f4076c7216", session:$session,
      started:"2026-12-03T17:25:00Z"}' \
    > "$NESTED_GONE/session.jsonl.evidence"

memory roots sweep --sessions "$NESTED_SESSIONS"
check "a sweep of the nested layout exits 0" test "$STATUS" -eq 0
root_content "$R" 'root — ticket:mir-393' > "$WORK/root-nested.md"
check "a sub-agent torn down with its parent folds orphaned, not failed" \
    grep -Fq 'run: seat=implementer id=nested-child status=orphaned revision=5/7/a5f4076c7216 artifacts=2' \
    "$WORK/root-nested.md"
check "with the delta to the parent's last record" grep -Fq 'delta=1' "$WORK/root-nested.md"
check "and the sources it fetched" \
    test "$(grep -c 'artifact: url https://example.com/nested-' "$WORK/root-nested.md")" -eq 2
check "no nested run is marked failed" test "$(grep -c 'status=failed' "$WORK/root-nested.md")" -eq 0
root_content "$R" 'root — ticket:mir-394' > "$WORK/root-nested-gone.md"
check "a parent that is not there is not guessed at: the run is failed" \
    grep -Fq 'id=nested-gone status=failed' "$WORK/root-nested-gone.md"
check "and records no teardown delta" test "$(grep -c 'delta=' "$WORK/root-nested-gone.md")" -eq 0

# --- a host sweep reports a run that fetched and registered nothing ---------

HOSTED_LOST=$WORK/hosted-lost
mkdir -p "$HOSTED_LOST/--work--"
transcript "$HOSTED_LOST/--work--/2026-12-03T15-51-00_hosted2.jsonl" hosted2 "" \
    2026-12-03T15:51:02.000Z no
jq -cn --arg session /home/agent/.pi/agent/sessions/--work--/2026-12-03T15-51-00_hosted2.jsonl \
    '{run:"hosted2", seat:"implementer", root:"ticket:mir-373",
      revision:"", session:$session, started:"2026-12-03T15:51:00Z"}' \
    > "$HOSTED_LOST/--work--/2026-12-03T15-51-00_hosted2.jsonl.evidence"
memory roots sweep --sessions "$HOSTED_LOST"
check "a host sweep still reports the run that registered none of its fetches" \
    grep -Fq 'run hosted2' "$WORK/err"
check "the finding names the root" grep -Fq 'root — ticket:mir-373' "$WORK/err"
check "and says what was missing" grep -Fq 'registered none' "$WORK/err"

# --- a transcript that is genuinely not there stays unknown, and says so ----

GONE=$WORK/gone
mkdir -p "$GONE"
jq -cn '{run:"gone1", seat:"implementer", root:"ticket:mir-371", revision:"",
          session:"/home/agent/.pi/agent/sessions/--work--/gone.jsonl",
          started:"2026-12-03T15:52:00Z"}' > "$GONE/gone.jsonl.evidence"
memory roots sweep --sessions "$GONE"
check "a missing transcript is unknown, not failed" test "$STATUS" -eq 0
root_content "$R" 'root — ticket:mir-371' > "$WORK/root-gone.md"
check "the run is recorded unknown" grep -Fq 'id=gone1 status=unknown' "$WORK/root-gone.md"
check "the sweep says which transcript it looked for" \
    grep -Fq 'no transcript at /home/agent/.pi/agent/sessions/--work--/gone.jsonl' "$WORK/err"
check "a missing file is never classified as failure" \
    test "$(grep -c 'status=failed' "$WORK/root-gone.md")" -eq 0

# --- D12: the graph is not the store ---------------------------------------
#
# The same transcripts, once with injection switched off. Nothing about the
# roots, the artifacts or the classification may differ: the switch turns off
# injection, and the graph is not injection. This comparison is the whole
# check — a sweep that produced the same rows with the switch on has shown
# the graph carries no kill switch of its own, which no reading of the files
# that implement it could show.

SWITCHED=$WORK/switched
roots_store "$SWITCHED"
cp -R "$CRASH"/. "$SWITCHED/sessions/"
export MULTICA_MEMORY_DISABLE=1
memory roots sweep --sessions "$SWITCHED/sessions"
check "the sweep runs with the store switched off" test "$STATUS" -eq 0
unset MULTICA_MEMORY_DISABLE
root_content "$SWITCHED" 'root — ticket:mir-375' > "$WORK/root-switched.md"
check "the same roots, artifacts and classification are produced" \
    test "$(grep '^run: .*id=child1' "$WORK/root-crash-before.md")" \
       = "$(grep '^run: .*id=child1' "$WORK/root-switched.md")"
check "the switched-off sweep attaches the same eighteen sources" \
    test "$(grep -c 'artifact: url https://example.com/source-' "$WORK/root-switched.md")" -eq 18
check "the switched-off sweep adds no row the other does not hold" \
    test "$(grep -c '^run: ' "$WORK/root-switched.md")" -eq 1
check "the switched-off store still holds no memory document" \
    test "$(jq -r '[.docs[] | select(.title | startswith("memory"))] | length' "$SWITCHED/list.json")" -eq 0

# --- the help is the contract -----------------------------------------------

help_of "$WORK/help.txt"
check "the top-level help exits 0" test "$HELP_STATUS" -eq 0
check "the help routes to the root graph" grep -Fq 'memory roots <verb>' "$WORK/help.txt"
help_of "$WORK/roots-help.txt" roots
check "roots --help exits 0" test "$HELP_STATUS" -eq 0
check "roots has its own help" grep -Fq 'memory roots sweep' "$WORK/roots-help.txt"
check "the help names the evidence file" grep -Fq '<session>.evidence' "$WORK/roots-help.txt"
check "the help keeps the two sweeps apart" \
    grep -Fq 'The sweep never restarts anything' "$WORK/roots-help.txt"

printf '# %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
