/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** Conversions between GtkTextIter positions and LSP positions (line, UTF-16 code unit column). */
namespace Scratch.Plugins.Lsp.Text {
    public int utf16_column (Gtk.TextIter iter) {
        var start = iter;
        start.set_line_offset (0);
        int units = 0;
        while (!start.equal (iter)) {
            units += start.get_char () > 0xFFFF ? 2 : 1;
            start.forward_char ();
        }

        return units;
    }

    public Gtk.TextIter iter_at (Gtk.TextBuffer buffer, int line, int utf16_col) {
        Gtk.TextIter iter;
        buffer.get_iter_at_line (out iter, line.clamp (0, buffer.get_line_count () - 1));
        int units = 0;
        while (units < utf16_col && !iter.ends_line ()) {
            units += iter.get_char () > 0xFFFF ? 2 : 1;
            iter.forward_char ();
        }

        return iter;
    }

    public Json.Node position (Gtk.TextIter iter) {
        var o = new Json.Object ();
        o.set_int_member ("line", iter.get_line ());
        o.set_int_member ("character", utf16_column (iter));
        return new Json.Node.alloc ().init_object (o);
    }

    public Json.Object text_document_position (string uri, Gtk.TextIter iter) {
        var doc = new Json.Object ();
        doc.set_string_member ("uri", uri);
        var params = new Json.Object ();
        params.set_object_member ("textDocument", doc);
        params.set_member ("position", position (iter));
        return params;
    }

    public Json.Node node (Json.Object o) {
        return new Json.Node.alloc ().init_object (o);
    }
}

namespace Scratch.Plugins.Lsp.Text {
    /** Plain text of an LSP MarkupContent / MarkedString / MarkedString[] node. */
    public string markup_text (Json.Node node) {
        switch (node.get_node_type ()) {
            case Json.NodeType.VALUE:
                return node.get_string () ?? "";
            case Json.NodeType.OBJECT:
                var o = node.get_object ();
                return o.has_member ("value") ? o.get_string_member ("value") : "";
            case Json.NodeType.ARRAY:
                var sb = new StringBuilder ();
                node.get_array ().foreach_element ((a, i, n) => {
                    var part = markup_text (n);
                    if (part != "") {
                        if (sb.len > 0) {
                            sb.append ("\n\n");
                        }

                        sb.append (part);
                    }
                });
                return sb.str;
            default:
                return "";
        }
    }
}
