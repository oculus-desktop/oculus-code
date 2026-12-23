// What inline completions may send (src/Services/CompletionPolicy.vala). No GUI.
int failures = 0;

void check (bool ok, string what) {
    if (!ok) {
        stderr.printf ("FAIL: %s\n", what);
        failures++;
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

    check (Scratch.Services.CompletionPolicy.first_line ("a = 1\nb = 2") == "a = 1", "first line of two");
    check (Scratch.Services.CompletionPolicy.first_line ("return n   ") == "return n", "trailing space dropped");
    check (Scratch.Services.CompletionPolicy.first_line ("\nrest") == "", "an answer that starts with a new line is empty");

    // The window is cut around the cursor and counts characters, not bytes
    var text = string.nfill (3000, 'a') + "é" + string.nfill (3000, 'b');
    string prefix, suffix;
    Scratch.Services.CompletionPolicy.window (text, 3001, out prefix, out suffix);
    check (prefix.char_count () == Scratch.Services.CompletionPolicy.PREFIX_CHARS, "prefix is %d characters".printf (prefix.char_count ()));
    check (prefix.has_suffix ("é"), "prefix ends at the cursor");
    check (suffix.char_count () == Scratch.Services.CompletionPolicy.SUFFIX_CHARS && suffix.has_prefix ("b"), "suffix is cut");
    Scratch.Services.CompletionPolicy.window ("short", 2, out prefix, out suffix);
    check (prefix == "sh" && suffix == "ort", "a short document is whole");

    if (failures == 0) {
        print ("OK\n");
    }
    return failures == 0 ? 0 : 1;
}
