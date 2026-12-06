/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** One runnable thing in a project: a command line for the host shell, shown as "group: label". */
public class Scratch.Plugins.Tasks.Task : Object {
    public string group { get; construct; }
    public string label { get; construct; }
    public string command { get; construct; }

    public Task (string group, string label, string command) {
        Object (group: group, label: label, command: command);
    }

    public string title {
        owned get { return "%s: %s".printf (group, label); }
    }
}

/**
 * Project detection by marker files. Every provider only reads files (no subprocesses, so listing is instant and the
 * parsers are unit-testable); the commands it returns run in the host shell, where mise provides missing toolchains.
 */
namespace Scratch.Plugins.Tasks.Providers {
    private string? read (string root, string relative) {
        string contents;
        try {
            if (FileUtils.get_contents (Path.build_filename (root, relative), out contents)) {
                return contents;
            }
        } catch (Error e) {
            // Missing file: not this kind of project
        }

        return null;
    }

    private bool exists (string root, string relative) {
        return FileUtils.test (Path.build_filename (root, relative), FileTest.EXISTS);
    }

    private string[] children (string root, string relative) {
        string[] names = {};
        try {
            var dir = Dir.open (Path.build_filename (root, relative));
            string? name;
            while ((name = dir.read_name ()) != null) {
                names += name;
            }
        } catch (Error e) {
            // Missing directory
        }

        return names;
    }

    private bool any_with_suffix (string root, string suffix) {
        foreach (var name in children (root, "")) {
            if (name.has_suffix (suffix)) {
                return true;
            }
        }

        return false;
    }

    /** Shell quoting only when needed, so the palette shows `just deploy`, not `just 'deploy'`. */
    private string quote (string s) {
        if (Regex.match_simple ("^[A-Za-z0-9_./:@%+=-]+$", s)) {
            return s;
        }

        return Shell.quote (s);
    }

    private string[] matches (string text, string pattern, int group = 1) {
        string[] found = {};
        try {
            var regex = new Regex (pattern, RegexCompileFlags.MULTILINE);
            MatchInfo info;
            regex.match (text, 0, out info);
            while (info.matches ()) {
                found += info.fetch (group);
                info.next ();
            }
        } catch (RegexError e) {
            warning ("%s", e.message);
        }

        return found;
    }

    /** Lines of a TOML section body, `[name]` (or `[name.sub]` when prefix is true) until the next header. */
    private string toml_section (string text, string name) {
        var sb = new StringBuilder ();
        bool inside = false;
        foreach (var line in text.split ("\n")) {
            var l = line.strip ();
            if (l.has_prefix ("[")) {
                inside = l == "[%s]".printf (name);
                continue;
            }

            if (inside) {
                sb.append (l).append ("\n");
            }
        }

        return sb.str;
    }

    public void dotnet (string root, Gee.List<Task> tasks) {
        if (!(any_with_suffix (root, ".sln") || any_with_suffix (root, ".slnx") || any_with_suffix (root, ".csproj") ||
              any_with_suffix (root, ".fsproj") || exists (root, "global.json"))) {
            return;
        }

        foreach (var verb in new string[] { "build", "run", "test", "watch run", "restore", "format" }) {
            tasks.add (new Task (".NET", verb, "dotnet " + verb));
        }

        // launchSettings.json profiles, for the project in the root or one level down
        var candidates = new string[] { "Properties/launchSettings.json" };
        foreach (var child in children (root, "")) {
            candidates += Path.build_filename (child, "Properties", "launchSettings.json");
        }

        foreach (var relative in candidates) {
            var text = read (root, relative);
            if (text == null) {
                continue;
            }

            try {
                var parser = new Json.Parser ();
                parser.load_from_data (text);
                var profiles = parser.get_root ().get_object ().get_object_member ("profiles");
                var project_dir = Path.get_dirname (Path.get_dirname (relative));
                foreach (var name in profiles.get_members ()) {
                    var prefix = project_dir == "." ? "dotnet run" : "dotnet run --project %s".printf (quote (project_dir));
                    tasks.add (new Task (".NET", "run profile " + name, "%s --launch-profile %s".printf (prefix, quote (name))));
                }
            } catch (Error e) {
                debug ("Could not read %s: %s", relative, e.message);
            }
        }
    }

    public void maven (string root, Gee.List<Task> tasks) {
        var pom = read (root, "pom.xml");
        if (pom == null) {
            return;
        }

        var mvn = exists (root, "mvnw") ? "./mvnw" : "mvn";
        foreach (var goal in new string[] { "compile", "test", "package", "verify", "clean install" }) {
            tasks.add (new Task ("Maven", goal, "%s %s".printf (mvn, goal)));
        }

        if (pom.contains ("spring-boot-maven-plugin")) {
            tasks.add (new Task ("Maven", "spring-boot:run", mvn + " spring-boot:run"));
        }
    }

    public void gradle (string root, Gee.List<Task> tasks) {
        var script = read (root, "build.gradle.kts") ?? read (root, "build.gradle");
        if (script == null) {
            return;
        }

        var gradle = exists (root, "gradlew") ? "./gradlew" : "gradle";
        foreach (var name in new string[] { "build", "test", "clean", "check" }) {
            tasks.add (new Task ("Gradle", name, "%s %s".printf (gradle, name)));
        }

        if (script.contains ("application") || script.contains ("bootRun")) {
            tasks.add (new Task ("Gradle", script.contains ("org.springframework.boot") ? "bootRun" : "run",
                                  "%s %s".printf (gradle, script.contains ("org.springframework.boot") ? "bootRun" : "run")));
        }

        // Custom tasks: tasks.register("x") / task("x") / task x
        var seen = new Gee.HashSet<string> ();
        foreach (var pattern in new string[] { "tasks\\.register(?:<[^>]*>)?\\(\\s*[\"']([\\w.-]+)[\"']", "^\\s*task\\s*\\(?\\s*[\"']?([\\w.-]+)" }) {
            foreach (var name in matches (script, pattern)) {
                if (seen.add (name)) {
                    tasks.add (new Task ("Gradle", name, "%s %s".printf (gradle, name)));
                }
            }
        }
    }

    public void python (string root, Gee.List<Task> tasks) {
        var pyproject = read (root, "pyproject.toml");
        var uses_uv = exists (root, "uv.lock") || (pyproject != null && pyproject.contains ("[tool.uv"));
        if (pyproject != null && (uses_uv || pyproject.contains ("[project]"))) {
            if (uses_uv || !exists (root, "poetry.lock")) {
                tasks.add (new Task ("Python", "sync", "uv sync"));
                tasks.add (new Task ("Python", "pytest", "uv run pytest"));
                foreach (var line in toml_section (pyproject, "project.scripts").split ("\n")) {
                    var eq = line.index_of ("=");
                    if (eq > 0) {
                        var name = line.substring (0, eq).strip ().replace ("\"", "");
                        tasks.add (new Task ("Python", "script " + name, "uv run " + quote (name)));
                    }
                }
            }
        } else if (exists (root, "requirements.txt")) {
            tasks.add (new Task ("Python", "install requirements", "python -m venv .venv && .venv/bin/pip install -r requirements.txt"));
            tasks.add (new Task ("Python", "pytest", ".venv/bin/python -m pytest"));
        }
    }

    public void ruby (string root, Gee.List<Task> tasks) {
        var gemfile = read (root, "Gemfile");
        if (gemfile == null) {
            return;
        }

        tasks.add (new Task ("Ruby", "bundle install", "bundle install"));
        tasks.add (new Task ("Ruby", "rake", "bundle exec rake"));
        if (exists (root, "bin/rails")) {
            tasks.add (new Task ("Rails", "server", exists (root, "bin/dev") ? "bin/dev" : "bin/rails server"));
            tasks.add (new Task ("Rails", "console", "bin/rails console"));
            tasks.add (new Task ("Rails", "test", "bin/rails test"));
            tasks.add (new Task ("Rails", "db:migrate", "bin/rails db:migrate"));
        }

        if (exists (root, "spec") || exists (root, ".rspec")) {
            tasks.add (new Task ("Ruby", "rspec", "bundle exec rspec"));
        }
    }

    public void rust (string root, Gee.List<Task> tasks) {
        var cargo = read (root, "Cargo.toml");
        if (cargo == null) {
            return;
        }

        foreach (var verb in new string[] { "build", "run", "test", "clippy", "fmt", "check" }) {
            tasks.add (new Task ("Cargo", verb, "cargo " + verb));
        }

        var bins = new Gee.TreeSet<string> ();
        foreach (var name in matches (cargo, "^\\[\\[bin\\]\\]\\s*\\nname\\s*=\\s*\"([^\"]+)\"")) {
            bins.add (name);
        }

        foreach (var file in children (root, "src/bin")) {
            if (file.has_suffix (".rs")) {
                bins.add (file.substring (0, file.length - 3));
            }
        }

        foreach (var name in bins) {
            tasks.add (new Task ("Cargo", "run --bin " + name, "cargo run --bin " + quote (name)));
        }

        foreach (var file in children (root, "examples")) {
            if (file.has_suffix (".rs")) {
                var name = file.substring (0, file.length - 3);
                tasks.add (new Task ("Cargo", "run --example " + name, "cargo run --example " + quote (name)));
            }
        }
    }

    public void golang (string root, Gee.List<Task> tasks) {
        if (!exists (root, "go.mod")) {
            return;
        }

        tasks.add (new Task ("Go", "build", "go build ./..."));
        tasks.add (new Task ("Go", "run", "go run ."));
        tasks.add (new Task ("Go", "test", "go test ./..."));
        tasks.add (new Task ("Go", "vet", "go vet ./..."));
        foreach (var name in children (root, "cmd")) {
            if (FileUtils.test (Path.build_filename (root, "cmd", name), FileTest.IS_DIR)) {
                tasks.add (new Task ("Go", "run ./cmd/" + name, "go run " + quote ("./cmd/" + name)));
            }
        }
    }

    public void mise (string root, Gee.List<Task> tasks) {
        foreach (var file in new string[] { "mise.toml", ".mise.toml" }) {
            var text = read (root, file);
            if (text == null) {
                continue;
            }

            var seen = new Gee.HashSet<string> ();
            foreach (var name in matches (text, "^\\[tasks\\.\"?([^\\]\"]+)\"?\\]")) {
                if (seen.add (name)) {
                    tasks.add (new Task ("mise", name, "mise run " + quote (name)));
                }
            }

            // Inline form: [tasks]\nname = "command"
            foreach (var line in toml_section (text, "tasks").split ("\n")) {
                var eq = line.index_of ("=");
                if (eq > 0) {
                    var name = line.substring (0, eq).strip ().replace ("\"", "");
                    if (seen.add (name)) {
                        tasks.add (new Task ("mise", name, "mise run " + quote (name)));
                    }
                }
            }

            return;
        }
    }

    public void just (string root, Gee.List<Task> tasks) {
        var text = read (root, "justfile") ?? read (root, "Justfile");
        if (text == null) {
            return;
        }

        var seen = new Gee.HashSet<string> ();
        foreach (var name in matches (text, "^@?([a-zA-Z_][\\w-]*)[^:=\\n]*:(?!=)")) {
            if (seen.add (name)) {
                tasks.add (new Task ("just", name, "just " + quote (name)));
            }
        }
    }

    public void make (string root, Gee.List<Task> tasks) {
        var text = read (root, "Makefile") ?? read (root, "makefile") ?? read (root, "GNUmakefile");
        if (text == null) {
            return;
        }

        var seen = new Gee.HashSet<string> ();
        foreach (var name in matches (text, "^([a-zA-Z0-9][\\w.-]*)\\s*:(?!=)")) {
            if (seen.add (name) && !name.has_prefix (".")) {
                tasks.add (new Task ("make", name, "make " + quote (name)));
            }
        }
    }

    public void npm (string root, Gee.List<Task> tasks) {
        var text = read (root, "package.json");
        if (text == null) {
            return;
        }

        string runner = "npm run";
        if (exists (root, "bun.lock") || exists (root, "bun.lockb")) {
            runner = "bun run";
        } else if (exists (root, "pnpm-lock.yaml")) {
            runner = "pnpm run";
        } else if (exists (root, "yarn.lock")) {
            runner = "yarn run";
        }

        try {
            var parser = new Json.Parser ();
            parser.load_from_data (text);
            var scripts = parser.get_root ().get_object ().get_object_member ("scripts");
            foreach (var name in scripts.get_members ()) {
                tasks.add (new Task (runner.split (" ")[0], name, "%s %s".printf (runner, quote (name))));
            }
        } catch (Error e) {
            debug ("package.json: %s", e.message);
        }
    }

    public void devcontainer (string root, Gee.List<Task> tasks) {
        var text = read (root, ".devcontainer/devcontainer.json") ?? read (root, ".devcontainer.json");
        if (text == null) {
            return;
        }

        // devcontainer.json allows comments: only the image name is needed
        var image = matches (text, "\"image\"\\s*:\\s*\"([^\"]+)\"");
        if (image.length > 0) {
            tasks.add (new Task ("Dev container", "shell in " + image[0],
                                  "podman run --rm -it -v \"$PWD\":/workspace:Z -w /workspace %s bash".printf (quote (image[0]))));
        }
    }

    /** Every task of the project at `root`, most specific ecosystems first. */
    public Gee.List<Task> detect (string root) {
        var tasks = new Gee.ArrayList<Task> ();
        dotnet (root, tasks);
        maven (root, tasks);
        gradle (root, tasks);
        python (root, tasks);
        ruby (root, tasks);
        rust (root, tasks);
        golang (root, tasks);
        mise (root, tasks);
        just (root, tasks);
        make (root, tasks);
        npm (root, tasks);
        devcontainer (root, tasks);
        return tasks;
    }
}
