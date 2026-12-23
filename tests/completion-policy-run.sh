#!/bin/sh
# Unit test for src/Services/CompletionPolicy.vala. Needs valac, glib and libgit2-glib.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
out=$(mktemp -d)
valac --pkg gio-2.0 --pkg libgit2-glib-1.0 -o "$out/policy-test" "$here/completion-policy-test.vala" "$root/src/Services/CompletionPolicy.vala"
"$out/policy-test"
rm -rf "$out"
