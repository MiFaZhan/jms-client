#!/usr/bin/env bash
# Work out the next release tag from the commits since the last tag.
#
# Prints the tag (for example v0.2.6) on stdout and exits 0. Prints nothing and
# exits 0 when nothing since the last tag warrants a release, which is the
# common case: a push to main is usually documentation or a release's own
# version-stamp commit.
#
# The rule is conventional-commit based, so the version follows the commits
# rather than someone remembering to bump it:
#
#   feat                     -> minor
#   BREAKING CHANGE / feat!  -> major (in 0.x: minor, because 0.x has no stable
#                               surface to break and tooling should not decide
#                               on its own that the project is 1.0)
#   fix / perf               -> patch
#   docs / chore / ci / test / style / refactor
#                            -> no release on their own
#
# Two things are deliberately NOT release-worthy:
#
#   * `release:` commits, which release.sh writes while stamping the version.
#     Counting them would make every release schedule another one.
#   * bare merge commits. `git log --no-merges` reads the commits that came in,
#     so a squash or merge PR is judged by its own feat:/fix: subjects.
#
# Set DRY_RUN_TAG=<last-tag> to override tag discovery; the test script uses it.
set -euo pipefail

cd "$(dirname "$0")/.."

last=${DRY_RUN_TAG-$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD 2>/dev/null || true)}

if [ -n "$last" ]; then
    if ! [[ $last =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
        echo "next-version: last tag '$last' is not vX.Y.Z" >&2
        exit 1
    fi
    major=${BASH_REMATCH[1]}
    minor=${BASH_REMATCH[2]}
    patch=${BASH_REMATCH[3]}
    range="$last..HEAD"
else
    # No tag at all: everything is new, so treat it as the first feature.
    major=0 minor=0 patch=0
    range=HEAD
fi

breaking=0
feature=0
fix=0

# `type(scope)!:` and `type!:`.
breaking_re='^[[:alpha:]]+(\([^)]*\))?!:'

while IFS= read -r sha; do
    subject=$(git log -1 --format=%s "$sha")
    body=$(git log -1 --format=%b "$sha")

    case $subject in
        release:*) continue ;;
    esac

    # A breaking change is marked either on the subject (feat!:) or, when the
    # subject cannot say it, with a BREAKING CHANGE footer. Two traps here: a
    # `!?` would make the bang optional and every `type:` subject would count as
    # breaking, and an unquoted pattern ending in `!` is parsed as the negation
    # operator, so the regex lives in a variable.
    if [[ $subject =~ $breaking_re ]] || [[ $body == *"BREAKING CHANGE"* ]]; then
        breaking=1
        continue
    fi
    case $subject in
        feat:*|feat\(*) feature=1 ;;
        fix:*|fix\(*|perf:*|perf\(*) fix=1 ;;
    esac
done < <(git log --no-merges --format=%H "$range")

if [ "$breaking" -eq 1 ]; then
    # A major bump only means something once there is a 1.0 to break. In 0.x the
    # minor position is where incompatible changes have always gone.
    if [ "$major" -gt 0 ]; then
        next="v$((major + 1)).0.0"
    else
        next="v0.$((minor + 1)).0"
    fi
elif [ "$feature" -eq 1 ]; then
    next="v$major.$((minor + 1)).0"
elif [ "$fix" -eq 1 ]; then
    next="v$major.$minor.$((patch + 1))"
else
    exit 0
fi

# A tag cannot be reused, so an already-published version is never printed.
if git rev-parse -q --verify "refs/tags/$next" >/dev/null 2>&1; then
    echo "next-version: $next already exists; nothing to do" >&2
    exit 0
fi

printf '%s\n' "$next"
