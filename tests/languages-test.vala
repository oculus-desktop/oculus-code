// Checks that the language definitions we carry load and are picked by file name, and that they highlight without errors.
int main () {
    int gsv_messages = 0;
    Log.set_handler ("GtkSourceView", LogLevelFlags.LEVEL_MASK, (domain, level, message) => {
        stderr.printf ("GtkSourceView: %s\n", message);
        gsv_messages++;
    });
    var manager = new Gtk.SourceLanguageManager ();
    // The schema used to validate definitions lives next to the system ones, so keep the default paths
    string[] paths = { Environment.get_variable ("LANG_SPECS_DIR") };
    foreach (var path in manager.get_search_path ()) {
        paths += path;
    }

    manager.set_search_path (paths);
    int failures = 0;
    string[,] cases = { { "main.zig", "zig" }, { "build.zig.zon", "zig" }, { "justfile", "just" }, { "x.just", "just" } };
    for (int i = 0; i < cases.length[0]; i++) {
        var language = manager.guess_language (cases[i, 0], null);
        if (language == null || language.id != cases[i, 1]) {
            stderr.printf ("FAIL: %s -> %s\n", cases[i, 0], language == null ? "none" : language.id);
            failures++;
        }
    }

    // Force the highlighter to compile every context (invalid regexes are reported by GtkSourceView as warnings)
    for (int i = 0; i < 2; i++) {
        var id = i == 0 ? "zig" : "just";
        var text = i == 0 ? "const std = @import(\"std\");\npub fn main() !void { var x: u32 = 0x1F; // c\n}\n" :
                            "set shell := [\"bash\", \"-c\"]\n# c\nbuild target='x':\n    echo {{target}}\n";
        var buffer = new Gtk.SourceBuffer.with_language (manager.get_language (id));
        buffer.text = text;
        Gtk.TextIter start, end;
        buffer.get_bounds (out start, out end);
        buffer.ensure_highlight (start, end);
        if (!buffer.highlight_syntax) {
            stderr.printf ("FAIL: %s highlighting off\n", id);
            failures++;
        }
    }

    failures += gsv_messages;
    if (failures == 0) {
        print ("ok\n");
    }

    return failures;
}
