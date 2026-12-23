// What inline completions may send (src/Services/CompletionPolicy.vala). No GUI.
int failures = 0;

void check (bool ok, string what) {
    if (!ok) {
        stderr.printf ("FAIL: %s\n", what);
        failures++;
    }
}

void make_supply (string root, string name, string type, string? online) {
    var dir = Path.build_filename (root, name);
    DirUtils.create_with_parents (dir, 0755);
    try {
        FileUtils.set_contents (Path.build_filename (dir, "type"), type + "\n");
        if (online != null) {
            FileUtils.set_contents (Path.build_filename (dir, "online"), online + "\n");
        }
    } catch (Error e) {
        error ("%s", e.message);
    }
}

int main () {
    foreach (var secret in new string[] { ".env", ".env.local", "server.PEM", "id_ed25519", "my-secret.txt", "AWS_Credentials.json", "Cargo.lock", "tls.key", ".netrc" }) {
        check (Scratch.Services.CompletionPolicy.is_excluded_name (secret), secret + " should be excluded");
    }
    foreach (var fine in new string[] { "main.vala", "environment.py", "README.md", "keyboard.c", "idle.py" }) {
        check (!Scratch.Services.CompletionPolicy.is_excluded_name (fine), fine + " should be allowed");
    }
    check (!Scratch.Services.CompletionPolicy.is_excluded_name (null), "an unsaved document has no name and is allowed");

    check (Scratch.Services.CompletionPolicy.suggestion ("a = 1\nb = 2") == "a = 1\nb = 2", "two lines stay two lines");
    check (Scratch.Services.CompletionPolicy.suggestion ("return n   ") == "return n", "trailing space dropped");
    check (Scratch.Services.CompletionPolicy.suggestion ("a\n\n\n") == "a", "trailing blank lines dropped");
    check (Scratch.Services.CompletionPolicy.suggestion ("a\n\nb") == "a\n\nb", "a blank line in the middle stays");
    check (Scratch.Services.CompletionPolicy.suggestion ("\nrest") == "", "an answer that starts with a new line is empty");
    check (Scratch.Services.CompletionPolicy.suggestion ("1\n2\n3\n4", 3) == "1\n2\n3", "cut at the line limit");
    check (Scratch.Services.CompletionPolicy.first_block ("a = 1\nb = 2\n\nc = 3") == "a = 1\nb = 2", "first block stops at a blank line");
    check (Scratch.Services.CompletionPolicy.first_block ("a\nb") == "a\nb", "first block of a block without a blank line");
    check (Scratch.Services.CompletionPolicy.whole_lines ("a\nb(c,", true) == "a", "a cut last line is dropped");
    check (Scratch.Services.CompletionPolicy.whole_lines ("def power(a,", true) == "", "a single cut line leaves nothing");
    check (Scratch.Services.CompletionPolicy.whole_lines ("a\nb", false) == "a\nb", "a finished answer is kept");
    check (Scratch.Services.CompletionPolicy.is_blank_context ("", ""), "an empty file is blank context");
    check (Scratch.Services.CompletionPolicy.is_blank_context ("  \n", "\n"), "only white space is blank context");
    check (!Scratch.Services.CompletionPolicy.is_blank_context ("# note\n", ""), "a comment is context");
    check (!Scratch.Services.CompletionPolicy.is_blank_context ("", "x = 1"), "text after the cursor is context");
    check (Scratch.Services.CompletionPolicy.first_line ("a = 1\nb = 2") == "a = 1", "first line of two");
    check (Scratch.Services.CompletionPolicy.first_line ("x") == "x", "first line of one");

    // The window is cut around the cursor and counts characters, not bytes
    var text = string.nfill (3000, 'a') + "é" + string.nfill (3000, 'b');
    string prefix, suffix;
    Scratch.Services.CompletionPolicy.window (text, 3001, out prefix, out suffix);
    check (prefix.char_count () == Scratch.Services.CompletionPolicy.PREFIX_CHARS, "prefix is %d characters".printf (prefix.char_count ()));
    check (prefix.has_suffix ("é"), "prefix ends at the cursor");
    check (suffix.char_count () == Scratch.Services.CompletionPolicy.SUFFIX_CHARS && suffix.has_prefix ("b"), "suffix is cut");
    Scratch.Services.CompletionPolicy.window ("short", 2, out prefix, out suffix);
    check (prefix == "sh" && suffix == "ort", "a short document is whole");

    // Power source: the same rule as the model service
    string sysfs;
    try {
        sysfs = DirUtils.make_tmp ("power-XXXXXX");
    } catch (Error e) {
        error ("%s", e.message);
    }

    check (!Scratch.Services.CompletionPolicy.on_battery (sysfs), "no supplies at all means mains (a desktop)");
    make_supply (sysfs, "BAT0", "Battery", null);
    check (Scratch.Services.CompletionPolicy.on_battery (sysfs), "a battery and no mains is battery");
    make_supply (sysfs, "AC", "Mains", "0");
    check (Scratch.Services.CompletionPolicy.on_battery (sysfs), "mains that is offline is battery");
    make_supply (sysfs, "AC", "Mains", "1");
    check (!Scratch.Services.CompletionPolicy.on_battery (sysfs), "mains that is online is mains");
    Environment.set_variable ("OCULUS_MODELS_POWER", "battery", true);
    check (Scratch.Services.CompletionPolicy.on_battery (sysfs), "OCULUS_MODELS_POWER=battery forces battery");
    Environment.set_variable ("OCULUS_MODELS_POWER", "ac", true);
    check (!Scratch.Services.CompletionPolicy.on_battery ("/nonexistent"), "OCULUS_MODELS_POWER=ac forces mains");

    if (failures == 0) {
        print ("OK\n");
    }
    return failures == 0 ? 0 : 1;
}
