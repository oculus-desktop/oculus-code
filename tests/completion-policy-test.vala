// What inline completions may send (src/Services/CompletionPolicy.vala). No GUI.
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

void excluded_names () {
    foreach (var secret in new string[] { ".env", ".env.local", "server.PEM", "id_ed25519", "my-secret.txt", "AWS_Credentials.json", "Cargo.lock", "tls.key", ".netrc" }) {
        Test.message ("%s should be excluded", secret);
        assert_true (Scratch.Services.CompletionPolicy.is_excluded_name (secret));
    }
    foreach (var fine in new string[] { "main.vala", "environment.py", "README.md", "keyboard.c", "idle.py" }) {
        Test.message ("%s should be allowed", fine);
        assert_false (Scratch.Services.CompletionPolicy.is_excluded_name (fine));
    }
    // An unsaved document has no name and is allowed
    assert_false (Scratch.Services.CompletionPolicy.is_excluded_name (null));
}

void suggestions () {
    assert_cmpstr (Scratch.Services.CompletionPolicy.suggestion ("a = 1\nb = 2"), EQ, "a = 1\nb = 2");
    assert_cmpstr (Scratch.Services.CompletionPolicy.suggestion ("return n   "), EQ, "return n");
    assert_cmpstr (Scratch.Services.CompletionPolicy.suggestion ("a\n\n\n"), EQ, "a");
    assert_cmpstr (Scratch.Services.CompletionPolicy.suggestion ("a\n\nb"), EQ, "a\n\nb");
    assert_cmpstr (Scratch.Services.CompletionPolicy.suggestion ("\nrest"), EQ, "");
    assert_cmpstr (Scratch.Services.CompletionPolicy.suggestion ("1\n2\n3\n4", 3), EQ, "1\n2\n3");
    assert_cmpstr (Scratch.Services.CompletionPolicy.first_block ("a = 1\nb = 2\n\nc = 3"), EQ, "a = 1\nb = 2");
    assert_cmpstr (Scratch.Services.CompletionPolicy.first_block ("a\nb"), EQ, "a\nb");
    assert_cmpstr (Scratch.Services.CompletionPolicy.whole_lines ("a\nb(c,", true), EQ, "a");
    assert_cmpstr (Scratch.Services.CompletionPolicy.whole_lines ("def power(a,", true), EQ, "");
    assert_cmpstr (Scratch.Services.CompletionPolicy.whole_lines ("a\nb", false), EQ, "a\nb");
    assert_cmpstr (Scratch.Services.CompletionPolicy.first_line ("a = 1\nb = 2"), EQ, "a = 1");
    assert_cmpstr (Scratch.Services.CompletionPolicy.first_line ("x"), EQ, "x");
}

void blank_context () {
    assert_true (Scratch.Services.CompletionPolicy.is_blank_context ("", ""));
    assert_true (Scratch.Services.CompletionPolicy.is_blank_context ("  \n", "\n"));
    assert_false (Scratch.Services.CompletionPolicy.is_blank_context ("# note\n", ""));
    assert_false (Scratch.Services.CompletionPolicy.is_blank_context ("", "x = 1"));
}

// The window is cut around the cursor and counts characters, not bytes
void context_window () {
    var text = string.nfill (3000, 'a') + "é" + string.nfill (3000, 'b');
    string prefix, suffix;
    Scratch.Services.CompletionPolicy.window (text, 3001, out prefix, out suffix);
    assert_cmpint (prefix.char_count (), EQ, Scratch.Services.CompletionPolicy.PREFIX_CHARS);
    assert_true (prefix.has_suffix ("é"));
    assert_cmpint (suffix.char_count (), EQ, Scratch.Services.CompletionPolicy.SUFFIX_CHARS);
    assert_true (suffix.has_prefix ("b"));
    Scratch.Services.CompletionPolicy.window ("short", 2, out prefix, out suffix);
    assert_cmpstr (prefix, EQ, "sh");
    assert_cmpstr (suffix, EQ, "ort");
}

/** A made-up /sys/class/power_supply, removed again after the case. */
class PowerSupplies : Object {
    private string sysfs;

    public void set_up (void* fixture) {
        try {
            sysfs = DirUtils.make_tmp ("power-XXXXXX");
        } catch (Error e) {
            error ("%s", e.message);
        }
    }

    // The same rule as the model service
    public void follows_the_supplies (void* fixture) {
        // No supplies at all means mains (a desktop)
        assert_false (Scratch.Services.CompletionPolicy.on_battery (sysfs));
        make_supply (sysfs, "BAT0", "Battery", null);
        assert_true (Scratch.Services.CompletionPolicy.on_battery (sysfs));
        make_supply (sysfs, "AC", "Mains", "0");
        assert_true (Scratch.Services.CompletionPolicy.on_battery (sysfs));
        make_supply (sysfs, "AC", "Mains", "1");
        assert_false (Scratch.Services.CompletionPolicy.on_battery (sysfs));
    }

    public void tear_down (void* fixture) {
        foreach (var supply in new string[] { "BAT0", "AC" }) {
            foreach (var file in new string[] { "type", "online" }) {
                FileUtils.unlink (Path.build_filename (sysfs, supply, file));
            }

            DirUtils.remove (Path.build_filename (sysfs, supply));
        }

        DirUtils.remove (sysfs);
    }
}

// The variable is for the whole process, so it is set in a child of its own
void power_can_be_forced () {
    if (Test.subprocess ()) {
        Environment.set_variable ("OCULUS_MODELS_POWER", "battery", true);
        assert_true (Scratch.Services.CompletionPolicy.on_battery ("/nonexistent"));
        Environment.set_variable ("OCULUS_MODELS_POWER", "ac", true);
        assert_false (Scratch.Services.CompletionPolicy.on_battery ("/nonexistent"));
        return;
    }

    Test.trap_subprocess (null, 0, 0);
    Test.trap_assert_passed ();
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/completion/excluded-names", excluded_names);
    Test.add_func ("/completion/suggestions", suggestions);
    Test.add_func ("/completion/blank-context", blank_context);
    Test.add_func ("/completion/window", context_window);
    Test.add_func ("/completion/power-forced", power_can_be_forced);
    var power = new PowerSupplies ();
    var suite = new TestSuite ("power");
    suite.add (new TestCase ("supplies", power.set_up, power.follows_the_supplies, power.tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    return Test.run ();
}
