/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** Parsers for the output of the build tools' own task listings (see Discovery.vala). Pure functions, unit-tested. */
namespace Scratch.Plugins.Tasks.Parsers {
    /** `gradle tasks --all --console=plain`: lines like `build - Assembles and tests this project.` */
    public Gee.List<Task> gradle (string output, string gradle_command) {
        var tasks = new Gee.ArrayList<Task> ();
        var seen = new Gee.HashSet<string> ();
        foreach (var line in output.split ("\n")) {
            try {
                var regex = new Regex ("^([a-zA-Z][\\w:.-]*)( - .*)?$");
                MatchInfo info;
                if (regex.match (line, 0, out info) && info.fetch (2) != null && seen.add (info.fetch (1))) {
                    tasks.add (new Task ("Gradle", info.fetch (1), "%s %s".printf (gradle_command, info.fetch (1))));
                }
            } catch (RegexError e) {
                warning ("%s", e.message);
            }
        }

        return tasks;
    }

    /** `cargo metadata --no-deps --format-version 1`: bin, example, test and bench targets. */
    public Gee.List<Task> cargo (string output) {
        var tasks = new Gee.ArrayList<Task> ();
        try {
            var parser = new Json.Parser ();
            parser.load_from_data (output);
            parser.get_root ().get_object ().get_array_member ("packages").foreach_element ((a, i, p) => {
                p.get_object ().get_array_member ("targets").foreach_element ((b, j, t) => {
                    var target = t.get_object ();
                    var name = target.get_string_member ("name");
                    var kind = target.get_array_member ("kind").get_string_element (0);
                    switch (kind) {
                        case "bin":
                            tasks.add (new Task ("Cargo", "run --bin " + name, "cargo run --bin " + name));
                            break;
                        case "example":
                            tasks.add (new Task ("Cargo", "run --example " + name, "cargo run --example " + name));
                            break;
                        case "test":
                            tasks.add (new Task ("Cargo", "test --test " + name, "cargo test --test " + name));
                            break;
                        case "bench":
                            tasks.add (new Task ("Cargo", "bench --bench " + name, "cargo bench --bench " + name));
                            break;
                    }
                });
            });
        } catch (Error e) {
            debug ("cargo metadata: %s", e.message);
        }

        return tasks;
    }

    /** `go list -f '{{.Name}} {{.Dir}}' ./...`: every `main` package gets a run task (path relative to `root`). */
    public Gee.List<Task> golang (string output, string root) {
        var tasks = new Gee.ArrayList<Task> ();
        foreach (var line in output.split ("\n")) {
            var parts = line.strip ().split (" ", 2);
            if (parts.length == 2 && parts[0] == "main") {
                var relative = parts[1] == root ? "." : (parts[1].has_prefix (root + "/") ? "./" + parts[1].substring (root.length + 1) : parts[1]);
                tasks.add (new Task ("Go", "run " + relative, "go run " + Providers.quote (relative)));
            }
        }

        return tasks;
    }

    /** `dotnet test --list-tests`: names listed after "The following Tests are available:". */
    public Gee.List<Task> dotnet_tests (string output) {
        var tasks = new Gee.ArrayList<Task> ();
        bool listing = false;
        foreach (var line in output.split ("\n")) {
            if (line.contains ("The following Tests are available")) {
                listing = true;
            } else if (listing && line.has_prefix ("    ")) {
                var name = line.strip ();
                // Parameterised tests list as Name(args): filter on the method name
                var method = name.split ("(")[0];
                tasks.add (new Task (".NET", "test " + method, "dotnet test --filter %s".printf (Providers.quote ("FullyQualifiedName~" + method))));
            } else if (listing && line.strip () != "") {
                listing = false;
            }
        }

        return tasks;
    }

    /** `bundle exec rake -T`: lines like `rake db:migrate  # Migrate the database`. */
    public Gee.List<Task> rake (string output) {
        var tasks = new Gee.ArrayList<Task> ();
        foreach (var line in output.split ("\n")) {
            if (line.has_prefix ("rake ")) {
                var name = line.substring (5).split (" ")[0].split ("[")[0];
                if (name != "") {
                    tasks.add (new Task ("Rake", name, "bundle exec rake " + Providers.quote (name)));
                }
            }
        }

        return tasks;
    }
}
