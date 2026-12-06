#!/bin/sh
# Builds and runs the LSP client test against the stub server. Needs valac, gtk+-3.0, gtksourceview-4, json-glib, gee, libsoup-free deps of HostExec.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out=$(mktemp -d)
valac -X -DGETTEXT_PACKAGE=\"test\" --pkg gtk+-3.0 --pkg gtksourceview-4 --pkg json-glib-1.0 --pkg gee-0.8 --pkg posix --pkg vte-2.91 --pkg gio-2.0 \
    -o "$out/rpc-test" \
    "$here/rpc-test.vala" "$root"/plugins/lsp/{RpcClient,Servers,Session,Text}.vala "$root/src/Services/HostExec.vala"
PATH="$here:$PATH" "$out/rpc-test"
rm -rf "$out"
