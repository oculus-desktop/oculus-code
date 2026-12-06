#!/bin/sh
# Loads the language definitions in data/language-specs with GtkSourceView. Needs valac and gtksourceview-4; run under a
# display (xvfb-run or a session) since GtkSource initialises GTK.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
out=$(mktemp -d)
valac --pkg gtk+-3.0 --pkg gtksourceview-4 -o "$out/languages-test" "$here/languages-test.vala"
LANG_SPECS_DIR="$root/data/language-specs" "$out/languages-test"
rm -rf "$out"
