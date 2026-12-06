/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** Completion provider backed by a language server. */
public class Scratch.Plugins.Lsp.CompletionProvider : Object, Gtk.SourceCompletionProvider {
    public DocState state { get; construct; }
    private Gtk.SourceCompletionContext? pending;
    private uint serial = 0;

    public CompletionProvider (DocState state) {
        Object (state: state);
    }

    public string get_name () {
        return _("Language Server");
    }

    public int get_priority () {
        return 10;
    }

    public Gtk.SourceCompletionActivation get_activation () {
        return INTERACTIVE | USER_REQUESTED;
    }

    public bool match (Gtk.SourceCompletionContext context) {
        return state.session != null && state.session.ready;
    }

    public void populate (Gtk.SourceCompletionContext context) {
        run.begin (context, ++serial);
    }

    private async void run (Gtk.SourceCompletionContext context, uint my_serial) {
        Gtk.TextIter iter;
        if (!context.get_iter (out iter)) {
            context.add_proposals (this, null, true);
            return;
        }

        var params = Text.text_document_position (state.uri, iter);
        var typed = state.word_before (iter);
        state.flush_changes ();
        string? error;
        var result = yield state.session.client.request ("textDocument/completion", Text.node (params), 5, out error);
        if (my_serial != serial) {
            return;
        }

        var proposals = new List<Gtk.SourceCompletionProposal> ();
        if (result != null) {
            Json.Array? items = null;
            if (result.get_node_type () == Json.NodeType.ARRAY) {
                items = result.get_array ();
            } else if (result.get_node_type () == Json.NodeType.OBJECT && result.get_object ().has_member ("items")) {
                items = result.get_object ().get_array_member ("items");
            }

            if (items != null) {
                int count = 0;
                items.foreach_element ((a, i, n) => {
                    if (count >= 200) {
                        return;
                    }

                    var o = n.get_object ();
                    var label = o.get_string_member ("label");
                    var insert = label;
                    if (o.has_member ("insertText") && o.get_member ("insertText").get_node_type () == Json.NodeType.VALUE) {
                        insert = o.get_string_member ("insertText");
                    } else if (o.has_member ("textEdit") && o.get_member ("textEdit").get_node_type () == Json.NodeType.OBJECT) {
                        var edit = o.get_object_member ("textEdit");
                        if (edit.has_member ("newText")) {
                            insert = edit.get_string_member ("newText");
                        }
                    }

                    // Snippet syntax is not supported (we do not advertise snippetSupport); strip any stray placeholders
                    if (typed != "" && !label.down ().has_prefix (typed.down ()) && !insert.down ().has_prefix (typed.down ())) {
                        return;
                    }

                    string? info = null;
                    if (o.has_member ("documentation")) {
                        info = Text.markup_text (o.get_member ("documentation"));
                    } else if (o.has_member ("detail")) {
                        info = o.get_string_member ("detail");
                    }

                    var item = new Gtk.SourceCompletionItem ();
                    item.label = label;
                    item.text = insert;
                    item.info = info;
                    proposals.prepend (item);
                    count++;
                });
            }
        }

        proposals.reverse ();
        context.add_proposals (this, proposals, true);
    }
}

/** Everything the plugin tracks about one open document. */
public class Scratch.Plugins.Lsp.DocState : Object {
    public signal void diagnostics_changed ();

    public Scratch.Services.Document doc { get; construct; }
    public Session? session = null;
    public string uri = "";
    public string language = "";
    public int version = 1;
    public bool opened = false;
    public Gtk.TextTag? error_tag = null;
    public Gtk.TextTag? warning_tag = null;
    public Json.Array? diagnostics = null;
    private uint change_timeout = 0;
    private bool dirty = false;
    private CompletionProvider? provider = null;

    public DocState (Scratch.Services.Document doc) {
        Object (doc: doc);
    }

    public Gtk.TextBuffer buffer {
        get { return doc.source_view.buffer; }
    }

    public string word_before (Gtk.TextIter iter) {
        var start = iter;
        while (start.backward_char ()) {
            var c = start.get_char ();
            if (!(c.isalnum () || c == '_')) {
                start.forward_char ();
                break;
            }
        }

        return start.get_text (iter);
    }

    public void attach (Session s) {
        session = s;
        uri = doc.file.get_uri ();
        buffer.changed.connect (on_changed);
        buffer.modified_changed.connect (on_modified_changed);

        var table = buffer.get_tag_table ();
        error_tag = table.lookup ("lsp-error");
        if (error_tag == null) {
            error_tag = buffer.create_tag ("lsp-error", "underline", Pango.Underline.ERROR,
                                           "underline-rgba", Gdk.RGBA () { red = 0.8, green = 0.1, blue = 0.1, alpha = 1.0 });
            warning_tag = buffer.create_tag ("lsp-warning", "underline", Pango.Underline.ERROR,
                                             "underline-rgba", Gdk.RGBA () { red = 0.85, green = 0.6, blue = 0.0, alpha = 1.0 });
        } else {
            warning_tag = table.lookup ("lsp-warning");
        }

        provider = new CompletionProvider (this);
        try {
            doc.source_view.completion.add_provider (provider);
        } catch (Error e) {
            warning ("Could not add LSP completion provider: %s", e.message);
        }

        send_open ();
    }

    public void send_open () {
        if (opened || session == null || !session.ready) {
            return;
        }

        var item = new Json.Object ();
        item.set_string_member ("uri", uri);
        item.set_string_member ("languageId", language);
        item.set_int_member ("version", version);
        item.set_string_member ("text", doc.get_text ());
        var params = new Json.Object ();
        params.set_object_member ("textDocument", item);
        session.client.notify_server ("textDocument/didOpen", Text.node (params));
        opened = true;
        session.open_documents++;
    }

    private void on_modified_changed () {
        // Saving (and reloading) clears the modified flag: tell the server so servers that check on save run
        if (!buffer.get_modified ()) {
            send_save ();
        }
    }

    private void on_changed () {
        dirty = true;
        if (change_timeout != 0) {
            Source.remove (change_timeout);
        }

        change_timeout = Timeout.add (150, () => {
            change_timeout = 0;
            flush_changes ();
            return Source.REMOVE;
        });
    }

    /** Send pending edits now (full-document sync). */
    public void flush_changes () {
        if (!dirty || !opened) {
            return;
        }

        dirty = false;
        if (change_timeout != 0) {
            Source.remove (change_timeout);
            change_timeout = 0;
        }

        version++;
        var td = new Json.Object ();
        td.set_string_member ("uri", uri);
        td.set_int_member ("version", version);
        var change = new Json.Object ();
        change.set_string_member ("text", doc.get_text ());
        var changes = new Json.Array ();
        changes.add_object_element (change);
        var params = new Json.Object ();
        params.set_object_member ("textDocument", td);
        params.set_array_member ("contentChanges", changes);
        session.client.notify_server ("textDocument/didChange", Text.node (params));
    }

    public void send_save () {
        if (!opened) {
            return;
        }

        flush_changes ();
        var td = new Json.Object ();
        td.set_string_member ("uri", uri);
        var params = new Json.Object ();
        params.set_object_member ("textDocument", td);
        params.set_string_member ("text", doc.get_text ());
        session.client.notify_server ("textDocument/didSave", Text.node (params));
    }

    public void close () {
        if (change_timeout != 0) {
            Source.remove (change_timeout);
            change_timeout = 0;
        }

        if (session != null && opened) {
            var td = new Json.Object ();
            td.set_string_member ("uri", uri);
            var params = new Json.Object ();
            params.set_object_member ("textDocument", td);
            session.client.notify_server ("textDocument/didClose", Text.node (params));
            opened = false;
            session.open_documents--;
        }

        buffer.changed.disconnect (on_changed);
        buffer.modified_changed.disconnect (on_modified_changed);
        if (provider != null) {
            try {
                doc.source_view.completion.remove_provider (provider);
            } catch (Error e) {
                debug (e.message);
            }

            provider = null;
        }
    }

    public void show_diagnostics (Json.Array list) {
        diagnostics = list;
        Gtk.TextIter start, end;
        buffer.get_bounds (out start, out end);
        buffer.remove_tag (error_tag, start, end);
        buffer.remove_tag (warning_tag, start, end);
        list.foreach_element ((a, i, n) => {
            var d = n.get_object ();
            var range = d.get_object_member ("range");
            var s = range.get_object_member ("start");
            var e = range.get_object_member ("end");
            var from = Text.iter_at (buffer, (int) s.get_int_member ("line"), (int) s.get_int_member ("character"));
            var to = Text.iter_at (buffer, (int) e.get_int_member ("line"), (int) e.get_int_member ("character"));
            if (from.equal (to)) {
                to.forward_char ();
            }

            var severity = d.has_member ("severity") ? d.get_int_member ("severity") : 1;
            buffer.apply_tag (severity == 1 ? error_tag : warning_tag, from, to);
        });

        diagnostics_changed ();
    }

    public void count (out int errors, out int warnings) {
        int e = 0;
        int w = 0;
        if (diagnostics != null) {
            diagnostics.foreach_element ((a, i, n) => {
                var severity = n.get_object ().has_member ("severity") ? n.get_object ().get_int_member ("severity") : 1;
                if (severity == 1) {
                    e++;
                } else {
                    w++;
                }
            });
        }

        errors = e;
        warnings = w;
    }

    public void jump_to (Json.Object diagnostic) {
        var start = diagnostic.get_object_member ("range").get_object_member ("start");
        var at = Text.iter_at (buffer, (int) start.get_int_member ("line"), (int) start.get_int_member ("character"));
        buffer.place_cursor (at);
        doc.source_view.scroll_to_iter (at, 0.1, true, 0.0, 0.3);
        doc.source_view.grab_focus ();
    }

    /** Messages of the diagnostics covering `iter`. */
    public string diagnostics_at (Gtk.TextIter iter) {
        var sb = new StringBuilder ();
        if (diagnostics == null) {
            return "";
        }

        var line = iter.get_line ();
        var col = Text.utf16_column (iter);
        diagnostics.foreach_element ((a, i, n) => {
            var d = n.get_object ();
            var range = d.get_object_member ("range");
            var s = range.get_object_member ("start");
            var e = range.get_object_member ("end");
            var before_end = line < e.get_int_member ("line") || (line == e.get_int_member ("line") && col <= e.get_int_member ("character"));
            var after_start = line > s.get_int_member ("line") || (line == s.get_int_member ("line") && col >= s.get_int_member ("character"));
            if (before_end && after_start) {
                if (sb.len > 0) {
                    sb.append ("\n");
                }

                sb.append (d.get_string_member ("message"));
            }
        });

        return sb.str;
    }
}

public class Scratch.Plugins.Lsp.Plugin : Peas.ExtensionBase, Scratch.Services.ActivatablePlugin {
    public Object object { owned get; set construct; }

    private Scratch.Services.Interface plugins;
    private Scratch.MainWindow? main_window = null;
    private Registry? registry = null;
    private Gee.HashMap<Scratch.Services.Document, DocState> states = new Gee.HashMap<Scratch.Services.Document, DocState> ();
    private Gee.HashMap<string, Session> sessions = new Gee.HashMap<string, Session> ();
    private Gtk.Popover? popover = null;
    private Gtk.MenuButton? problems_button = null;
    private Gtk.Label? problems_label = null;
    private Gtk.ListBox? problems_list = null;
    private uint hover_timeout = 0;

    public void activate () {
        plugins = (Scratch.Services.Interface) object;
        var path = Path.build_filename (Constants.PLUGINDIR, "lsp", "lsp-servers.json");
        registry = new Registry (path);
        plugins.hook_window.connect ((w) => {
            main_window = w;
        });
        plugins.hook_toolbar.connect (build_problems_button);
        plugins.hook_document.connect (on_document);
    }

    public void deactivate () {
        plugins.hook_document.disconnect (on_document);
        if (problems_button != null) {
            problems_button.destroy ();
            problems_button = null;
        }

        foreach (var state in states.values) {
            state.close ();
        }

        states.clear ();
        foreach (var session in sessions.values) {
            session.shutdown.begin ();
        }

        sessions.clear ();
    }

    public void update_state () {
    }

    private string project_root (Scratch.Services.Document doc) {
        var path = doc.project_path;
        if (path != "") {
            return path;
        }

        string[] markers = { ".git", "Cargo.toml", "go.mod", "pyproject.toml", "package.json", "pom.xml",
                             "build.gradle", "build.gradle.kts", "Gemfile", "global.json", "meson.build", "mise.toml" };
        var dir = doc.file.get_parent ();
        var probe = dir;
        while (probe != null) {
            foreach (var marker in markers) {
                if (probe.get_child (marker).query_exists ()) {
                    return probe.get_path ();
                }
            }

            probe = probe.get_parent ();
        }

        return dir != null ? dir.get_path () : Environment.get_home_dir ();
    }

    private void on_document (Scratch.Services.Document doc) {
        refresh_problems ();
        if (states.has_key (doc) || doc.file == null || registry == null) {
            return;
        }

        var spec = registry.for_language (doc.get_language_id (), doc.get_basename ());
        if (spec == null) {
            return;
        }

        var state = new DocState (doc);
        state.diagnostics_changed.connect (refresh_problems);
        state.language = Registry.lsp_language (spec, doc.get_language_id (), doc.get_basename ());
        states[doc] = state;

        var root = project_root (doc);
        var key = "%s|%s".printf (spec.id, root);
        Session session;
        if (sessions.has_key (key)) {
            session = sessions[key];
            if (session.shutdown_timeout != 0) {
                Source.remove (session.shutdown_timeout);
                session.shutdown_timeout = 0;
            }
        } else {
            session = new Session (spec, root);
            sessions[key] = session;
            session.diagnostics.connect (on_diagnostics);
            session.ended.connect (() => {
                sessions.unset (key);
            });
        }

        doc.doc_closed.connect (() => on_closed (doc, key));
        doc.source_view.key_press_event.connect ((e) => on_key (state, e));
        doc.source_view.button_press_event.connect ((e) => on_click (state, e));
        doc.source_view.motion_notify_event.connect ((e) => on_motion (state, e));
        doc.source_view.leave_notify_event.connect (() => {
            hide_popover ();
            return false;
        });

        session.ensure_ready.begin ((obj, res) => {
            if (session.ensure_ready.end (res) && states.has_key (doc)) {
                state.attach (session);
            }
        });
    }

    private void on_closed (Scratch.Services.Document doc, string key) {
        DocState? state;
        if (!states.unset (doc, out state)) {
            return;
        }

        state.close ();
        refresh_problems ();
        var session = state.session;
        if (session != null && session.open_documents <= 0 && session.shutdown_timeout == 0) {
            // Keep the server around briefly: switching between files should not restart it
            session.shutdown_timeout = Timeout.add_seconds (60, () => {
                session.shutdown_timeout = 0;
                if (session.open_documents <= 0) {
                    sessions.unset (key);
                    session.shutdown.begin ();
                }

                return Source.REMOVE;
            });
        }
    }

    private void build_problems_button (Scratch.HeaderBar toolbar) {
        problems_label = new Gtk.Label ("");
        problems_button = new Gtk.MenuButton () {
            image = new Gtk.Image.from_icon_name ("dialog-warning-symbolic", Gtk.IconSize.MENU),
            tooltip_text = _("Problems reported by the language server"),
            no_show_all = true
        };
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3);
        box.add (new Gtk.Image.from_icon_name ("dialog-warning-symbolic", Gtk.IconSize.MENU));
        box.add (problems_label);
        problems_button.remove (problems_button.get_child ());
        problems_button.add (box);

        problems_list = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE
        };
        problems_list.row_activated.connect ((row) => {
            var item = row as ProblemRow;
            if (item != null) {
                item.state.jump_to (item.diagnostic);
                problems_button.popover.popdown ();
            }
        });

        var scrolled = new Gtk.ScrolledWindow (null, null) {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            min_content_width = 420,
            max_content_height = 300,
            propagate_natural_height = true
        };
        scrolled.add (problems_list);
        scrolled.show_all ();
        var pop = new Gtk.Popover (problems_button);
        pop.add (scrolled);
        problems_button.popover = pop;
        toolbar.format_bar.add (problems_button);
        refresh_problems ();
    }

    private class ProblemRow : Gtk.ListBoxRow {
        public DocState state;
        public Json.Object diagnostic;

        public ProblemRow (DocState state, Json.Object diagnostic) {
            this.state = state;
            this.diagnostic = diagnostic;
            var start = diagnostic.get_object_member ("range").get_object_member ("start");
            var severity = diagnostic.has_member ("severity") ? diagnostic.get_int_member ("severity") : 1;
            var label = new Gtk.Label ("%s  %d:%d  %s".printf (
                severity == 1 ? "●" : "▲",
                (int) start.get_int_member ("line") + 1,
                (int) start.get_int_member ("character") + 1,
                diagnostic.get_string_member ("message").split ("\n")[0]
            )) {
                xalign = 0,
                ellipsize = Pango.EllipsizeMode.END,
                margin = 3
            };
            add (label);
            show_all ();
        }
    }

    private void refresh_problems () {
        if (problems_button == null || main_window == null) {
            return;
        }

        var doc = main_window.get_current_document ();
        DocState? state = doc != null && states.has_key (doc) ? states[doc] : null;
        problems_list.foreach ((c) => c.destroy ());
        int errors = 0, warnings = 0;
        if (state != null) {
            state.count (out errors, out warnings);
            if (state.diagnostics != null) {
                state.diagnostics.foreach_element ((a, i, n) => {
                    problems_list.add (new ProblemRow (state, n.get_object ()));
                });
            }
        }

        if (errors + warnings == 0) {
            problems_button.hide ();
            return;
        }

        problems_label.label = "%d · %d".printf (errors, warnings);
        problems_button.tooltip_text = ngettext ("%d error", "%d errors", errors).printf (errors) + ", " +
                                        ngettext ("%d warning", "%d warnings", warnings).printf (warnings);
        problems_button.show_all ();
    }

    private void on_diagnostics (string uri, Json.Array list) {
        foreach (var state in states.values) {
            if (state.uri == uri) {
                state.show_diagnostics (list);
            }
        }
    }

    private bool on_key (DocState state, Gdk.EventKey event) {
        if (state.session == null || !state.session.ready) {
            return false;
        }

        if (event.keyval == Gdk.Key.F12) {
            var view = state.doc.source_view;
            Gtk.TextIter iter;
            state.buffer.get_iter_at_mark (out iter, state.buffer.get_insert ());
            go_to_definition.begin (state, iter);
            return true;
        }

        return false;
    }

    private bool on_click (DocState state, Gdk.EventButton event) {
        if (state.session == null || !state.session.ready || event.button != 1 ||
            (event.state & Gdk.ModifierType.CONTROL_MASK) == 0) {
            return false;
        }

        var view = state.doc.source_view;
        int bx, by;
        view.window_to_buffer_coords (Gtk.TextWindowType.TEXT, (int) event.x, (int) event.y, out bx, out by);
        Gtk.TextIter iter;
        view.get_iter_at_location (out iter, bx, by);
        go_to_definition.begin (state, iter);
        return true;
    }

    private async void go_to_definition (DocState state, Gtk.TextIter iter) {
        state.flush_changes ();
        string? error;
        var result = yield state.session.client.request (
            "textDocument/definition", Text.node (Text.text_document_position (state.uri, iter)), 10, out error
        );
        if (result == null || main_window == null) {
            return;
        }

        Json.Object? location = null;
        if (result.get_node_type () == Json.NodeType.ARRAY && result.get_array ().get_length () > 0) {
            location = result.get_array ().get_object_element (0);
        } else if (result.get_node_type () == Json.NodeType.OBJECT) {
            location = result.get_object ();
        }

        if (location == null) {
            return;
        }

        // LocationLink uses targetUri/targetSelectionRange
        var target_uri = location.has_member ("uri") ? location.get_string_member ("uri") : location.get_string_member ("targetUri");
        var range = location.has_member ("range") ? location.get_object_member ("range") : location.get_object_member ("targetSelectionRange");
        var line = (int) range.get_object_member ("start").get_int_member ("line");
        var column = (int) range.get_object_member ("start").get_int_member ("character");
        var path = File.new_for_uri (target_uri).get_path ();
        if (path == null) {
            return;
        }

        yield main_window.document_view.open_document (path, true);
        var target = main_window.get_current_document ();
        if (target != null) {
            Gtk.TextIter at = Text.iter_at (target.source_view.buffer, line, column);
            target.source_view.buffer.place_cursor (at);
            target.source_view.scroll_to_iter (at, 0.1, true, 0.0, 0.3);
        }
    }

    private bool on_motion (DocState state, Gdk.EventMotion event) {
        hide_popover ();
        if (hover_timeout != 0) {
            Source.remove (hover_timeout);
            hover_timeout = 0;
        }

        if (state.session == null || !state.session.ready) {
            return false;
        }

        var x = (int) event.x;
        var y = (int) event.y;
        hover_timeout = Timeout.add (500, () => {
            hover_timeout = 0;
            show_hover.begin (state, x, y);
            return Source.REMOVE;
        });

        return false;
    }

    private async void show_hover (DocState state, int x, int y) {
        var view = state.doc.source_view;
        int bx, by;
        view.window_to_buffer_coords (Gtk.TextWindowType.TEXT, x, y, out bx, out by);
        Gtk.TextIter iter;
        if (!view.get_iter_at_location (out iter, bx, by)) {
            return;
        }

        state.flush_changes ();
        var text = new StringBuilder (state.diagnostics_at (iter));
        string? error;
        var result = yield state.session.client.request (
            "textDocument/hover", Text.node (Text.text_document_position (state.uri, iter)), 3, out error
        );
        if (result != null && result.get_node_type () == Json.NodeType.OBJECT && result.get_object ().has_member ("contents")) {
            var info = Text.markup_text (result.get_object ().get_member ("contents"));
            if (info != "") {
                if (text.len > 0) {
                    text.append ("\n\n");
                }

                text.append (info);
            }
        }

        if (text.len == 0 || !view.get_realized ()) {
            return;
        }

        hide_popover ();
        popover = new Gtk.Popover (view);
        popover.modal = false;
        popover.can_focus = false;
        var label = new Gtk.Label (text.str) {
            wrap = true,
            max_width_chars = 80,
            selectable = false,
            xalign = 0,
            margin = 6
        };
        popover.add (label);
        popover.pointing_to = Gdk.Rectangle () { x = x, y = y, width = 1, height = 1 };
        popover.show_all ();
    }

    private void hide_popover () {
        if (popover != null) {
            popover.destroy ();
            popover = null;
        }
    }
}

[ModuleInit]
public void peas_register_types (GLib.TypeModule module) {
    var objmodule = module as Peas.ObjectModule;
    objmodule.register_extension_type (typeof (Scratch.Services.ActivatablePlugin),
                                       typeof (Scratch.Plugins.Lsp.Plugin));
}
