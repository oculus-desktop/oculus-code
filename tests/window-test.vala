// The editor window driven for real: documents, editing actions, search, the project sidebar and git status

private Scratch.Application app;
private Scratch.MainWindow window;
private string root;

private delegate bool Condition ();

private static void wait_for (Condition condition, string what) {
    var deadline = get_monotonic_time () + 10 * TimeSpan.SECOND;
    while (!condition ()) {
        if (get_monotonic_time () > deadline) {
            error ("Timed out waiting for %s", what);
        }

        MainContext.default ().iteration (false);
    }
}

private static void settle (int msec = 100) {
    var done = false;
    Timeout.add (msec, () => {
        done = true;
        return Source.REMOVE;
    });
    wait_for (() => done, "the main loop");
}

private static string make_file (string name, string contents) {
    var path = Path.build_filename (root, name);
    try {
        DirUtils.create_with_parents (Path.get_dirname (path), 0755);
        FileUtils.set_contents (path, contents);
    } catch (Error e) {
        error ("%s", e.message);
    }

    return path;
}

private static string file_text (string path) {
    string contents = "";
    try {
        FileUtils.get_contents (path, out contents);
    } catch (Error e) {
        error ("%s", e.message);
    }

    return contents;
}

private static void git (string[] args) {
    string message;
    if (!Scratch.Services.HostExec.run_git (root, args, out message)) {
        // run_git goes through flatpak-spawn, which is not there outside the sandbox
        string[] argv = { "git", "-c", "user.name=Test", "-c", "user.email=test@example.invalid" };
        foreach (unowned var arg in args) {
            argv += arg;
        }

        try {
            int status;
            Process.spawn_sync (root, argv, null, SpawnFlags.SEARCH_PATH, null, null, null, out status);
            Process.check_wait_status (status);
        } catch (Error e) {
            error ("git %s: %s", args[0], e.message);
        }
    }
}

private static void activate_action (string name, Variant? parameter = null) {
    var action = window.actions.lookup_action (name);
    assert_nonnull (action);
    assert_true (action.get_enabled ());
    window.actions.activate_action (name, parameter);
}

private static Scratch.Services.Document open_doc (string path) {
    var done = false;
    window.document_view.open_document.begin (path, true, -2, SelectionRange.EMPTY, (obj, res) => {
        window.document_view.open_document.end (res);
        done = true;
    });
    wait_for (() => done, "opening " + path);
    var doc = window.get_current_document ();
    assert_nonnull (doc);
    assert_cmpstr (doc.file.get_path (), EQ, path);
    wait_for (() => !doc.locked, "loading " + path);
    settle ();
    return doc;
}

private static void close_all () {
    while (window.document_view.docs.length () > 0) {
        var before = window.document_view.docs.length ();
        var doc = window.document_view.docs.data;
        doc.source_view.buffer.set_modified (false);
        window.close_document (doc);
        wait_for (() => window.document_view.docs.length () < before, "a tab to close");
    }
}

private static void select_lines (Scratch.Services.Document doc, int first, int last) {
    Gtk.TextIter start, end;
    doc.source_view.buffer.get_iter_at_line (out start, first);
    doc.source_view.buffer.get_iter_at_line (out end, last);
    end.forward_to_line_end ();
    doc.source_view.buffer.select_range (start, end);
}

private static void opens_a_file_and_names_the_window () {
    var doc = open_doc (make_file ("hello.py", "print('hello')\n"));
    assert_cmpstr (doc.source_view.buffer.text.strip (), EQ, "print('hello')");
    assert_cmpstr (doc.title, EQ, "hello.py");
    assert_true (window.title.has_prefix ("hello.py - "));
    assert_cmpstr (doc.get_language_id (), EQ, "python3");

    // Opening it again focuses the same tab
    open_doc (doc.file.get_path ());
    assert_cmpuint (window.document_view.docs.length (), EQ, 1);
    close_all ();
}

private static void edits_reach_the_disk_on_save () {
    Scratch.settings.set_boolean ("autosave", false);
    var doc = open_doc (make_file ("save.txt", "one\n"));
    doc.source_view.buffer.text = "one\ntwo";
    assert_false (doc.saved);
    assert_cmpstr (file_text (doc.file.get_path ()), EQ, "one\n");

    activate_action (Scratch.MainWindow.ACTION_SAVE);
    wait_for (() => file_text (doc.file.get_path ()) == "one\ntwo\n", "the file to be saved");
    wait_for (() => doc.saved, "the document to be marked saved");
    close_all ();
    Scratch.settings.reset ("autosave");
}

private static void autosave_writes_without_being_asked () {
    Scratch.settings.set_boolean ("autosave", true);
    var doc = open_doc (make_file ("auto.txt", "a\n"));
    doc.source_view.buffer.text = "b";
    doc.source_view.buffer.text = "c";
    wait_for (() => file_text (doc.file.get_path ()) == "c\n", "autosave");
    close_all ();
    Scratch.settings.reset ("autosave");
}

private static void closes_a_tab_while_it_is_saving () {
    Scratch.settings.set_boolean ("autosave", true);
    var doc = open_doc (make_file ("closing.txt", "one\n"));
    doc.source_view.buffer.text = "two";
    var done = false;
    doc.save_with_hold.begin (true, false, (obj, res) => {
        doc.save_with_hold.end (res);
        done = true;
    });
    close_all ();
    wait_for (() => done, "the save");
    assert_null (doc.tab);
    assert_cmpstr (file_text (doc.file.get_path ()), EQ, "two\n");
    Scratch.settings.reset ("autosave");
}

private static void changes_case_and_toggles_comments () {
    var doc = open_doc (make_file ("case.py", "Alpha\nBeta\n"));
    var buffer = (GtkSource.Buffer) doc.source_view.buffer;

    select_lines (doc, 0, 0);
    activate_action (Scratch.MainWindow.ACTION_TO_UPPER_CASE);
    assert_cmpstr (buffer.text, EQ, "ALPHA\nBeta");
    select_lines (doc, 1, 1);
    activate_action (Scratch.MainWindow.ACTION_TO_LOWER_CASE);
    assert_cmpstr (buffer.text, EQ, "ALPHA\nbeta");

    select_lines (doc, 0, 1);
    Scratch.CommentToggler.toggle_comment (buffer);
    assert_cmpstr (buffer.text, EQ, "# ALPHA\n# beta");
    var python = buffer.get_language ();
    assert_true (Scratch.CommentToggler.line_is_commented_or_empty (buffer, 0, python));
    select_lines (doc, 0, 1);
    Scratch.CommentToggler.toggle_comment (buffer);
    assert_cmpstr (buffer.text, EQ, "ALPHA\nbeta");
    assert_true (Scratch.CommentToggler.language_has_comments (python));
    assert_false (Scratch.CommentToggler.language_has_comments (null));
    close_all ();
}

private static void block_comments_for_languages_without_line_comments () {
    var doc = open_doc (make_file ("style.css", "a { color: red; }\n"));
    var buffer = (GtkSource.Buffer) doc.source_view.buffer;
    select_lines (doc, 0, 0);
    Scratch.CommentToggler.toggle_comment (buffer);
    assert_true (buffer.text.has_prefix ("/*"));
    assert_true (buffer.text.contains ("color: red"));
    select_lines (doc, 0, 0);
    Scratch.CommentToggler.toggle_comment (buffer);
    assert_cmpstr (buffer.text.strip (), EQ, "a { color: red; }");
    close_all ();
}

private static void undo_redo_duplicate_and_clear_lines () {
    var doc = open_doc (make_file ("undo.txt", "first\nsecond\n"));
    var buffer = doc.source_view.buffer;

    select_lines (doc, 0, 0);
    activate_action (Scratch.MainWindow.ACTION_DUPLICATE);
    assert_true (buffer.text.has_prefix ("firstfirst") || buffer.text.has_prefix ("first\nfirst"));

    doc.undo ();
    assert_cmpstr (buffer.text, EQ, "first\nsecond");
    doc.redo ();
    assert_cmpstr (buffer.text, NE, "first\nsecond");
    doc.undo ();

    select_lines (doc, 0, 0);
    activate_action (Scratch.MainWindow.ACTION_CLEAR_LINES);
    assert_false (buffer.text.contains ("first"));
    assert_true (buffer.text.contains ("second"));
    close_all ();
}

private static void trailing_spaces_are_stripped () {
    var doc = open_doc (make_file ("spaces.py", "keep  \nend\t\n"));
    Scratch.settings.set_boolean ("strip-trailing-on-save", true);
    // The line with the cursor is left alone
    Gtk.TextIter end;
    doc.source_view.buffer.get_end_iter (out end);
    doc.source_view.buffer.place_cursor (end);
    var done = false;
    doc.save_with_hold.begin (true, false, (obj, res) => {
        doc.save_with_hold.end (res);
        done = true;
    });
    wait_for (() => done, "the save");
    assert_cmpstr (file_text (doc.file.get_path ()), EQ, "keep\nend\n");
    close_all ();
    Scratch.settings.reset ("strip-trailing-on-save");
}

private static void finds_and_steps_through_matches () {
    var doc = open_doc (make_file ("find.txt", "cat dog cat dog cat\n"));
    Gtk.TextIter start, end;
    doc.source_view.buffer.get_start_iter (out start);
    doc.source_view.buffer.place_cursor (start);

    activate_action (Scratch.MainWindow.ACTION_FIND, new Variant.string ("dog"));
    wait_for (() => window.has_successful_search (), "search results");
    wait_for (() => doc.get_selected_text () == "dog", "the first match");
    doc.source_view.buffer.get_selection_bounds (out start, out end);
    var first = start.get_offset ();
    assert_cmpint (first, EQ, 4);

    activate_action (Scratch.MainWindow.ACTION_FIND_NEXT);
    doc.source_view.buffer.get_selection_bounds (out start, out end);
    assert_cmpint (start.get_offset (), EQ, 12);
    activate_action (Scratch.MainWindow.ACTION_FIND_PREVIOUS);
    doc.source_view.buffer.get_selection_bounds (out start, out end);
    assert_cmpint (start.get_offset (), EQ, first);
    close_all ();
}

private static Scratch.Widgets.SearchBar? find_search_bar (Gtk.Widget widget) {
    if (widget is Scratch.Widgets.SearchBar) {
        return (Scratch.Widgets.SearchBar) widget;
    }

    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        var found = find_search_bar (child);
        if (found != null) {
            return found;
        }
    }

    return null;
}

private static void assert_matches (string term, int expected) {
    var bar = find_search_bar (window);
    assert_nonnull (bar);
    activate_action (Scratch.MainWindow.ACTION_FIND, new Variant.string (term));
    // The count is -1 until the buffer has been scanned
    settle (300);
    wait_for (() => (int) bar.search_occurrences >= 0, "the matches to be counted");
    assert_cmpint ((int) bar.search_occurrences, EQ, expected);
}

private static void mixed_case_follows_what_is_typed () {
    open_doc (make_file ("mixed-case.txt", "foo Foo\n"));
    assert_matches ("Foo", 1);
    assert_matches ("foo", 2);
    close_all ();
}

private static void a_saved_case_setting_applies_to_a_new_window () {
    Scratch.settings.set_enum ("case-sensitive-search", Scratch.CaseSensitiveMode.ALWAYS);
    var first = window;
    window = new Scratch.MainWindow (false);
    window.present ();
    settle (300);

    open_doc (make_file ("always-case.txt", "foo Foo\n"));
    assert_matches ("foo", 1);
    close_all ();

    window.destroy ();
    window = first;
    window.present ();
    Scratch.settings.reset ("case-sensitive-search");
}

private static void moves_between_tabs_and_closes_them () {
    var a = open_doc (make_file ("tabs/a.txt", "a"));
    open_doc (make_file ("tabs/b.txt", "b"));
    var c = open_doc (make_file ("tabs/c.txt", "c"));

    activate_action (Scratch.MainWindow.ACTION_NEXT_TAB);
    assert_true (window.get_current_document () == a);
    activate_action (Scratch.MainWindow.ACTION_PREVIOUS_TAB);
    assert_true (window.get_current_document () == c);

    // Which files were open is remembered for next time
    assert_cmpuint ((uint) Scratch.settings.get_value ("opened-files").n_children (), EQ, 3);

    window.document_view.current_document = a;
    activate_action (Scratch.MainWindow.ACTION_CLOSE_OTHER_TABS);
    wait_for (() => window.document_view.docs.length () == 1, "the other tabs to close");
    assert_true (window.get_current_document () == a);

    activate_action (Scratch.MainWindow.ACTION_CLOSE_TAB, new Variant.string (a.file.get_path ()));
    wait_for (() => window.document_view.docs.length () == 0, "the last tab to close");
}

private static void a_new_tab_is_an_unsaved_file () {
    activate_action (Scratch.MainWindow.ACTION_NEW_TAB);
    wait_for (() => window.get_current_document () != null && !window.get_current_document ().locked, "a new document");
    var doc = window.get_current_document ();
    assert_true (doc.is_file_temporary);
    assert_true (doc.file.get_path ().has_prefix (app.data_home_folder_unsaved));
    // Loading it starts a check of the file on disk, which closing overtakes by deleting the empty file
    close_all ();
}

private static void zoom_stays_within_limits () {
    Scratch.settings.set_boolean ("use-system-font", false);
    Scratch.settings.set_string ("font", "Monospace 10");
    activate_action (Scratch.MainWindow.ACTION_ZOOM_IN);
    assert_cmpstr (Scratch.settings.get_string ("font"), EQ, "Monospace 11");
    activate_action (Scratch.MainWindow.ACTION_ZOOM_OUT);
    activate_action (Scratch.MainWindow.ACTION_ZOOM_OUT);
    assert_cmpstr (Scratch.settings.get_string ("font"), EQ, "Monospace 9");

    Scratch.settings.set_string ("font", "Monospace %d".printf (Scratch.MainWindow.FONT_SIZE_MIN));
    activate_action (Scratch.MainWindow.ACTION_ZOOM_OUT);
    assert_true (window.get_current_font_size () == Scratch.MainWindow.FONT_SIZE_MIN);
    Scratch.settings.set_string ("font", "Monospace %d".printf (Scratch.MainWindow.FONT_SIZE_MAX));
    activate_action (Scratch.MainWindow.ACTION_ZOOM_IN);
    assert_true (window.get_current_font_size () == Scratch.MainWindow.FONT_SIZE_MAX);
}

private static void toggles_the_sidebar () {
    var shown = window.sidebar.visible;
    activate_action (Scratch.MainWindow.ACTION_TOGGLE_SIDEBAR);
    assert_true (window.sidebar.visible != shown);
    assert_true (Scratch.saved_state.get_boolean ("sidebar-visible") != shown);
    activate_action (Scratch.MainWindow.ACTION_TOGGLE_SIDEBAR);
    assert_true (window.sidebar.visible == shown);
}

private static void a_git_project_in_the_sidebar () {
    var project = Path.build_filename (root, "project");
    make_file ("project/main.vala", "int main () {\n    return 0;\n}\n");
    make_file ("project/.gitignore", "*.log\n");
    var outer = root;
    root = project;
    git ({ "init", "-q", "-b", "trunk", "." });
    git ({ "add", "." });
    git ({ "commit", "-q", "-m", "start" });
    root = outer;

    window.open_folder (File.new_for_path (project));
    var view = window.folder_manager_view;
    wait_for (() => view.project_is_open (project), "the project to open");

    var git_manager = Scratch.Services.GitManager.get_instance ();
    var repo = git_manager.get_monitored_repository (project);
    assert_nonnull (repo);
    wait_for (() => repo.branch_name == "trunk", "the branch name");
    assert_false (repo.has_uncommitted);
    assert_true (repo.has_local_branch_name ("trunk"));
    assert_false (repo.is_valid_new_local_branch_name ("trunk"));
    assert_false (repo.is_valid_new_local_branch_name ("bad..name"));
    assert_true (repo.is_valid_new_local_branch_name ("feature"));

    var item = view.get_project_for_file (File.new_for_path (project + "/main.vala"));
    assert_nonnull (item);
    assert_true (item.is_git_repo);
    assert_null (view.get_project_for_file (File.new_for_path (outer + "/elsewhere.txt")));

    make_file ("project/main.vala", "int main () {\n    return 1;\n}\n");
    make_file ("project/build.log", "noise\n");
    repo.update_status_map ();
    wait_for (() => repo.has_uncommitted, "the change to show");
    try {
        assert_true (repo.path_is_ignored (project + "/build.log"));
        assert_false (repo.path_is_ignored (project + "/main.vala"));
        var diff = repo.get_project_diff ();
        assert_true (diff.contains ("return 1;"));
    } catch (Error e) {
        error ("%s", e.message);
    }

    var doc = open_doc (project + "/main.vala");
    assert_cmpstr (doc.project_path, EQ, project);

    assert_true (repo.create_new_branch ("feature"));
    wait_for (() => repo.branch_name == "feature", "the new branch");

    // Closing a project's tabs for a while brings them back
    activate_action (Scratch.MainWindow.ACTION_HIDE_PROJECT_DOCS, new Variant.string (project));
    wait_for (() => window.document_view.docs.length () == 0, "the project's tabs to close");
    activate_action (Scratch.MainWindow.ACTION_RESTORE_PROJECT_DOCS, new Variant.string (project));
    wait_for (() => window.document_view.docs.length () == 1, "the project's tabs to come back");
    wait_for (() => !window.get_current_document ().locked, "the restored document");
    close_all ();

    activate_action (Scratch.MainWindow.ACTION_SET_ACTIVE_PROJECT, new Variant.string (project));
    assert_cmpstr (git_manager.active_project_path, EQ, project);
    activate_action (Scratch.MainWindow.ACTION_COLLAPSE_ALL_FOLDERS);
}

private static void files_the_sidebar_offers () {
    make_file ("tree/b.txt", "text");
    make_file ("tree/sub/c.txt", "text");
    var dir = new Scratch.FolderManager.File (Path.build_filename (root, "tree"));
    assert_true (dir.is_valid_directory);
    assert_false (dir.is_valid_textfile);
    assert_cmpuint (dir.children.size, EQ, 2);
    var text = new Scratch.FolderManager.File (Path.build_filename (root, "tree", "b.txt"));
    assert_true (text.is_valid_textfile);
    assert_false (text.is_executable);
    assert_cmpstr (text.name, EQ, "b.txt");
    // Folders sort before files
    var sub = new Scratch.FolderManager.File (Path.build_filename (root, "tree", "sub"));
    assert_cmpint (Scratch.FolderManager.File.compare (sub, text), LT, 0);
}

private static void paths_are_told_apart () {
    string? one, two;
    assert_true (Scratch.Utils.find_unique_path (
        File.new_for_path ("/w/a/src/main.c"), File.new_for_path ("/w/b/src/main.c"), out one, out two
    ));
    assert_cmpstr (one, EQ, "a/src/main.c");
    assert_cmpstr (two, EQ, "b/src/main.c");
    assert_false (Scratch.Utils.find_unique_path (
        File.new_for_path ("/w/a"), File.new_for_path ("/w/a"), out one, out two
    ));
    assert_cmpstr (Scratch.Utils.replace_home_with_tilde (Environment.get_home_dir () + "/x"), EQ, "~/x");
    assert_cmpstr (Scratch.Utils.replace_home_with_tilde ("/opt/x"), EQ, "/opt/x");
}

/** Each case starts in a window without tabs, however the one before it ended. */
private class Scenario : Object {
    private TestFunc body;

    public Scenario (owned TestFunc body) {
        this.body = (owned) body;
    }

    // GTest hands all three the same target, so they are methods of one object
    public void set_up (void* fixture) {
        settle ();
    }

    public void run (void* fixture) {
        body ();
    }

    public void tear_down (void* fixture) {
        close_all ();
    }
}

private static Gee.ArrayList<Scenario> scenarios;

private static void add_case (TestSuite suite, string name, owned TestFunc body) {
    if (scenarios == null) {
        scenarios = new Gee.ArrayList<Scenario> ();
    }

    var scenario = new Scenario ((owned) body);
    scenarios.add (scenario);
    suite.add (new TestCase (name, scenario.set_up, scenario.run, scenario.tear_down));
}

// A stand-in settings portal, which answers from a thread of its own because the theme reader calls it synchronously
[DBus (name = "org.freedesktop.portal.Settings")]
public class FakePortal : Object {
    public signal void setting_changed (string namespace_, string key, Variant value);

    private DBusConnection connection;
    private MainContext context = new MainContext ();

    [DBus (name = "Read")]
    public Variant read_setting (string namespace_, string key) throws DBusError, IOError {
        if (namespace_ != "io.elementary.settings-daemon.interface" || key != "theme") {
            throw new DBusError.FAILED ("Requested setting not found");
        }
        return new Variant.variant (new Variant.string ("watson"));
    }

    [DBus (visible = false)]
    public void serve (string address) {
        var ready = new AsyncQueue<string> ();
        new Thread<void*> ("portal", () => {
            context.push_thread_default ();
            try {
                connection = new DBusConnection.for_address_sync (
                    address, DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
                );
                connection.register_object ("/org/freedesktop/portal/desktop", this);
                connection.call_sync (
                    "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                    new Variant ("(su)", "org.freedesktop.portal.Desktop", 4), null, DBusCallFlags.NONE, -1
                );
            } catch (Error e) {
                error (e.message);
            }
            ready.push ("ready");
            new MainLoop (context).run ();
            return null;
        });
        ready.pop ();
    }

    [DBus (visible = false)]
    public void switch_theme (string name) {
        try {
            connection.emit_signal (
                null, "/org/freedesktop/portal/desktop", "org.freedesktop.portal.Settings", "SettingChanged",
                new Variant ("(ssv)", "io.elementary.settings-daemon.interface", "theme", new Variant.string (name))
            );
        } catch (Error e) {
            error (e.message);
        }
        wait_for (() => Marble.DesktopTheme.get_default ().name == name, "the theme " + name);
        settle ();
    }
}

private static FakePortal portal;

private static void the_scheme_follows_the_desktop_theme () {
    var doc = open_doc (make_file ("theme.py", "print('hello')\n"));
    var buffer = (GtkSource.Buffer) doc.source_view.buffer;
    Scratch.settings.set_boolean ("follow-system-style", false);

    Scratch.settings.set_string ("style-scheme", "watson-dark");
    wait_for (() => buffer.style_scheme.id == "watson-dark", "Watson's scheme");
    portal.switch_theme ("tokyo");
    assert_cmpstr (buffer.style_scheme.id, EQ, "tokyo-night");

    // A scheme chosen otherwise stays
    Scratch.settings.set_string ("style-scheme", "elementary-highcontrast-light");
    wait_for (() => buffer.style_scheme.id == "elementary-highcontrast-light", "the chosen scheme");
    portal.switch_theme ("stained-glass");
    assert_cmpstr (buffer.style_scheme.id, EQ, "elementary-highcontrast-light");

    portal.switch_theme ("watson");
    Scratch.settings.reset ("style-scheme");
    Scratch.settings.reset ("follow-system-style");
    close_all ();
}

public static int main (string[] args) {
    try {
        root = DirUtils.make_tmp ("code-test-XXXXXX");
    } catch (Error e) {
        error ("%s", e.message);
    }

    // Before anything asks GLib for a user folder
    Environment.set_variable ("HOME", root + "/home", true);
    Environment.set_variable ("XDG_DATA_HOME", root + "/home/data", true);
    Environment.set_variable ("XDG_CONFIG_HOME", root + "/home/config", true);
    Environment.set_variable ("XDG_CACHE_HOME", root + "/home/cache", true);

    // A session bus of the test's own: nothing of the desktop's is reached or started
    // Bringing the bus up also forgets the display, which is still wanted
    var display = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    var bus = new TestDBus (TestDBusFlags.NONE);
    bus.up ();
    // The same one stands in for the system bus: the machine's own is not for tests either
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }

    if (wayland != null) {
        Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
    }

    // Where GtkSourceView looks for the app's colour schemes
    try {
        DirUtils.create_with_parents (root + "/home/data/gtksourceview-5", 0755);
        File.new_for_path (root + "/home/data/gtksourceview-5/styles")
            .make_symbolic_link (Environment.get_variable ("STYLES_DIR"));
    } catch (Error e) {
        error ("%s", e.message);
    }
    portal = new FakePortal ();
    portal.serve (bus.get_bus_address ());

    if (!Gtk.init_check ()) {
        return 77;
    }

    Test.init (ref args);
    // Theme, portal and plugin warnings of a bare test session are not failures; criticals still are.
    // Granite asks the desktop for the colour scheme once, and says so loudly when there is no desktop to ask
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR);
    Granite.init ();
    Granite.Settings.get_default ();
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);

    app = new Scratch.Application ();
    app.flags |= ApplicationFlags.NON_UNIQUE;
    try {
        app.register ();
    } catch (Error e) {
        error ("%s", e.message);
    }

    window = new Scratch.MainWindow (false);
    window.present ();
    settle (300);

    var documents_suite = new TestSuite ("documents");
    add_case (documents_suite, "open", opens_a_file_and_names_the_window);
    add_case (documents_suite, "save", edits_reach_the_disk_on_save);
    add_case (documents_suite, "autosave", autosave_writes_without_being_asked);
    add_case (documents_suite, "close-while-saving", closes_a_tab_while_it_is_saving);
    add_case (documents_suite, "case-and-comments", changes_case_and_toggles_comments);
    add_case (documents_suite, "block-comments", block_comments_for_languages_without_line_comments);
    add_case (documents_suite, "undo-duplicate-clear", undo_redo_duplicate_and_clear_lines);
    add_case (documents_suite, "trailing-spaces", trailing_spaces_are_stripped);
    add_case (documents_suite, "find", finds_and_steps_through_matches);
    add_case (documents_suite, "find-mixed-case", mixed_case_follows_what_is_typed);
    add_case (documents_suite, "find-saved-case", a_saved_case_setting_applies_to_a_new_window);
    add_case (documents_suite, "tabs", moves_between_tabs_and_closes_them);
    add_case (documents_suite, "new-tab", a_new_tab_is_an_unsaved_file);
    TestSuite.get_root ().add_suite ((owned) documents_suite);
    var window_suite = new TestSuite ("window");
    add_case (window_suite, "zoom", zoom_stays_within_limits);
    add_case (window_suite, "sidebar", toggles_the_sidebar);
    add_case (window_suite, "desktop-theme", the_scheme_follows_the_desktop_theme);
    TestSuite.get_root ().add_suite ((owned) window_suite);
    var project_suite = new TestSuite ("project");
    add_case (project_suite, "git", a_git_project_in_the_sidebar);
    add_case (project_suite, "files", files_the_sidebar_offers);
    TestSuite.get_root ().add_suite ((owned) project_suite);
    var utils_suite = new TestSuite ("utils");
    add_case (utils_suite, "paths", paths_are_told_apart);
    TestSuite.get_root ().add_suite ((owned) utils_suite);
    var result = Test.run ();
    window.destroy ();
    try {
        Bus.get_sync (BusType.SESSION).exit_on_close = false;
    } catch (IOError e) {
        error ("%s", e.message);
    }

    bus.stop ();
    return result;
}
