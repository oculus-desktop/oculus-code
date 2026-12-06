/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** Applying LSP TextEdits and WorkspaceEdits. */
namespace Scratch.Plugins.Lsp.Edits {
    private int compare_edits_descending (Json.Object a, Json.Object b) {
        var sa = a.get_object_member ("range").get_object_member ("start");
        var sb = b.get_object_member ("range").get_object_member ("start");
        var line = sb.get_int_member ("line") - sa.get_int_member ("line");
        if (line != 0) {
            return line > 0 ? 1 : -1;
        }

        var col = sb.get_int_member ("character") - sa.get_int_member ("character");
        return col > 0 ? 1 : (col < 0 ? -1 : 0);
    }

    /** Apply TextEdit[] to a buffer as one undo step. Returns whether anything changed. */
    public bool apply (Gtk.TextBuffer buffer, Json.Array edits) {
        var list = new Gee.ArrayList<Json.Object> ();
        edits.foreach_element ((a, i, n) => {
            list.add (n.get_object ());
        });
        // Last edit first, so earlier positions stay valid
        list.sort (compare_edits_descending);

        bool changed = false;
        buffer.begin_user_action ();
        foreach (var edit in list) {
            var range = edit.get_object_member ("range");
            var s = range.get_object_member ("start");
            var e = range.get_object_member ("end");
            var from = Text.iter_at (buffer, (int) s.get_int_member ("line"), (int) s.get_int_member ("character"));
            var to = Text.iter_at (buffer, (int) e.get_int_member ("line"), (int) e.get_int_member ("character"));
            var new_text = edit.get_string_member ("newText");
            if (from.get_text (to) == new_text) {
                continue;
            }

            buffer.delete (ref from, ref to);
            buffer.insert (ref from, new_text, -1);
            changed = true;
        }

        buffer.end_user_action ();
        return changed;
    }

    /** uri -> TextEdit[] from a WorkspaceEdit (`changes` or `documentChanges`; resource operations are ignored). */
    public Gee.HashMap<string, Json.Array> by_document (Json.Object edit) {
        var result = new Gee.HashMap<string, Json.Array> ();
        if (edit.has_member ("documentChanges")) {
            edit.get_array_member ("documentChanges").foreach_element ((a, i, n) => {
                var change = n.get_object ();
                if (change.has_member ("textDocument") && change.has_member ("edits")) {
                    result[change.get_object_member ("textDocument").get_string_member ("uri")] = change.get_array_member ("edits");
                }
            });
        } else if (edit.has_member ("changes")) {
            var changes = edit.get_object_member ("changes");
            foreach (var uri in changes.get_members ()) {
                result[uri] = changes.get_array_member (uri);
            }
        }

        return result;
    }
}
