#!/bin/sh
# Test for the git-ignore rule of inline completions (src/Services/CompletionPolicy.vala) in a temporary git repository.
# Needs valac, glib, libgit2-glib and git.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
out=$(mktemp -d)
valac --pkg glib-2.0 --pkg libgit2-glib-1.0 -o "$out/git-ignore-test" "$here/git-ignore-test.vala" "$root/src/Services/CompletionPolicy.vala"
mkdir "$out/repo"
GIT_IGNORE_TEST_DIR="$out/repo" "$out/git-ignore-test"
rm -rf "$out"
