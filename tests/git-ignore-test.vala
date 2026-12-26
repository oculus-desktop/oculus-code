// The git-ignore rule of inline completions against a real repository (made with the git program). No GUI.
void put_file (string root, string relative, string content) {
    var path = Path.build_filename (root, relative);
    DirUtils.create_with_parents (Path.get_dirname (path), 0755);
    try {
        FileUtils.set_contents (path, content);
    } catch (Error e) {
        error ("%s", e.message);
    }
}

/** A repository with ignore rules at two levels. */
class Repository : Object {
    private File project;
    private Ggit.Repository repo;
    // Set when the case made the folder itself, and so removes it
    private string? made;

    public void set_up (void* fixture) {
        var root = Environment.get_variable ("GIT_IGNORE_TEST_DIR");
        if (root == null) {
            try {
                root = DirUtils.make_tmp ("git-ignore-XXXXXX");
                made = root;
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

        project = File.new_for_path (root);
        try {
            repo = Ggit.Repository.open (project);
        } catch (Error e) {
            error ("open: %s", e.message);
        }
    }

    private bool ignored (File file) {
        return Scratch.Services.CompletionPolicy.is_git_ignored (repo, project, file);
    }

    public void follows_the_rules (void* fixture) {
        foreach (var f in new string[] { "debug.log", "build/out.py", "src/generated.py", "secrets.py" }) {
            Test.message ("%s should be ignored", f);
            assert_true (ignored (project.resolve_relative_path (f)));
        }
        foreach (var f in new string[] { "main.py", "keep.log", "src/app.py", "notes/todo.md" }) {
            Test.message ("%s should be allowed", f);
            assert_false (ignored (project.resolve_relative_path (f)));
        }
    }

    // A file outside the project cannot be placed in the repository: not sent
    public void refuses_outside_files (void* fixture) {
        assert_true (ignored (File.new_for_path ("/etc/hostname")));
    }

    public void tear_down (void* fixture) {
        repo = null;
        if (made != null) {
            try {
                Process.spawn_sync (null, { "rm", "-rf", made }, null, SpawnFlags.SEARCH_PATH, null);
            } catch (Error e) {
                error ("rm: %s", e.message);
            }

            made = null;
        }
    }
}

int main (string[] args) {
    Test.init (ref args);
    Ggit.init ();
    var repository = new Repository ();
    var suite = new TestSuite ("git-ignore");
    suite.add (new TestCase ("rules", repository.set_up, repository.follows_the_rules, repository.tear_down));
    suite.add (new TestCase ("outside", repository.set_up, repository.refuses_outside_files, repository.tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    return Test.run ();
}
