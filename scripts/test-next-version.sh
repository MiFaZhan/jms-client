#!/usr/bin/env bash
# test-next-version.sh — prove scripts/next-version.sh picks the version the
# commits imply, and that it refuses to pick one when they do not.
#
# Every case builds a throwaway repository and runs the real script in it, so
# the tag discovery and the `git log` range are exercised rather than stubbed.
# The failure that matters most is the one this guards: a push that publishes
# when nothing release-worthy changed, and a range that silently re-releases the
# previous version.

set -uo pipefail
cd "$(dirname "$0")/.."
root=$(pwd)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fails=0

# new_repo <dir> — a repository with the script copied in and nothing else.
new_repo() {
    mkdir -p "$1/scripts"
    cp "$root/scripts/next-version.sh" "$1/scripts/next-version.sh"
    git -C "$1" init -q -b main .
    git -C "$1" config user.email test@example.invalid
    git -C "$1" config user.name test
    git -C "$1" config commit.gpgsign false
}

commit() { git -C "$1" commit -q --allow-empty -m "$2"; }
tag()    { git -C "$1" tag "$2"; }

# check <dir> <expected> <label>
check() {
    local dir=$1 expected=$2 label=$3 got
    got=$(cd "$dir" && bash scripts/next-version.sh 2>&1)
    if [ "$got" = "$expected" ]; then
        printf '  ok    %-46s %s\n' "$label" "${got:-<none>}"
    else
        printf '  FAIL  %-46s got "%s", want "%s"\n' "$label" "$got" "$expected"
        fails=$((fails + 1))
    fi
}

echo "next-version"
r=$work/a; new_repo "$r"
commit "$r" "feat: the first feature"
check "$r" "v0.1.0" "no tag yet, first feature"

r=$work/b; new_repo "$r"
commit "$r" "feat: base"; tag "$r" v0.2.4
commit "$r" "docs: rewrite the manual"
check "$r" "" "docs only: nothing to release"
commit "$r" "release: bump the MCPB manifest to 0.2.4"
check "$r" "" "a release: stamp commit is not a change"

r=$work/c; new_repo "$r"
commit "$r" "feat: base"; tag "$r" v0.2.4
commit "$r" "fix: stop writing to a dropped waiter"
check "$r" "v0.2.5" "fix bumps the patch"

r=$work/d; new_repo "$r"
commit "$r" "feat: base"; tag "$r" v0.2.4
commit "$r" "fix: one"
commit "$r" "feat: web-channel file transfer"
check "$r" "v0.3.0" "feat outranks the fix beside it"

r=$work/e; new_repo "$r"
commit "$r" "feat: base"; tag "$r" v0.2.4
commit "$r" "feat(webxfer)!: drop the old channel"
check "$r" "v0.3.0" "breaking change in 0.x stays a minor"
commit "$r" "fix: another"; tag "$r" v0.3.0
commit "$r" "fix!: break the wire format"
check "$r" "v0.4.0" "0.x never promotes itself to 1.0"

r=$work/f; new_repo "$r"
commit "$r" "feat: base"; tag "$r" v1.2.3
commit "$r" "chore: tidy"; tag "$r" v1.2.4
commit "$r" "perf: faster dial"
check "$r" "v1.2.5" "perf bumps the patch"
commit "$r" "fix: after a merge"
git -C "$r" checkout -q -b side
commit "$r" "docs: branch noise"
git -C "$r" checkout -q main
git -C "$r" merge -q --no-ff side -m "Merge pull request #7 from someone/branch"
check "$r" "v1.2.5" "a merge commit is judged by the commits inside it"

r=$work/g; new_repo "$r"
commit "$r" "feat: base"; tag "$r" v2.0.0
commit "$r" "fix: a"; tag "$r" v2.0.1
commit "$r" "fix: b"; tag "$r" v2.0.2
check "$r" "" "the implied patch level is already tagged"

r=$work/h; new_repo "$r"
commit "$r" "feat: base"; tag "$r" v1-beta
commit "$r" "fix: a"
check "$r" "next-version: last tag 'v1-beta' is not vX.Y.Z" "a malformed tag fails loudly"

if [ "$fails" -ne 0 ]; then
    echo "next-version: $fails case(s) failed" >&2
    exit 1
fi
echo "next-version: all cases passed"
