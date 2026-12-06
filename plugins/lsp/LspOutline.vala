/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** Symbol outline (textDocument/documentSymbol) for every language that has a language server. */
public class Scratch.Plugins.Lsp.Outline : Scratch.Services.SymbolOutline {
    public delegate DocState? StateLookup (Scratch.Services.Document doc);
    private unowned StateLookup lookup;
    private uint serial = 0;

    public Outline (Scratch.Services.Document doc, StateLookup lookup) {
        Object (orientation: Gtk.Orientation.VERTICAL, hexpand: true, doc: doc);
        this.lookup = lookup;
    }

    static construct {
        filters = {
            Scratch.Services.SymbolType.CLASS,
            Scratch.Services.SymbolType.CONSTRUCTOR,
            Scratch.Services.SymbolType.PROPERTY,
            Scratch.Services.SymbolType.METHOD,
            Scratch.Services.SymbolType.STRUCT,
            Scratch.Services.SymbolType.ENUM,
            Scratch.Services.SymbolType.INTERFACE,
            Scratch.Services.SymbolType.CONSTANT
        };
    }

    construct {
        store.item_selected.connect ((selected) => {
            if (selected == null) {
                return;
            }

            doc.goto (((Scratch.Services.CtagsSymbol) selected).line);
            store.selected = null;
        });
    }

    public override void parse_symbols () {
        refresh.begin ();
    }

    private async void refresh () {
        var state = lookup (doc);
        if (state == null || state.session == null || !state.opened || !state.session.can_symbols) {
            return;
        }

        var my_serial = ++serial;
        before_parse ();
        state.flush_changes ();
        var td = new Json.Object ();
        td.set_string_member ("uri", state.uri);
        var params = new Json.Object ();
        params.set_object_member ("textDocument", td);
        string? error;
        var result = yield state.session.client.request ("textDocument/documentSymbol", Text.node (params), 10, out error);
        if (my_serial != serial) {
            return;
        }

        var new_root = new Code.Widgets.SourceList.ExpandableItem (_("Symbols"));
        if (result != null && result.get_node_type () == Json.NodeType.ARRAY) {
            result.get_array ().foreach_element ((a, i, n) => add_symbol (new_root, n.get_object ()));
        }

        double adjustment_value = store.vadjustment.value;
        store.root.clear ();
        store.root.add (new_root);
        store.root.expand_all ();
        store.vadjustment.set_value (adjustment_value);
        root = new_root;
        after_parse ();
    }

    /** DocumentSymbol (with children) or SymbolInformation (flat, with `location`). */
    private void add_symbol (Code.Widgets.SourceList.ExpandableItem parent, Json.Object symbol) {
        Json.Object range;
        if (symbol.has_member ("selectionRange")) {
            range = symbol.get_object_member ("selectionRange");
        } else if (symbol.has_member ("location")) {
            range = symbol.get_object_member ("location").get_object_member ("range");
        } else {
            return;
        }

        var line = (int) range.get_object_member ("start").get_int_member ("line") + 1;
        var kind = symbol.has_member ("kind") ? (int) symbol.get_int_member ("kind") : 0;
        Scratch.Services.SymbolType type;
        string icon;
        kind_to_type (kind, out type, out icon);
        var item = new Scratch.Services.CtagsSymbol (doc, symbol.get_string_member ("name"), line, new ThemedIcon (icon), type);
        parent.add (item);
        if (symbol.has_member ("children")) {
            symbol.get_array_member ("children").foreach_element ((a, i, n) => add_symbol (item, n.get_object ()));
        }
    }

    private static void kind_to_type (int kind, out Scratch.Services.SymbolType type, out string icon) {
        switch (kind) {
            case 2: // Module
            case 3: // Namespace
            case 4: // Package
                type = Scratch.Services.SymbolType.NAMESPACE;
                icon = "lang-namespace";
                break;
            case 5: // Class
                type = Scratch.Services.SymbolType.CLASS;
                icon = "lang-class";
                break;
            case 6: // Method
            case 12: // Function
                type = Scratch.Services.SymbolType.METHOD;
                icon = "lang-method";
                break;
            case 7: // Property
            case 8: // Field
            case 13: // Variable
                type = Scratch.Services.SymbolType.PROPERTY;
                icon = "lang-property";
                break;
            case 9:
                type = Scratch.Services.SymbolType.CONSTRUCTOR;
                icon = "lang-constructor";
                break;
            case 10: // Enum
            case 22: // EnumMember
                type = Scratch.Services.SymbolType.ENUM;
                icon = "lang-enum";
                break;
            case 11:
                type = Scratch.Services.SymbolType.INTERFACE;
                icon = "lang-class";
                break;
            case 14: // Constant
                type = Scratch.Services.SymbolType.CONSTANT;
                icon = "lang-constant";
                break;
            case 23:
                type = Scratch.Services.SymbolType.STRUCT;
                icon = "lang-struct";
                break;
            default:
                type = Scratch.Services.SymbolType.OTHER;
                icon = "lang-property";
                break;
        }
    }
}
