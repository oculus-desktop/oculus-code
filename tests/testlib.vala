// Shared by the tests that drive the whole window: a private home, waiting on the main loop and walking the widget tree

public Scratch.Application app;
public Scratch.MainWindow window;
public string root;

public delegate bool Condition ();

public void wait_for (Condition condition, string what) {
    // Generous: saving a file waits for the disk, which can take a long while on a busy builder
    var deadline = get_monotonic_time () + 60 * TimeSpan.SECOND;
    while (!condition ()) {
        if (get_monotonic_time () > deadline) {
            error ("Timed out waiting for %s", what);
        }

        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

public void settle (int msec = 100) {
    var done = false;
    Timeout.add (msec, () => {
        done = true;
        return Source.REMOVE;
    });
    wait_for (() => done, "the main loop");
}

public string make_file (string name, string contents) {
    var path = Path.build_filename (root, name);
    try {
        DirUtils.create_with_parents (Path.get_dirname (path), 0755);
        FileUtils.set_contents (path, contents);
    } catch (Error e) {
        error ("%s", e.message);
    }

    return path;
}

public string make_program (string name, string script) {
    var path = make_file ("bin/" + name, "#!/bin/sh\n" + script);
    FileUtils.chmod (path, 0755);
    return path;
}

public string file_text (string path) {
    string contents = "";
    try {
        FileUtils.get_contents (path, out contents);
    } catch (Error e) {
        // Not there yet
    }

    return contents;
}

public void run_command (string directory, string[] argv) {
    try {
        int status;
        Process.spawn_sync (directory, argv, null, SpawnFlags.SEARCH_PATH, null, null, null, out status);
        Process.check_wait_status (status);
    } catch (Error e) {
        error ("%s: %s", argv[0], e.message);
    }
}

public void git (string directory, string[] args) {
    string[] argv = { "git", "-c", "user.name=Test", "-c", "user.email=test@example.invalid" };
    foreach (unowned var arg in args) {
        argv += arg;
    }

    run_command (directory, argv);
}

public void activate_action (string name, Variant? parameter = null) {
    var action = window.actions.lookup_action (name);
    assert_nonnull (action);
    window.actions.activate_action (name, parameter);
}

public Scratch.Services.Document open_doc (string path) {
    var done = false;
    window.document_view.open_document.begin (path, true, -2, SelectionRange.EMPTY, (obj, res) => {
        window.document_view.open_document.end (res);
        done = true;
    });
    wait_for (() => done, "opening " + path);
    var doc = window.get_current_document ();
    assert_nonnull (doc);
    wait_for (() => !doc.locked, "loading " + path);
    settle ();
    return doc;
}

public void close_all () {
    while (window.document_view.docs.length () > 0) {
        var before = window.document_view.docs.length ();
        var doc = window.document_view.docs.data;
        doc.source_view.buffer.set_modified (false);
        window.close_document (doc);
        wait_for (() => window.document_view.docs.length () < before, "a tab to close");
    }
}

public void place_cursor (Scratch.Services.Document doc, int line, int column = 0) {
    Gtk.TextIter iter;
    doc.source_view.buffer.get_iter_at_line_offset (out iter, line, column);
    doc.source_view.buffer.place_cursor (iter);
}

public void set_text (Scratch.Services.Document doc, string text, int line = 0, int column = 0) {
    doc.source_view.buffer.text = text;
    place_cursor (doc, line, column);
}

private void collect (Gtk.Widget widget, Type type, Gee.ArrayList<Gtk.Widget> found) {
    if (widget.get_type ().is_a (type)) {
        found.add (widget);
    }

    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        collect (child, type, found);
    }
}

/** Every widget of `type` below `from`, in the order they are laid out. */
public Gee.ArrayList<Gtk.Widget> find_widgets (Gtk.Widget from, Type type) {
    var found = new Gee.ArrayList<Gtk.Widget> ();
    collect (from, type, found);
    return found;
}

public Gtk.Label? find_label (Gtk.Widget from, string text) {
    foreach (var widget in find_widgets (from, typeof (Gtk.Label))) {
        var label = (Gtk.Label) widget;
        if (label.label.contains (text)) {
            return label;
        }
    }

    return null;
}

public Gtk.Button? find_button (Gtk.Widget from, string label) {
    foreach (var widget in find_widgets (from, typeof (Gtk.Button))) {
        var button = (Gtk.Button) widget;
        if (button.label == label) {
            return button;
        }
    }

    return null;
}

/** The newest visible dialog of `type`, if any. */
public Gtk.Window? find_window (Type type) {
    var toplevels = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        var toplevel = (Gtk.Window) toplevels.get_item (i);
        if (toplevel.get_type ().is_a (type) && toplevel.visible) {
            return toplevel;
        }
    }

    return null;
}

public Gtk.Window wait_for_window (Type type) {
    wait_for (() => find_window (type) != null, type.name ());
    return find_window (type);
}

/**
 * A key press as `widget` receives it: every capture and bubble key controller on it, until one takes the key.
 */
public bool press_key (Gtk.Widget widget, uint keyval, Gdk.ModifierType state = 0) {
    // A text view's own controller is reached too, and hands its input method an event there is none of.
    // GLib drops this handler again at the next test case.
    Test.log_set_fatal_handler ((domain, level, message) => {
        return !message.contains ("gtk_im_context_filter_keypress");
    });
    Log.set_handler ("Gtk", LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.FLAG_FATAL | LogLevelFlags.FLAG_RECURSION,
                     (domain, level, message) => {
        if (!message.contains ("gtk_im_context_filter_keypress")) {
            Log.default_handler (domain, level, message);
        }
    });
    var controllers = widget.observe_controllers ();
    for (uint i = 0; i < controllers.get_n_items (); i++) {
        var controller = controllers.get_item (i) as Gtk.EventControllerKey;
        if (controller != null && controller.key_pressed (keyval, 0, state)) {
            return true;
        }
    }

    return false;
}

private TestDBus bus;

/** A case with its own clean-up, run whether the case before it left things tidy or not. */
public class Scenario : Object {
    private TestFunc body;
    private TestFunc clean_up;

    public Scenario (owned TestFunc body, owned TestFunc clean_up) {
        this.body = (owned) body;
        this.clean_up = (owned) clean_up;
    }

    // GTest hands all three the same target, so they are methods of one object
    public void set_up (void* fixture) {
        settle ();
    }

    public void run (void* fixture) {
        body ();
    }

    public void tear_down (void* fixture) {
        clean_up ();
    }
}

private Gee.ArrayList<Scenario> scenarios;

public void add_case (TestSuite suite, string name, owned TestFunc body, owned TestFunc clean_up) {
    if (scenarios == null) {
        scenarios = new Gee.ArrayList<Scenario> ();
    }

    var scenario = new Scenario ((owned) body, (owned) clean_up);
    scenarios.add (scenario);
    suite.add (new TestCase (name, scenario.set_up, scenario.run, scenario.tear_down));
}

/** A session bus of the test's own: nothing of the desktop's is reached or started. */
public void stop_bus () {
    try {
        Bus.get_sync (BusType.SESSION).exit_on_close = false;
    } catch (IOError e) {
        error ("%s", e.message);
    }

    bus.stop ();
}

/** Makes the private home and bus, then the application. Returns false without a display. */
public bool prepare_home () {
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
    Environment.set_variable ("PATH", root + "/bin:" + Environment.get_variable ("PATH"), true);
    DirUtils.create_with_parents (root + "/home", 0755);
    // Bringing the bus up also forgets the display, which is still wanted
    var display = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    bus = new TestDBus (TestDBusFlags.NONE);
    bus.up ();
    // The same one stands in for the system bus: the machine's own is not for tests either
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }

    if (wayland != null) {
        Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
    }

    return Gtk.init_check ();
}

public void start_application () {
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
}

public void open_window () {
    window = new Scratch.MainWindow (false);
    window.set_default_size (1200, 800);
    window.present ();
    settle (400);
}
