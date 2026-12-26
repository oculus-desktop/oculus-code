// Checks that the language definitions we carry load and are picked by file name, and that they highlight without errors.
private GtkSource.LanguageManager manager;
private int gsv_messages = 0;

// A manager over our definitions and the system's, made anew for each case, with no complaints counted yet
void set_up (void* fixture) {
    gsv_messages = 0;
    manager = new GtkSource.LanguageManager ();
    // The schema used to validate definitions lives next to the system ones, so keep the default paths
    string[] paths = { Environment.get_variable ("LANG_SPECS_DIR") };
    foreach (var path in manager.get_search_path ()) {
        paths += path;
    }

    manager.set_search_path (paths);
}

void tear_down (void* fixture) {
    manager = null;
}

void files_are_recognised () {
    string[,] cases = { { "main.zig", "zig" }, { "build.zig.zon", "zig" }, { "justfile", "just" }, { "x.just", "just" } };
    for (int i = 0; i < cases.length[0]; i++) {
        var language = manager.guess_language (cases[i, 0], null);
        assert_nonnull (language);
        assert_cmpstr (language.id, EQ, cases[i, 1]);
    }
}

// Force the highlighter to compile every context (invalid regexes are reported by GtkSourceView as warnings)
void definitions_highlight_without_complaint () {
    for (int i = 0; i < 2; i++) {
        var id = i == 0 ? "zig" : "just";
        var text = i == 0 ? "const std = @import(\"std\");\npub fn main() !void { var x: u32 = 0x1F; // c\n}\n" :
                            "set shell := [\"bash\", \"-c\"]\n# c\nbuild target='x':\n    echo {{target}}\n";
        var buffer = new GtkSource.Buffer.with_language (manager.get_language (id));
        buffer.text = text;
        Gtk.TextIter start, end;
        buffer.get_bounds (out start, out end);
        buffer.ensure_highlight (start, end);
        assert_true (buffer.highlight_syntax);
    }

    assert_cmpint (gsv_messages, EQ, 0);
}

int main (string[] args) {
    Test.init (ref args);
    Log.set_handler ("GtkSourceView", LogLevelFlags.LEVEL_MASK, (domain, level, message) => {
        stderr.printf ("GtkSourceView: %s\n", message);
        gsv_messages++;
    });
    var suite = new TestSuite ("languages");
    suite.add (new TestCase ("recognised", set_up, (fixture) => files_are_recognised (), tear_down));
    suite.add (new TestCase ("highlight", set_up, (fixture) => definitions_highlight_without_complaint (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    return Test.run ();
}
