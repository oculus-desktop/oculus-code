// The git-ignore rule of inline completions against a real repository (made with the git program). No GUI.
int failures = 0;

void check (bool ok, string what) {
    if (!ok) {
        stderr.printf ("FAIL: %s\n", what);
        failures++;
    }
}

void put_file (string root, string relative, string content) {
    var path = Path.build_filename (root, relative);
    DirUtils.create_with_parents (Path.get_dirname (path), 0755);
    try {
        FileUtils.set_contents (path, content);
    } catch (Error e) {
        error ("%s", e.message);
    }
}

int main () {
    var root = Environment.get_variable ("GIT_IGNORE_TEST_DIR");
    if (root == null) {
        try {
            root = DirUtils.make_tmp ("git-ignore-XXXXXX");
        } catch (Error e) {
            error ("%s", e.message);
        }
    }
    try {
        Process.spawn_sync (root, { "git", "init", "-q", "." }, null, SpawnFlags.SEARCH_PATH, null);
    } catch (Error e) {
        error ("git init: %s", e.message);
    }
    put_file (root, ".gitignore", "*.log\nbuild/\nsecrets.py\n!keep.log\n");
    put_file (root, "src/.gitignore", "generated.py\n");
    foreach (var f in new string[] { "main.py", "debug.log", "keep.log", "build/out.py", "src/generated.py", "src/app.py", "secrets.py", "notes/todo.md" }) {
        put_file (root, f, "x = 1\n");
    }

    Ggit.init ();
    var project = File.new_for_path (root);
    Ggit.Repository repo;
    try {
        repo = Ggit.Repository.open (project);
    } catch (Error e) {
        error ("open: %s", e.message);
    }

    var expect_ignored = new string[] { "debug.log", "build/out.py", "src/generated.py", "secrets.py" };
    var expect_sent = new string[] { "main.py", "keep.log", "src/app.py", "notes/todo.md" };
    foreach (var f in expect_ignored) {
        check (Scratch.Services.CompletionPolicy.is_git_ignored (repo, project, project.resolve_relative_path (f)), f + " should be ignored");
    }
    foreach (var f in expect_sent) {
        check (!Scratch.Services.CompletionPolicy.is_git_ignored (repo, project, project.resolve_relative_path (f)), f + " should be allowed");
    }
    // A file outside the project cannot be placed in the repository: not sent
    check (Scratch.Services.CompletionPolicy.is_git_ignored (repo, project, File.new_for_path ("/etc/hostname")), "a file outside the project is not sent");

    if (failures == 0) {
        print ("OK\n");
    }
    return failures == 0 ? 0 : 1;
}
