#!/bin/sh
# Unit test for plugins/tasks/Providers.vala (project detection). Needs valac, glib, json-glib, gee.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
out=$(mktemp -d)
valac --pkg json-glib-1.0 --pkg gee-0.8 --pkg gio-2.0 -o "$out/tasks-test" "$here/tasks-test.vala" "$root/plugins/tasks/Providers.vala" "$root/plugins/tasks/Parsers.vala"
"$out/tasks-test"
rm -rf "$out"
