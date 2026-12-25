/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** One completion entry reported by the language server. */
public class Scratch.Plugins.Lsp.Proposal : Object, GtkSource.CompletionProposal {
    public string label { get; construct; }
    public string text { get; construct; }
    public string? info { get; construct; }

    public Proposal (string label, string text, string? info) {
        Object (label: label, text: text, info: info);
    }

    public string? get_typed_text () {
        return label;
    }
}

/** Completion provider backed by a language server. */
public class Scratch.Plugins.Lsp.CompletionProvider : Object, GtkSource.CompletionProvider {
    public DocState state { get; construct; }
    private uint serial = 0;
    // Everything the server offered for the last request; refilter () narrows it down as the user types
    private Gee.ArrayList<Proposal> all_proposals = new Gee.ArrayList<Proposal> ();

    public CompletionProvider (DocState state) {
        Object (state: state);
    }

    public string? get_title () {
        return _("Language Server");
    }

    public int get_priority (GtkSource.CompletionContext context) {
        return 10;
    }

    public bool is_trigger (Gtk.TextIter iter, unichar ch) {
        return ch == '.';
    }

    public void activate (GtkSource.CompletionContext context, GtkSource.CompletionProposal proposal) {
        var item = proposal as Proposal;
        Gtk.TextIter begin, end;
        var has_bounds = context.get_bounds (out begin, out end);
        if (item == null || !has_bounds) {
            return;
        }

        var buffer = begin.get_buffer ();
        buffer.begin_user_action ();
        buffer.delete (ref begin, ref end);
        buffer.insert (ref begin, item.text, -1);
        buffer.end_user_action ();
    }

    public void display (
        GtkSource.CompletionContext context,
        GtkSource.CompletionProposal proposal,
        GtkSource.CompletionCell cell
    ) {
        var item = proposal as Proposal;
        if (item == null) {
            return;
        }

        switch (cell.column) {
            case GtkSource.CompletionColumn.TYPED_TEXT:
                cell.set_text (item.label);
                break;
            case GtkSource.CompletionColumn.COMMENT:
                cell.set_text (item.info != null ? item.info.split ("\n")[0] : null);
                break;
            default:
                cell.set_text (null);
                break;
        }
    }

    public void refilter (GtkSource.CompletionContext context, GLib.ListModel model) {
        var store = model as ListStore;
        if (store == null) {
            return;
        }

        var typed = context.get_word ().down ();
        var matching = new Object[0];
        foreach (var item in all_proposals) {
            if (typed == "" || item.label.down ().has_prefix (typed) || item.text.down ().has_prefix (typed)) {
                matching += item;
            }
        }

        store.splice (0, store.get_n_items (), matching);
    }

    public async ListModel populate_async (GtkSource.CompletionContext context, Cancellable? cancellable) throws Error {
        var store = new ListStore (typeof (Proposal));
        all_proposals.clear ();
        var my_serial = ++serial;
        Gtk.TextIter begin, iter;
        var has_bounds = context.get_bounds (out begin, out iter);
        if (state.session == null || !state.session.ready || !has_bounds) {
            return store;
        }

        var params = Text.text_document_position (state.uri, iter);
        var typed = state.word_before (iter);
        state.flush_changes ();
        string? error;
        var result = yield state.session.client.request ("textDocument/completion", Text.node (params), 5, out error);
        if (my_serial != serial || (cancellable != null && cancellable.is_cancelled ())) {
            return store;
        }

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

                    var item = new Proposal (label, insert, info);
                    all_proposals.add (item);
                    store.append (item);
                    count++;
                });
            }
        }

        return store;
    }
}

/** Everything the plugin tracks about one open document. */
public class Scratch.Plugins.Lsp.DocState : Object {
    public signal void diagnostics_changed ();
    public signal void saved ();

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
                                           "underline-rgba", Gdk.RGBA () { red = 0.8f, green = 0.1f, blue = 0.1f, alpha = 1.0f });
            warning_tag = buffer.create_tag ("lsp-warning", "underline", Pango.Underline.ERROR,
                                             "underline-rgba", Gdk.RGBA () { red = 0.85f, green = 0.6f, blue = 0.0f, alpha = 1.0f });
        } else {
            warning_tag = table.lookup ("lsp-warning");
        }

        provider = new CompletionProvider (this);
        doc.source_view.completion.add_provider (provider);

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
            saved ();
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
            doc.source_view.completion.remove_provider (provider);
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
    private Gee.HashMap<Scratch.Services.Document, Outline> outlines = new Gee.HashMap<Scratch.Services.Document, Outline> ();
    private Gee.HashSet<DocState> skip_format = new Gee.HashSet<DocState> ();

    public void activate () {
        plugins = (Scratch.Services.Interface) object;
        // Beside the module, wherever it was loaded from
        var path = Path.build_filename (plugin_info.get_data_dir (), "lsp-servers.json");
        registry = new Registry (path);
        plugins.hook_window.connect ((w) => {
            main_window = w;
        });
        plugins.hook_toolbar.connect (build_problems_button);
        plugins.hook_document.connect (on_document);
        Scratch.Services.Document.outline_factory = make_outline;
    }

    private Scratch.Services.SymbolOutline? make_outline (Scratch.Services.Document doc) {
        if (doc.file == null || registry == null || registry.for_language (doc.get_language_id (), doc.get_basename ()) == null) {
            return null;
        }

        var outline = new Outline (doc, (d) => states.has_key (d) ? states[d] : null);
        outlines[doc] = outline;
        outline.destroy.connect (() => outlines.unset (doc));
        return outline;
    }

    public void deactivate () {
        plugins.hook_document.disconnect (on_document);
        Scratch.Services.Document.outline_factory = null;
        if (problems_button != null) {
            var parent = problems_button.get_parent () as Gtk.Box;
            if (parent != null) {
                parent.remove (problems_button);
            }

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
        add_view_controllers (state);
        state.saved.connect (() => format_after_save.begin (state));
        state.buffer.insert_text.connect_after ((ref iter, text, len) => {
            on_inserted (state, iter, text);
        });

        session.ensure_ready.begin ((obj, res) => {
            if (session.ensure_ready.end (res) && states.has_key (doc)) {
                state.attach (session);
                session.client.edit_requested.connect ((edit) => apply_workspace_edit.begin (edit.get_object ()));
                if (outlines.has_key (doc)) {
                    outlines[doc].parse_symbols ();
                }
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
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3);
        box.append (new Gtk.Image.from_icon_name ("dialog-warning-symbolic"));
        box.append (problems_label);
        problems_button = new Gtk.MenuButton () {
            child = box,
            tooltip_text = _("Problems reported by the language server"),
            visible = false
        };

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

        var scrolled = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            min_content_width = 420,
            max_content_height = 300,
            propagate_natural_height = true,
            child = problems_list
        };
        var pop = new Gtk.Popover () {
            child = scrolled
        };
        problems_button.popover = pop;
        toolbar.format_bar.append (problems_button);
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
                margin_top = 3,
                margin_bottom = 3,
                margin_start = 3,
                margin_end = 3
            };
            child = label;
        }
    }

    private void refresh_problems () {
        if (problems_button == null || main_window == null) {
            return;
        }

        var doc = main_window.get_current_document ();
        DocState? state = doc != null && states.has_key (doc) ? states[doc] : null;
        problems_list.remove_all ();
        int errors = 0, warnings = 0;
        if (state != null) {
            state.count (out errors, out warnings);
            if (state.diagnostics != null) {
                state.diagnostics.foreach_element ((a, i, n) => {
                    problems_list.append (new ProblemRow (state, n.get_object ()));
                });
            }
        }

        if (errors + warnings == 0) {
            problems_button.visible = false;
            return;
        }

        problems_label.label = "%d · %d".printf (errors, warnings);
        problems_button.tooltip_text = ngettext ("%d error", "%d errors", errors).printf (errors) + ", " +
                                        ngettext ("%d warning", "%d warnings", warnings).printf (warnings);
        problems_button.visible = true;
    }

    private void on_diagnostics (string uri, Json.Array list) {
        foreach (var state in states.values) {
            if (state.uri == uri) {
                state.show_diagnostics (list);
            }
        }
    }

    private void add_view_controllers (DocState state) {
        var view = state.doc.source_view;

        // Capture phase so that these run before the text view's own handling of the same events
        var key_controller = new Gtk.EventControllerKey () {
            propagation_phase = Gtk.PropagationPhase.CAPTURE
        };
        key_controller.key_pressed.connect ((keyval, keycode, mods) => on_key (state, keyval, mods));
        view.add_controller (key_controller);

        var click_gesture = new Gtk.GestureClick () {
            button = Gdk.BUTTON_PRIMARY,
            propagation_phase = Gtk.PropagationPhase.CAPTURE
        };
        click_gesture.pressed.connect ((n_press, x, y) => {
            if (on_click (state, click_gesture.get_current_event_state (), x, y)) {
                click_gesture.set_state (Gtk.EventSequenceState.CLAIMED);
            }
        });
        view.add_controller (click_gesture);

        var motion_controller = new Gtk.EventControllerMotion ();
        motion_controller.motion.connect ((x, y) => on_motion (state, x, y));
        motion_controller.leave.connect (hide_popover);
        view.add_controller (motion_controller);
    }

    private bool on_key (DocState state, uint keyval, Gdk.ModifierType mods) {
        if (state.session == null || !state.session.ready) {
            return false;
        }

        if (keyval == Gdk.Key.Escape) {
            hide_popover ();
            return false;
        }

        var ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0;
        var alt = (mods & Gdk.ModifierType.ALT_MASK) != 0;
        if (keyval == Gdk.Key.F2 && state.session.can_rename) {
            start_rename (state);
            return true;
        }

        if (ctrl && keyval == Gdk.Key.period && state.session.can_code_action) {
            show_code_actions.begin (state);
            return true;
        }

        if (ctrl && alt && (keyval == Gdk.Key.f || keyval == Gdk.Key.F) && state.session.can_format) {
            format_document.begin (state);
            return true;
        }

        if (keyval == Gdk.Key.F12) {
            Gtk.TextIter iter;
            state.buffer.get_iter_at_mark (out iter, state.buffer.get_insert ());
            go_to_definition.begin (state, iter);
            return true;
        }

        return false;
    }

    private bool on_click (DocState state, Gdk.ModifierType mods, double x, double y) {
        if (state.session == null || !state.session.ready || (mods & Gdk.ModifierType.CONTROL_MASK) == 0) {
            return false;
        }

        var view = state.doc.source_view;
        int bx, by;
        view.window_to_buffer_coords (Gtk.TextWindowType.WIDGET, (int) x, (int) y, out bx, out by);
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

    private void on_motion (DocState state, double motion_x, double motion_y) {
        hide_popover ();
        if (hover_timeout != 0) {
            Source.remove (hover_timeout);
            hover_timeout = 0;
        }

        if (state.session == null || !state.session.ready) {
            return;
        }

        var x = (int) motion_x;
        var y = (int) motion_y;
        hover_timeout = Timeout.add (500, () => {
            hover_timeout = 0;
            show_hover.begin (state, x, y);
            return Source.REMOVE;
        });
    }

    private async void show_hover (DocState state, int x, int y) {
        var view = state.doc.source_view;
        int bx, by;
        view.window_to_buffer_coords (Gtk.TextWindowType.WIDGET, x, y, out bx, out by);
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

        show_popover (view, Gdk.Rectangle () { x = x, y = y, width = 1, height = 1 }, text.str);
    }

    private void show_popover (Gtk.Widget view, Gdk.Rectangle at, string text, bool markup = false) {
        hide_popover ();
        popover = new Gtk.Popover () {
            autohide = false,
            can_focus = false
        };
        popover.set_parent (view);
        var label = new Gtk.Label (null) {
            wrap = true,
            max_width_chars = 80,
            selectable = false,
            xalign = 0,
            margin_top = 6,
            margin_bottom = 6,
            margin_start = 6,
            margin_end = 6
        };
        if (markup) {
            label.set_markup (text);
        } else {
            label.label = text;
        }

        popover.child = label;
        popover.pointing_to = at;
        popover.popup ();
    }

    private Gdk.Rectangle cursor_rectangle (DocState state) {
        var view = state.doc.source_view;
        Gtk.TextIter iter;
        state.buffer.get_iter_at_mark (out iter, state.buffer.get_insert ());
        Gdk.Rectangle rect;
        view.get_iter_location (iter, out rect);
        int wx, wy;
        view.buffer_to_window_coords (Gtk.TextWindowType.WIDGET, rect.x, rect.y, out wx, out wy);
        return Gdk.Rectangle () { x = wx, y = wy, width = 1, height = rect.height };
    }

    // Signature help --------------------------------------------------------

    private void on_inserted (DocState state, Gtk.TextIter iter, string text) {
        if (state.session == null || !state.session.ready || text.length != 1) {
            return;
        }

        if (text == ")") {
            hide_popover ();
        } else if (state.session.signature_triggers.contains (text)) {
            show_signature.begin (state, iter);
        }
    }

    private async void show_signature (DocState state, Gtk.TextIter iter) {
        state.flush_changes ();
        string? error;
        var result = yield state.session.client.request (
            "textDocument/signatureHelp", Text.node (Text.text_document_position (state.uri, iter)), 3, out error
        );
        if (result == null || result.get_node_type () != Json.NodeType.OBJECT || !result.get_object ().has_member ("signatures")) {
            return;
        }

        var o = result.get_object ();
        var signatures = o.get_array_member ("signatures");
        if (signatures.get_length () == 0) {
            return;
        }

        int active = o.has_member ("activeSignature") && o.get_member ("activeSignature").get_node_type () == Json.NodeType.VALUE ?
            (int) o.get_int_member ("activeSignature") : 0;
        var signature = signatures.get_object_element (active.clamp (0, (int) signatures.get_length () - 1));
        var label = signature.get_string_member ("label");
        int param = signature.has_member ("activeParameter") ? (int) signature.get_int_member ("activeParameter") :
            (o.has_member ("activeParameter") && o.get_member ("activeParameter").get_node_type () == Json.NodeType.VALUE ?
                (int) o.get_int_member ("activeParameter") : -1);

        string markup = Markup.escape_text (label);
        if (param >= 0 && signature.has_member ("parameters") && param < (int) signature.get_array_member ("parameters").get_length ()) {
            var plabel = signature.get_array_member ("parameters").get_object_element (param).get_member ("label");
            string? highlighted = null;
            int from = -1;
            int to = -1;
            if (plabel.get_node_type () == Json.NodeType.ARRAY) {
                from = (int) plabel.get_array ().get_int_element (0);
                to = (int) plabel.get_array ().get_int_element (1);
            } else {
                highlighted = plabel.get_string ();
                from = label.index_of (highlighted);
                to = from + (highlighted?.length ?? 0);
            }

            if (from >= 0 && to > from && to <= label.length) {
                markup = "%s<b>%s</b>%s".printf (
                    Markup.escape_text (label.substring (0, from)),
                    Markup.escape_text (label.substring (from, to - from)),
                    Markup.escape_text (label.substring (to))
                );
            }
        }

        if (!state.doc.source_view.get_realized ()) {
            return;
        }

        show_popover (state.doc.source_view, cursor_rectangle (state), "<tt>%s</tt>".printf (markup), true);
    }

    // Workspace edits -------------------------------------------------------

    private async void apply_workspace_edit (Json.Object edit) {
        if (main_window == null) {
            return;
        }

        foreach (var entry in Edits.by_document (edit).entries) {
            Scratch.Services.Document? target = null;
            foreach (var state in states.values) {
                if (state.uri == entry.key) {
                    target = state.doc;
                    break;
                }
            }

            if (target == null) {
                var path = File.new_for_uri (entry.key).get_path ();
                if (path == null) {
                    continue;
                }

                yield main_window.document_view.open_document (path, true);
                target = main_window.get_current_document ();
            }

            if (target != null) {
                Edits.apply (target.source_view.buffer, entry.value);
            }
        }
    }

    // Rename ----------------------------------------------------------------

    private void start_rename (DocState state) {
        Gtk.TextIter iter, start, end;
        state.buffer.get_iter_at_mark (out iter, state.buffer.get_insert ());
        start = iter;
        end = iter;
        while (start.backward_char ()) {
            var c = start.get_char ();
            if (!(c.isalnum () || c == '_')) {
                start.forward_char ();
                break;
            }
        }

        while (!end.ends_line () && (end.get_char ().isalnum () || end.get_char () == '_')) {
            end.forward_char ();
        }

        var view = state.doc.source_view;
        hide_popover ();
        var entry = new Gtk.Entry () {
            text = start.get_text (end),
            margin_top = 6,
            margin_bottom = 6,
            margin_start = 6,
            margin_end = 6,
            width_chars = 28
        };
        var pop = new Gtk.Popover ();
        pop.set_parent (view);
        pop.pointing_to = cursor_rectangle (state);
        pop.child = entry;
        entry.activate.connect (() => {
            var name = entry.text;
            discard_popover (pop);
            if (name != "") {
                rename.begin (state, iter, name);
            }
        });
        pop.closed.connect (() => discard_popover (pop));
        pop.popup ();
        entry.grab_focus ();
    }

    private async void rename (DocState state, Gtk.TextIter iter, string new_name) {
        state.flush_changes ();
        var params = Text.text_document_position (state.uri, iter);
        params.set_string_member ("newName", new_name);
        string? error;
        var result = yield state.session.client.request ("textDocument/rename", Text.node (params), 30, out error);
        if (result == null || result.get_node_type () != Json.NodeType.OBJECT) {
            warning ("Rename failed: %s", error ?? "nothing to rename");
            return;
        }

        yield apply_workspace_edit (result.get_object ());
    }

    // Code actions ----------------------------------------------------------

    private async void show_code_actions (DocState state) {
        state.flush_changes ();
        Gtk.TextIter start, end;
        if (!state.buffer.get_selection_bounds (out start, out end)) {
            state.buffer.get_iter_at_mark (out start, state.buffer.get_insert ());
            end = start;
        }

        var range = new Json.Object ();
        range.set_member ("start", Text.position (start));
        range.set_member ("end", Text.position (end));
        var diagnostics = new Json.Array ();
        if (state.diagnostics != null) {
            state.diagnostics.foreach_element ((a, i, n) => {
                var d_start = n.get_object ().get_object_member ("range").get_object_member ("start").get_int_member ("line");
                if (d_start == start.get_line ()) {
                    diagnostics.add_object_element (n.get_object ());
                }
            });
        }

        var context = new Json.Object ();
        context.set_array_member ("diagnostics", diagnostics);
        var td = new Json.Object ();
        td.set_string_member ("uri", state.uri);
        var params = new Json.Object ();
        params.set_object_member ("textDocument", td);
        params.set_object_member ("range", range);
        params.set_object_member ("context", context);
        string? error;
        var result = yield state.session.client.request ("textDocument/codeAction", Text.node (params), 10, out error);
        if (result == null || result.get_node_type () != Json.NodeType.ARRAY || result.get_array ().get_length () == 0) {
            show_popover (state.doc.source_view, cursor_rectangle (state), _("No code actions available"));
            return;
        }

        hide_popover ();
        var list = new Gtk.ListBox ();
        result.get_array ().foreach_element ((a, i, n) => {
            var action = n.get_object ();
            var row = new Gtk.ListBoxRow ();
            row.child = new Gtk.Label (action.get_string_member ("title")) {
                xalign = 0,
                margin_top = 6,
                margin_bottom = 6,
                margin_start = 6,
                margin_end = 6
            };
            row.set_data<Json.Object> ("action", action);
            list.append (row);
        });
        var pop = new Gtk.Popover ();
        pop.set_parent (state.doc.source_view);
        pop.pointing_to = cursor_rectangle (state);
        pop.child = list;
        list.row_activated.connect ((row) => {
            var action = row.get_data<Json.Object> ("action");
            pop.popdown ();
            run_code_action.begin (state, action);
        });
        pop.closed.connect (() => discard_popover (pop));
        pop.popup ();
    }

    private async void run_code_action (DocState state, Json.Object action) {
        if (action.has_member ("edit")) {
            yield apply_workspace_edit (action.get_object_member ("edit"));
        }

        // `command` is either the action's command object or, for a bare Command, the action itself
        Json.Object? command = null;
        if (action.has_member ("command") && action.get_member ("command").get_node_type () == Json.NodeType.OBJECT) {
            command = action.get_object_member ("command");
        } else if (action.has_member ("command") && !action.has_member ("edit")) {
            command = action;
        }

        if (command != null) {
            var params = new Json.Object ();
            params.set_string_member ("command", command.get_string_member ("command"));
            if (command.has_member ("arguments")) {
                params.set_member ("arguments", command.get_member ("arguments").copy ());
            }

            string? error;
            yield state.session.client.request ("workspace/executeCommand", Text.node (params), 30, out error);
        }
    }

    // Formatting ------------------------------------------------------------

    /** Format the whole document. Returns whether the text changed. */
    private async bool format_document (DocState state) {
        state.flush_changes ();
        var view = state.doc.source_view;
        var options = new Json.Object ();
        options.set_int_member ("tabSize", view.tab_width);
        options.set_boolean_member ("insertSpaces", view.insert_spaces_instead_of_tabs);
        var td = new Json.Object ();
        td.set_string_member ("uri", state.uri);
        var params = new Json.Object ();
        params.set_object_member ("textDocument", td);
        params.set_object_member ("options", options);
        string? error;
        var result = yield state.session.client.request ("textDocument/formatting", Text.node (params), 15, out error);
        if (result == null || result.get_node_type () != Json.NodeType.ARRAY) {
            return false;
        }

        return Edits.apply (state.buffer, result.get_array ());
    }

    private async void format_after_save (DocState state) {
        if (!Scratch.settings.get_boolean ("lsp-format-on-save") || state.session == null || !state.session.can_format) {
            return;
        }

        // The save we trigger below must not format again
        if (skip_format.remove (state)) {
            return;
        }

        if (yield format_document (state)) {
            skip_format.add (state);
            state.doc.save_request ();
        }
    }

    private void hide_popover () {
        if (popover != null) {
            discard_popover (popover);
            popover = null;
        }
    }

    /** A popover must be unparented from the view it was attached to; do it once its signal handlers are done. */
    private static void discard_popover (Gtk.Popover pop) {
        pop.popdown ();
        Idle.add (() => {
            if (pop.get_parent () != null) {
                pop.unparent ();
            }

            return Source.REMOVE;
        });
    }
}

[ModuleInit]
public void peas_register_types (GLib.TypeModule module) {
    var objmodule = module as Peas.ObjectModule;
    objmodule.register_extension_type (typeof (Scratch.Services.ActivatablePlugin),
                                       typeof (Scratch.Plugins.Lsp.Plugin));
}
