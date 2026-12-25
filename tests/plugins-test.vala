// The bundled plugins, loaded from the build tree into a real window through libpeas, as the program loads them

private const string[] MODULES = {
    "brackets-completion", "detect-indent", "editorconfig", "fuzzy-search", "highlight-word-selection", "lsp",
    "markdown-actions", "libpastebin", "preserve-indent", "spell", "tasks", "vim-emulation", "word-completion"
};

/** Only these plugins are on; turning one on runs the window's plugin hooks again, as in the preferences. */
private void enable (string[] modules) {
    var engine = Peas.Engine.get_default ();
    string[] none = {};
    Scratch.settings.set_strv ("plugins-enabled", none);
    Scratch.settings.set_strv ("plugins-enabled", modules);
    foreach (unowned var module in modules) {
        var info = engine.get_plugin_info (module);
        assert_nonnull (info);
        assert_true (info.is_loaded ());
    }

    settle ();
}

private void disable_all () {
    close_all ();
    string[] none = {};
    Scratch.settings.set_strv ("plugins-enabled", none);
    settle ();
}

/** Plugins look at which view has the keyboard. */
private void focus (Scratch.Services.Document doc) {
    doc.source_view.grab_focus ();
    wait_for (() => doc.source_view.has_focus, "the editor to take the keyboard");
}

private string text_of (Scratch.Services.Document doc) {
    return doc.source_view.buffer.text;
}

private void cursor_at (Scratch.Services.Document doc, out int line, out int column) {
    Gtk.TextIter iter;
    doc.source_view.buffer.get_iter_at_mark (out iter, doc.source_view.buffer.get_insert ());
    line = iter.get_line ();
    column = iter.get_line_offset ();
}

private void select_range (Scratch.Services.Document doc, int from, int to) {
    Gtk.TextIter start, end;
    doc.source_view.buffer.get_iter_at_offset (out start, from);
    doc.source_view.buffer.get_iter_at_offset (out end, to);
    doc.source_view.buffer.select_range (start, end);
}

private void detects_indentation_from_the_file () {
    enable ({ "detect-indent" });
    Scratch.settings.set_boolean ("spaces-instead-of-tabs", true);
    // The window's first tab, which the plugin must see once its text has been read
    var tabs = open_doc (make_file ("indent/tabs.py", "def a():\n\tb = 1\n\tc = 2\n\td = 3\n"));
    assert_false (tabs.source_view.insert_spaces_instead_of_tabs);
    var spaces = open_doc (make_file ("indent/spaces.py", "def a():\n    b = 1\n    c = 2\n    d = 3\n"));
    assert_true (spaces.source_view.insert_spaces_instead_of_tabs);
}

private void editorconfig_sets_the_indentation () {
    enable ({ "editorconfig" });
    make_file ("ec/.editorconfig", "root = true\n[*]\nindent_style = tab\nindent_size = 8\nend_of_line = lf\n" +
               "charset = utf-8\ntrim_trailing_whitespace = true\ninsert_final_newline = true\nmax_line_length = 72\n");
    var doc = open_doc (make_file ("ec/a.py", "x = 1\n"));
    wait_for (() => doc.source_view.right_margin_position == 72, "the line length");
    assert_cmpuint (doc.source_view.tab_width, EQ, 8);
    assert_false (doc.source_view.insert_spaces_instead_of_tabs);
}

private void brackets_are_closed_and_removed_in_pairs () {
    enable ({ "brackets-completion" });
    var doc = open_doc (make_file ("brackets/a.py", ""));
    var buffer = doc.source_view.buffer;
    focus (doc);

    // The key reaches the plugin before the text view types it
    press_key (window, Gdk.Key.parenleft);
    buffer.insert_at_cursor ("(", -1);
    wait_for (() => text_of (doc) == "()", "the closing bracket");

    // Typing the closing one over it does not double it
    press_key (window, Gdk.Key.parenright);
    buffer.insert_at_cursor (")", -1);
    wait_for (() => text_of (doc) == "()", "the typed bracket to replace the added one");
    int line, column;
    cursor_at (doc, out line, out column);
    assert_cmpint (column, EQ, 2);

    // Backspace between a pair takes both
    place_cursor (doc, 0, 1);
    doc.source_view.backspace ();
    assert_cmpstr (text_of (doc), EQ, "");

    // A selection is wrapped
    set_text (doc, "word");
    select_range (doc, 0, 4);
    press_key (window, Gdk.Key.bracketleft);
    buffer.delete_selection (true, true);
    buffer.insert_at_cursor ("[", -1);
    wait_for (() => text_of (doc) == "[word]", "the selection to be wrapped");

    // An apostrophe after a letter stays alone
    set_text (doc, "don", 0, 3);
    press_key (window, Gdk.Key.quoteright);
    buffer.insert_at_cursor ("'", -1);
    settle ();
    assert_cmpstr (text_of (doc), EQ, "don'");

    // Return between braces opens an indented line
    doc.source_view.auto_indent = true;
    doc.source_view.insert_spaces_instead_of_tabs = true;
    doc.source_view.tab_width = 4;
    set_text (doc, "{\n}", 1, 0);
    press_key (window, Gdk.Key.Return);
    wait_for (() => text_of (doc) == "{\n    \n}", "the indented line");

    // Control shortcuts are not typing
    set_text (doc, "", 0, 0);
    press_key (window, Gdk.Key.parenleft, Gdk.ModifierType.CONTROL_MASK);
    buffer.insert_at_cursor ("(", -1);
    settle ();
    assert_cmpstr (text_of (doc), EQ, "(");
}

private void markdown_lists_continue_and_text_is_marked () {
    enable ({ "markdown-actions" });
    var doc = open_doc (make_file ("md/notes.md", ""));
    focus (doc);

    set_text (doc, "1. eggs\n2. milk", 0, 7);
    assert_true (press_key (window, Gdk.Key.Return));
    assert_cmpstr (text_of (doc), EQ, "1. eggs\n2. \n3. milk");

    set_text (doc, "- eggs", 0, 6);
    assert_true (press_key (window, Gdk.Key.Return));
    assert_cmpstr (text_of (doc), EQ, "- eggs\n- ");

    // Return on an empty item ends the list
    assert_true (press_key (window, Gdk.Key.Return));
    assert_cmpstr (text_of (doc), EQ, "- eggs\n");
    set_text (doc, "1. ", 0, 3);
    assert_true (press_key (window, Gdk.Key.Return));
    assert_cmpstr (text_of (doc), EQ, "");

    // Plain lines are left to the editor
    set_text (doc, "plain", 0, 5);
    assert_false (press_key (window, Gdk.Key.Return));

    var both = Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK;
    set_text (doc, "bold", 0, 0);
    select_range (doc, 0, 4);
    assert_true (press_key (window, Gdk.Key.B, both));
    assert_cmpstr (text_of (doc), EQ, "**bold**");
    set_text (doc, "", 0, 0);
    assert_true (press_key (window, Gdk.Key.I, both));
    assert_cmpstr (text_of (doc), EQ, "__");
    int line, column;
    cursor_at (doc, out line, out column);
    assert_cmpint (column, EQ, 1);

    set_text (doc, "site", 0, 0);
    select_range (doc, 0, 4);
    press_key (window, Gdk.Key.K, both);
    assert_cmpstr (text_of (doc), EQ, "[site]()");
    set_text (doc, "", 0, 0);
    press_key (window, Gdk.Key.K, both);
    assert_cmpstr (text_of (doc), EQ, "[]()");
    cursor_at (doc, out line, out column);
    assert_cmpint (column, EQ, 1);

    // Only in Markdown
    var other = open_doc (make_file ("md/code.py", "- x"));
    focus (other);
    place_cursor (other, 0, 3);
    assert_false (press_key (window, Gdk.Key.Return));
    assert_cmpstr (text_of (other), EQ, "- x");
}

private void vim_commands_move_and_edit () {
    enable ({ "vim-emulation" });
    var doc = open_doc (make_file ("vim/a.txt", ""));
    focus (doc);
    set_text (doc, "one two\nthree\n\nfour", 0, 0);
    int line, column;

    assert_true (press_key (window, Gdk.Key.l));
    cursor_at (doc, out line, out column);
    assert_cmpint (column, EQ, 1);
    press_key (window, Gdk.Key.h);
    press_key (window, Gdk.Key.j);
    cursor_at (doc, out line, out column);
    assert_cmpint (line, EQ, 1);
    press_key (window, Gdk.Key.k);
    press_key (window, Gdk.Key.dollar);
    cursor_at (doc, out line, out column);
    assert_cmpint (line, EQ, 0);
    assert_cmpint (column, EQ, 7);
    press_key (window, Gdk.Key.@0);
    cursor_at (doc, out line, out column);
    assert_cmpint (column, EQ, 0);
    press_key (window, Gdk.Key.w);
    cursor_at (doc, out line, out column);
    assert_cmpint (column, EQ, 3);
    press_key (window, Gdk.Key.b);
    cursor_at (doc, out line, out column);
    assert_cmpint (column, EQ, 0);
    press_key (window, Gdk.Key.e);
    cursor_at (doc, out line, out column);
    assert_cmpint (column, EQ, 3);
    press_key (window, Gdk.Key.L);
    cursor_at (doc, out line, out column);
    assert_cmpint (line, EQ, 3);
    press_key (window, Gdk.Key.H);
    cursor_at (doc, out line, out column);
    assert_cmpint (line, EQ, 0);

    // Counts, then g goes to that line
    foreach (var key in new uint[] { Gdk.Key.@1, Gdk.Key.@2, Gdk.Key.@3, Gdk.Key.@4, Gdk.Key.@5, Gdk.Key.@6,
                                     Gdk.Key.@7, Gdk.Key.@8, Gdk.Key.@9, Gdk.Key.@0, Gdk.Key.g }) {
        assert_true (press_key (window, key));
    }

    cursor_at (doc, out line, out column);
    assert_cmpint (line, EQ, 3);

    press_key (window, Gdk.Key.Down, Gdk.ModifierType.CONTROL_MASK);
    place_cursor (doc, 0, 0);
    press_key (window, Gdk.Key.Down, Gdk.ModifierType.CONTROL_MASK);
    cursor_at (doc, out line, out column);
    assert_cmpint (line, EQ, 2);
    press_key (window, Gdk.Key.Up, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK);
    assert_true (doc.source_view.buffer.has_selection);

    // o opens a line below and starts inserting: further keys are the editor's until Escape
    place_cursor (doc, 0, 0);
    assert_true (press_key (window, Gdk.Key.o));
    assert_true (text_of (doc).has_prefix ("one two\n\nthree"));
    assert_false (press_key (window, Gdk.Key.x));
    assert_false (press_key (window, Gdk.Key.i));
    press_key (window, Gdk.Key.Escape);
    // The dot repeats what was typed
    press_key (window, Gdk.Key.period);
    assert_true (text_of (doc).has_prefix ("one two\nx\nthree"));
    press_key (window, Gdk.Key.u);

    set_text (doc, "abc", 0, 1);
    press_key (window, Gdk.Key.O);
    assert_cmpstr (text_of (doc), EQ, "\nabc");
    press_key (window, Gdk.Key.Escape);
    foreach (var key in new uint[] { Gdk.Key.a, Gdk.Key.A, Gdk.Key.I, Gdk.Key.i }) {
        set_text (doc, "abc def", 0, 1);
        assert_true (press_key (window, key));
        assert_false (press_key (window, Gdk.Key.z));
        press_key (window, Gdk.Key.Escape);
    }

}

private void pasted_blocks_follow_the_indentation () {
    enable ({ "preserve-indent" });
    Scratch.settings.set_int ("indent-width", 4);
    var doc = open_doc (make_file ("paste/a.txt", ""));
    var view = doc.source_view;
    var buffer = view.buffer;
    view.auto_indent = true;
    view.insert_spaces_instead_of_tabs = true;
    focus (doc);

    // Copied from no indentation, pasted at four spaces: the following lines move right
    set_text (doc, "if x:\n    y\n    \nend", 0, 0);
    select_range (doc, 0, 11);
    view.copy_clipboard ();
    place_cursor (doc, 2, 4);
    view.paste_clipboard ();
    wait_for (() => text_of (doc).has_suffix ("    if x:\n        y\nend"), "the pasted block to be indented");
    Gtk.TextIter end;

    // Copied from deeper, pasted at none: they move left
    set_text (doc, "    a\n        b\n", 0, 4);
    Gtk.TextIter start;
    buffer.get_iter_at_offset (out start, 4);
    buffer.get_iter_at_line_offset (out end, 1, 9);
    buffer.select_range (start, end);
    view.copy_clipboard ();
    buffer.get_end_iter (out end);
    buffer.place_cursor (end);
    view.paste_clipboard ();
    wait_for (() => text_of (doc).has_suffix ("a\n    b"), "the pasted block to be outdented");

    // With tabs, the added indentation is tabs
    view.insert_spaces_instead_of_tabs = false;
    set_text (doc, "c\n\td\n\t\nend", 0, 0);
    select_range (doc, 0, 4);
    view.copy_clipboard ();
    place_cursor (doc, 2, 1);
    view.paste_clipboard ();
    wait_for (() => text_of (doc).has_suffix ("\tc\n\t\td\nend"), "tabs");
}

/** Search matches carry an anonymous tag of GtkSourceView's own; this file has no other tags. */
private bool marked (Scratch.Services.Document doc, int offset) {
    Gtk.TextIter at;
    doc.source_view.buffer.get_iter_at_offset (out at, offset);
    foreach (var tag in at.get_tags ()) {
        if (tag.name == null) {
            return true;
        }
    }

    return false;
}

private void selecting_a_word_highlights_it () {
    enable ({ "highlight-word-selection" });
    var doc = open_doc (make_file ("highlight/a.txt", "needle hay needle\n"));
    focus (doc);
    assert_false (marked (doc, 12));
    // Part of a word is extended to the whole word and searched for
    select_range (doc, 1, 4);
    wait_for (() => marked (doc, 11) && marked (doc, 16), "the other occurrence to be marked");
    assert_false (marked (doc, 8));

    select_range (doc, 7, 7);
    wait_for (() => !marked (doc, 12), "the mark to go");
}

// Only that each document's view is taken up: GtkSourceView's own word list offers nothing on the headless display
// the tests run on, with or without the plugin, so what is offered cannot be asserted here
private void word_completion_takes_up_the_view_in_use () {
    var first = open_doc (make_file ("words/a.txt", "incomparable\n"));
    first.source_view.completion.show_icons = false;
    enable ({ "word-completion" });
    assert_true (first.source_view.completion.show_icons);

    var second = open_doc (make_file ("words/b.txt", "text\n"));
    assert_true (second.source_view.completion.show_icons);
    first.source_view.completion.show_icons = false;
    window.document_view.current_document = first;
    settle ();
    assert_true (first.source_view.completion.show_icons);
}

private void spell_checking_follows_the_language () {
    enable ({ "spell" });
    var provider = Spelling.Provider.get_default ();
    if (provider.list_languages ().get_n_items () == 0) {
        open_doc (make_file ("spell/none.md", "wrods\n"));
        var dialog = wait_for_window (typeof (Granite.MessageDialog));
        ((Gtk.Dialog) dialog).response (Gtk.ResponseType.CLOSE);
        disable_all ();
        return;
    }

    var prose = open_doc (make_file ("spell/a.md", "wrods\n"));
    assert_nonnull (prose.source_view.extra_menu);
    assert_true (prose.source_view.extra_menu.get_n_items () > 0);
    var code = open_doc (make_file ("spell/a.py", "wrods = 1\n"));
    assert_nonnull (code.source_view.extra_menu);

    // The chosen dictionary is remembered
    var settings = new GLib.Settings ("io.elementary.code.plugins.spell");
    var language = ((Spelling.Language) provider.list_languages ().get_item (0)).code;
    settings.set_string ("language", language);
    settle ();
    disable_all ();
    assert_cmpstr (settings.get_string ("language"), EQ, language);
}

private void pastebin_offers_an_upload_dialog () {
    var toolbar = (Scratch.HeaderBar) find_widgets (window, typeof (Scratch.HeaderBar)).get (0);
    var menu = (GLib.Menu) toolbar.share_menu;
    var before = menu.get_n_items ();
    open_doc (make_file ("paste/bin.vala", "int x;\n"));
    enable ({ "libpastebin" });
    assert_cmpint (menu.get_n_items (), EQ, before + 1);

    window.activate_action_variant ("pastebin.action-show", null);
    var dialog = wait_for_window (typeof (Gtk.Dialog));
    var entries = find_widgets (dialog, typeof (Gtk.Entry));
    assert_cmpstr (((Gtk.Entry) entries[0]).text, EQ, "bin.vala");
    var combos = find_widgets (dialog, typeof (Gtk.ComboBoxText));
    assert_cmpstr (((Gtk.ComboBoxText) combos[0]).active_id, EQ, "vala");

    // Picking another format from the full list
    foreach (var widget in find_widgets (dialog, typeof (Gtk.Button))) {
        if (((Gtk.Button) widget).tooltip_text == "Choose different format") {
            ((Gtk.Button) widget).clicked ();
        }
    }

    Gtk.Window? formats = null;
    wait_for (() => {
        var toplevels = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < toplevels.get_n_items (); i++) {
            var toplevel = (Gtk.Window) toplevels.get_item (i);
            if (toplevel.visible && toplevel.title == "Available Formats") {
                formats = toplevel;
            }
        }

        return formats != null;
    }, "the list of formats");
    var list = (Gtk.ListBox) find_widgets (formats, typeof (Gtk.ListBox)).get (0);
    list.select_row (list.get_row_at_index (0));
    var chosen = ((Gtk.Label) list.get_row_at_index (0).get_child ()).label;
    find_button (formats, "Select Format").clicked ();
    assert_cmpstr (((Gtk.ComboBoxText) combos[0]).get_active_text (), EQ, chosen);

    // Closing keeps the choices for the next time
    ((Gtk.ComboBoxText) combos[1]).active_id = "1D";
    dialog.close ();
    assert_cmpstr (Scratch.service_settings.get_string ("expiry-time"), EQ, "1D");

    // Nothing is sent for an empty paste
    open_doc (make_file ("paste/empty.py", ""));
    window.activate_action_variant ("pastebin.action-show", null);
    dialog = wait_for_window (typeof (Gtk.Dialog));
    find_button (dialog, "Upload to Pastebin").clicked ();
    assert_nonnull (find_label (dialog, "No text to paste"));
    ((Gtk.Window) dialog).close ();

    disable_all ();
    assert_cmpint (menu.get_n_items (), EQ, before);
}

private Gtk.Popover? file_search_popover () {
    foreach (var widget in find_widgets (window.document_view, typeof (Gtk.Popover))) {
        if (widget.has_css_class ("fuzzy-popover")) {
            return (Gtk.Popover) widget;
        }
    }

    return null;
}

private Gtk.Popover search_files () {
    window.activate_action_variant ("fuzzysearch.action-show", null);
    wait_for (() => file_search_popover () != null, "the file search");
    return file_search_popover ();
}

private void project_files_are_found_by_fuzzy_name () {
    make_file ("fuzzy/src/FuzzyMatcher.vala", "class A {}\n");
    make_file ("fuzzy/src/other_thing.vala", "class B {}\n");
    make_file ("fuzzy/.gitignore", "*.log\n");
    make_file ("fuzzy/build.log", "x\n");
    make_file ("fuzzy2/notes.txt", "n\n");
    git (root + "/fuzzy", { "init", "-q" });
    git (root + "/fuzzy", { "add", "." });
    git (root + "/fuzzy", { "commit", "-q", "-m", "one" });
    window.open_folder (File.new_for_path (root + "/fuzzy"));
    wait_for (() => window.folder_manager_view.project_is_open (root + "/fuzzy"), "the project");

    enable ({ "fuzzy-search" });
    var menu = (GLib.Menu) window.sidebar.project_menu_model;
    var items = menu.get_n_items ();
    // The indexer reads the opened folders on its own thread
    settle (2500);

    var popover = search_files ();
    var entry = (Gtk.SearchEntry) find_widgets (popover, typeof (Gtk.SearchEntry)).get (0);
    var results = (Gtk.ListBox) find_widgets (popover, typeof (Gtk.ListBox)).get (0);
    entry.text = "fzmat";
    wait_for (() => results.get_row_at_index (0) != null, "a match");
    assert_nonnull (find_label (results.get_row_at_index (0), "FuzzyMatcher.vala"));

    // A directory in the term narrows to that directory; ignored files are not offered
    entry.text = "src/other";
    wait_for (() => find_label (results, "other_thing.vala") != null, "a match in a folder");
    entry.text = "build.log";
    wait_for (() => results.get_row_at_index (0) == null, "no ignored file");
    entry.text = "";
    wait_for (() => results.get_row_at_index (0) == null, "no results for nothing");

    // Enter opens the first result
    entry.text = "other_th";
    wait_for (() => results.get_row_at_index (0) != null, "a match to open");
    entry.activate ();
    wait_for (() => window.get_current_document () != null &&
                    window.get_current_document ().get_basename () == "other_thing.vala", "the file to open");
    settle (300);

    // New and deleted files are picked up, and a second project is named in the results
    make_file ("fuzzy/src/brand_new.vala", "class C {}\n");
    FileUtils.unlink (root + "/fuzzy/src/FuzzyMatcher.vala");
    window.open_folder (File.new_for_path (root + "/fuzzy2"));
    settle (5000);
    popover = search_files ();
    entry = (Gtk.SearchEntry) find_widgets (popover, typeof (Gtk.SearchEntry)).get (0);
    results = (Gtk.ListBox) find_widgets (popover, typeof (Gtk.ListBox)).get (0);
    entry.text = "brandnew";
    wait_for (() => find_label (results, "brand_new.vala") != null, "the new file");
    entry.text = "notes";
    wait_for (() => find_label (results, "fuzzy2 → notes.txt") != null, "the other project's file");
    results.row_activated (results.get_row_at_index (0));
    wait_for (() => window.get_current_document ().get_basename () == "notes.txt", "the picked file");

    disable_all ();
    assert_cmpint (menu.get_n_items (), EQ, items - 1);
}

private void tasks_of_the_project_are_listed_and_run () {
    var project = root + "/tasks";
    make_file ("tasks/Makefile", "build:\n\ttrue\nclean:\n\ttrue\n");
    make_file ("tasks/Cargo.toml", "[package]\nname = \"a\"\n");
    make_file ("tasks/go.mod", "module a\n");
    make_file ("tasks/build.gradle", "\n");
    make_file ("tasks/Rakefile", "\n");
    make_file ("tasks/Gemfile", "\n");
    make_file ("tasks/app.csproj", "<Project/>\n");
    make_file ("tasks/main.go", "package main\n");
    make_program ("cargo", "echo '{\"packages\":[{\"targets\":[{\"name\":\"tool\",\"kind\":[\"bin\"]}]}]}'\n");
    make_program ("go", "echo \"main %s\"\n".printf (project));
    make_program ("gradle", "echo 'assemble - Assembles it'\n");
    make_program ("bundle", "echo 'rake db:migrate  # Migrate'\n");
    make_program ("dotnet", "echo 'The following Tests are available:'; echo '    Suite.Works(1)'\n");

    enable ({ "tasks" });
    open_doc (project + "/main.go");

    Gtk.MenuButton? button = null;
    foreach (var widget in find_widgets (window, typeof (Gtk.MenuButton))) {
        if (((Gtk.MenuButton) widget).icon_name == "media-playback-start-symbolic") {
            button = (Gtk.MenuButton) widget;
        }
    }

    assert_nonnull (button);
    activate_action ("run-task");
    var popover = button.popover;
    wait_for (() => popover.visible, "the task list");
    foreach (var expected in new string[] { "make build", "cargo run --bin tool", "go run .", "gradle assemble",
                                            "bundle exec rake db:migrate", "FullyQualifiedName~Suite.Works" }) {
        wait_for (() => find_label (popover, expected) != null, expected);
    }

    var search = (Gtk.SearchEntry) find_widgets (popover, typeof (Gtk.SearchEntry)).get (0);
    var list = (Gtk.ListBox) find_widgets (popover, typeof (Gtk.ListBox)).get (0);
    search.text = "nothing like this";
    settle (300);
    assert_true (find_label (list, "make build").get_mapped () == false);
    search.text = "make clean";
    settle (300);
    assert_true (find_label (list, "make clean").get_mapped ());

    // Enter runs the first one shown, in the terminal pane
    var terminal = (Gtk.Widget) find_widgets (window, typeof (Code.Terminal)).get (0);
    terminal.visible = false;
    search.activate ();
    assert_true (terminal.visible);
    wait_for (() => !popover.visible, "the list to close");
    terminal.visible = false;

    disable_all ();
    assert_null (window.actions.lookup_action ("run-task"));
}

private Gtk.Popover? popover_with (Scratch.Services.Document doc, string text) {
    foreach (var widget in find_widgets (doc.source_view, typeof (Gtk.Popover))) {
        if (widget.visible && find_label (widget, text) != null) {
            return (Gtk.Popover) widget;
        }
    }

    return null;
}

private Gtk.Popover wait_for_popover (Scratch.Services.Document doc, string text) {
    wait_for (() => popover_with (doc, text) != null, "a popover saying " + text);
    return popover_with (doc, text);
}

private string lsp_log () {
    return file_text (root + "/lsp.log");
}

private void a_language_server_serves_the_editor () {
    enable ({ "lsp" });
    make_file ("lsp/meson.build", "");
    make_file ("lsp/other.py", "one\n    other\n");
    var doc = open_doc (make_file ("lsp/code.py", "foo = 1\nfoo + 2\nal\n"));
    var buffer = doc.source_view.buffer;

    // Diagnostics are underlined and counted in the toolbar
    wait_for (() => buffer.get_tag_table ().lookup ("lsp-error") != null, "the server to attach");
    Gtk.TextIter at;
    wait_for (() => {
        Gtk.TextIter first;
        buffer.get_iter_at_offset (out first, 1);
        return first.has_tag (buffer.get_tag_table ().lookup ("lsp-error"));
    }, "the error underline");
    buffer.get_iter_at_line_offset (out at, 1, 2);
    assert_true (at.has_tag (buffer.get_tag_table ().lookup ("lsp-warning")));
    assert_true (lsp_log ().contains ("textDocument/didOpen"));
    assert_true (lsp_log ().contains ("\"languageId\": \"python\""));

    Gtk.MenuButton? problems = null;
    foreach (var widget in find_widgets (window, typeof (Gtk.MenuButton))) {
        var candidate = (Gtk.MenuButton) widget;
        if (candidate.tooltip_text != null && candidate.tooltip_text.contains ("error")) {
            problems = candidate;
        }
    }

    assert_nonnull (problems);
    wait_for (() => problems.visible, "the problems button");
    assert_cmpstr (problems.tooltip_text, EQ, "1 error, 1 warning");
    var problem_list = (Gtk.ListBox) find_widgets (problems.popover, typeof (Gtk.ListBox)).get (0);
    assert_nonnull (find_label (problem_list, "2:3  second looks odd"));
    place_cursor (doc, 0, 0);
    problem_list.row_activated (problem_list.get_row_at_index (1));
    int line, column;
    cursor_at (doc, out line, out column);
    assert_cmpint (line, EQ, 1);
    assert_cmpint (column, EQ, 2);

    // Edits are sent, then saving says so
    buffer.get_end_iter (out at);
    buffer.insert (ref at, "# more", -1);
    wait_for (() => lsp_log ().contains ("textDocument/didChange"), "the change to be sent");
    activate_action (Scratch.MainWindow.ACTION_SAVE);
    wait_for (() => lsp_log ().contains ("textDocument/didSave"), "the save to be sent");

    // Signature help, with the active parameter in bold
    focus (doc);
    set_text (doc, "foo\nfoo\ngreet", 2, 5);
    buffer.insert_at_cursor ("(", -1);
    var help = wait_for_popover (doc, "<b>loud</b>");
    assert_nonnull (help);
    buffer.insert_at_cursor (")", -1);
    wait_for (() => popover_with (doc, "<b>loud</b>") == null, "the help to close");

    // Hover tells what is under the pointer, with the problem first
    var controllers = doc.source_view.observe_controllers ();
    Gdk.Rectangle where;
    buffer.get_iter_at_offset (out at, 1);
    doc.source_view.get_iter_location (at, out where);
    int x, y;
    doc.source_view.buffer_to_window_coords (Gtk.TextWindowType.WIDGET, where.x + 1, where.y + 1, out x, out y);
    for (uint i = 0; i < controllers.get_n_items (); i++) {
        var motion = controllers.get_item (i) as Gtk.EventControllerMotion;
        if (motion != null) {
            motion.motion (x, y);
        }
    }

    var hover = wait_for_popover (doc, "Says what it is");
    assert_nonnull (find_label (hover, "def hovered()"));
    press_key (doc.source_view, Gdk.Key.Escape);
    wait_for (() => popover_with (doc, "Says what it is") == null, "the hover to close");

    // Completion narrows to what was typed
    set_text (doc, "foo\nfoo\nal", 2, 2);
    doc.source_view.completion.show ();
    wait_for (() => find_label (doc.source_view, "alphabet") != null, "completions");
    assert_nonnull (find_label (doc.source_view, "alpine"));
    assert_null (find_label (doc.source_view, "zebra"));
    buffer.insert_at_cursor ("ph", -1);
    wait_for (() => {
        var other = find_label (doc.source_view, "alpine");
        return other == null || !other.get_mapped ();
    }, "the list to narrow");
    doc.source_view.completion.hide ();

    // Rename with F2
    set_text (doc, "foo\nfoo\n", 0, 1);
    assert_true (press_key (doc.source_view, Gdk.Key.F2));
    wait_for (() => find_widgets (doc.source_view, typeof (Gtk.Entry)).size > 0, "the rename entry");
    var entry = (Gtk.Entry) find_widgets (doc.source_view, typeof (Gtk.Entry)).get (0);
    assert_cmpstr (entry.text, EQ, "foo");
    entry.text = "bar";
    entry.activate ();
    wait_for (() => text_of (doc).has_prefix ("bar\nbar"), "the rename to be applied");

    // Code actions edit and run the server's command
    set_text (doc, "foo\nfoo\n\n", 0, 0);
    assert_true (press_key (doc.source_view, Gdk.Key.period, Gdk.ModifierType.CONTROL_MASK));
    var actions = wait_for_popover (doc, "Shout it");
    var action_list = (Gtk.ListBox) find_widgets (actions, typeof (Gtk.ListBox)).get (0);
    action_list.row_activated (action_list.get_row_at_index (0));
    wait_for (() => text_of (doc).has_prefix ("FOO"), "the action's edit");
    wait_for (() => lsp_log ().contains ("stub.after"), "the action's command");

    place_cursor (doc, 0, 0);
    press_key (doc.source_view, Gdk.Key.period, Gdk.ModifierType.CONTROL_MASK);
    actions = wait_for_popover (doc, "Just run");
    action_list = (Gtk.ListBox) find_widgets (actions, typeof (Gtk.ListBox)).get (0);
    action_list.row_activated (action_list.get_row_at_index (1));
    wait_for (() => lsp_log ().contains ("stub.run"), "the bare command");

    place_cursor (doc, 2, 0);
    press_key (doc.source_view, Gdk.Key.period, Gdk.ModifierType.CONTROL_MASK);
    wait_for_popover (doc, "No code actions available");

    // The outline lists the server's symbols
    doc.show_outline (true);
    Marble.SourceList? outline = null;
    wait_for (() => {
        foreach (var widget in find_widgets (doc, typeof (Marble.SourceList))) {
            outline = (Marble.SourceList) widget;
            return find_label (outline, "Kitchen") != null && find_label (outline, "cook") != null;
        }

        return false;
    }, "the outline");
    foreach (var name in new string[] { "stove", "pantry", "Colour", "Shape", "LIMIT", "Point", "odd", "flat" }) {
        assert_nonnull (find_label (outline, name));
    }

    assert_null (find_label (outline, "nowhere"));
    doc.show_outline (false);

    // F12 opens where it is defined
    place_cursor (doc, 0, 1);
    assert_true (press_key (doc.source_view, Gdk.Key.F12));
    wait_for (() => window.get_current_document ().get_basename () == "other.py", "the definition");
    var target = window.get_current_document ();
    wait_for (() => {
        int l, c;
        cursor_at (target, out l, out c);
        return l == 1 && c == 4;
    }, "the cursor on the definition");

    // Format on save and on demand
    Scratch.settings.set_boolean ("lsp-format-on-save", true);
    var messy = open_doc (make_file ("lsp/format.py", "x=1\n"));
    wait_for (() => messy.source_view.buffer.get_tag_table ().lookup ("lsp-error") != null, "the server");
    messy.source_view.buffer.set_modified (true);
    activate_action (Scratch.MainWindow.ACTION_SAVE);
    wait_for (() => file_text (messy.file.get_path ()).has_prefix ("# formatted\n"), "the formatted file");
    Scratch.settings.reset ("lsp-format-on-save");
    assert_true (press_key (messy.source_view, Gdk.Key.f, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK));
    wait_for (() => messy.source_view.buffer.text.has_prefix ("# formatted\n# formatted\n"), "formatting");

    // Closing a document tells the server
    messy.source_view.buffer.set_modified (false);
    window.close_document (messy);
    wait_for (() => lsp_log ().contains ("textDocument/didClose"), "the close to be sent");

    disable_all ();
    wait_for (() => lsp_log ().contains ("\"shutdown\""), "the server to be shut down");
    assert_false (problems.get_parent () != null);
}

/** Lays the built plugins out as they are installed, with a list of language servers that names the test's own. */
private void install_plugins (string build, string target) {
    foreach (unowned var module in MODULES) {
        var dir = module.replace ("lib", "");
        var source = Path.build_filename (build, dir == "fuzzy-search" ? "FuzzySearch" : dir);
        DirUtils.create_with_parents (Path.build_filename (target, module), 0755);
        try {
            File.new_for_path (Path.build_filename (source, dir + ".plugin")).copy (
                File.new_for_path (Path.build_filename (target, module, dir + ".plugin")), FileCopyFlags.NONE);
        } catch (Error e) {
            error ("%s", e.message);
        }

        var library = "lib%s.so".printf (dir);
        FileUtils.symlink (Path.build_filename (source, library), Path.build_filename (target, module, library));
    }

    try {
        FileUtils.set_contents (Path.build_filename (target, "lsp", "lsp-servers.json"),
            """{"servers":[{"id":"stub","languages":["python3"],"lsp_id":"python","command":"full-server.py","args":[],"tools":[]}]}""");
    } catch (Error e) {
        error ("%s", e.message);
    }
}

public int main (string[] args) {
    if (!prepare_home ()) {
        return 77;
    }

    Test.init (ref args);
    Environment.set_variable ("LSP_LOG", root + "/lsp.log", true);
    install_plugins (Environment.get_variable ("TEST_PLUGINS"), root + "/plugins");
    start_application ();
    Scratch.settings.set_int ("oculus-plugin-defaults", 1);
    Scratch.settings.set_boolean ("follow-system-style", false);
    string[] none = {};
    Scratch.settings.set_strv ("plugins-enabled", none);
    Peas.Engine.get_default ().add_search_path (root + "/plugins", null);
    open_window ();

    var suite = new TestSuite ("plugins");
    add_case (suite, "detect-indent", detects_indentation_from_the_file, disable_all);
    add_case (suite, "editorconfig", editorconfig_sets_the_indentation, disable_all);
    add_case (suite, "brackets", brackets_are_closed_and_removed_in_pairs, disable_all);
    add_case (suite, "markdown", markdown_lists_continue_and_text_is_marked, disable_all);
    add_case (suite, "vim", vim_commands_move_and_edit, disable_all);
    add_case (suite, "preserve-indent", pasted_blocks_follow_the_indentation, disable_all);
    add_case (suite, "highlight-word", selecting_a_word_highlights_it, disable_all);
    add_case (suite, "word-completion", word_completion_takes_up_the_view_in_use, disable_all);
    add_case (suite, "spell", spell_checking_follows_the_language, disable_all);
    add_case (suite, "pastebin", pastebin_offers_an_upload_dialog, disable_all);
    add_case (suite, "tasks", tasks_of_the_project_are_listed_and_run, disable_all);
    add_case (suite, "lsp", a_language_server_serves_the_editor, disable_all);
    add_case (suite, "fuzzy-search", project_files_are_found_by_fuzzy_name, disable_all);
    TestSuite.get_root ().add_suite ((owned) suite);

    var result = Test.run ();
    window.destroy ();
    stop_bus ();
    return result;
}
