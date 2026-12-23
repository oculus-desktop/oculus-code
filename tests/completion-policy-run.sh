#!/bin/sh
# Unit test for src/Services/CompletionPolicy.vala. Needs valac and glib only.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
out=$(mktemp -d)
valac --pkg glib-2.0 -o "$out/policy-test" "$here/completion-policy-test.vala" "$root/src/Services/CompletionPolicy.vala"
"$out/policy-test"
rm -rf "$out"
