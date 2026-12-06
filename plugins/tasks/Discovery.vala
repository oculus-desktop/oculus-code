/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * Task discovery that needs the build tool itself (`gradle tasks`, `cargo metadata`, ...). It runs on the host, in the
 * background, so mise-provided toolchains apply; the palette shows the file-based tasks first and adds these when they
 * arrive. Results are cached per project until its marker files change.
 */
public class Scratch.Plugins.Tasks.Discovery : Object {
    private Gee.HashMap<string, Gee.List<Task>> cache = new Gee.HashMap<string, Gee.List<Task>> ();

    private static int64 stamp (string root, string[] markers) {
        int64 newest = 0;
        foreach (var name in markers) {
            try {
                var info = File.new_for_path (Path.build_filename (root, name)).query_info ("time::modified", FileQueryInfoFlags.NONE);
                newest = int64.max (newest, info.get_modification_date_time ().to_unix ());
            } catch (Error e) {
                // Marker absent
            }
        }

        return newest;
    }

    private static async string? run (string root, string[] command, uint timeout_seconds) {
        string[] argv = command;
        if (Scratch.Services.HostExec.available) {
            argv = Scratch.Services.HostExec.wrap (command, root);
        }

        try {
            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            launcher.set_cwd (root);
            var process = launcher.spawnv (argv);
            uint timeout = Timeout.add_seconds (timeout_seconds, () => {
                process.force_exit ();
                return Source.REMOVE;
            });
            string? stdout_text;
            yield process.communicate_utf8_async (null, null, out stdout_text, null);
            Source.remove (timeout);
            return process.get_successful () ? stdout_text : null;
        } catch (Error e) {
            debug ("%s: %s", command[0], e.message);
            return null;
        }
    }

    /** Tasks the tools report for `root` (empty when nothing applies or the tool is missing). */
    public async Gee.List<Task> discover (string root) {
        var key_stamp = stamp (root, { "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts", "Cargo.toml",
                                       "Cargo.lock", "go.mod", "Rakefile", "Gemfile", "global.json" });
        var key = "%s@%lld".printf (root, key_stamp);
        if (cache.has_key (key)) {
            return cache[key];
        }

        var found = new Gee.ArrayList<Task> ();
        int outstanding = 0;
        SourceFunc continuation = discover.callback;
        bool dispatched = false;

        void launch (string[] command, uint timeout, owned Func<string> parse) {
            outstanding++;
            run.begin (root, command, timeout, (obj, res) => {
                var output = run.end (res);
                if (output != null) {
                    parse (output);
                }

                outstanding--;
                if (outstanding == 0 && dispatched) {
                    continuation ();
                }
            });
        }

        if (FileUtils.test (Path.build_filename (root, "build.gradle"), FileTest.EXISTS) ||
            FileUtils.test (Path.build_filename (root, "build.gradle.kts"), FileTest.EXISTS)) {
            var gradle = FileUtils.test (Path.build_filename (root, "gradlew"), FileTest.EXISTS) ? "./gradlew" : "gradle";
            launch ({ gradle, "tasks", "--all", "--console=plain", "-q" }, 180, (output) => {
                found.add_all (Parsers.gradle (output, gradle));
            });
        }

        if (FileUtils.test (Path.build_filename (root, "Cargo.toml"), FileTest.EXISTS)) {
            launch ({ "cargo", "metadata", "--no-deps", "--format-version", "1" }, 60, (output) => {
                found.add_all (Parsers.cargo (output));
            });
        }

        if (FileUtils.test (Path.build_filename (root, "go.mod"), FileTest.EXISTS)) {
            launch ({ "go", "list", "-f", "{{.Name}} {{.Dir}}", "./..." }, 60, (output) => {
                found.add_all (Parsers.golang (output, root));
            });
        }

        if (FileUtils.test (Path.build_filename (root, "Rakefile"), FileTest.EXISTS) &&
            FileUtils.test (Path.build_filename (root, "Gemfile"), FileTest.EXISTS)) {
            launch ({ "bundle", "exec", "rake", "-T" }, 60, (output) => {
                found.add_all (Parsers.rake (output));
            });
        }

        // Test discovery builds the project, so it is the slowest: it only runs for a solution/project in the root
        foreach (var name in new string[] { "global.json" }) {
            if (FileUtils.test (Path.build_filename (root, name), FileTest.EXISTS) || has_dotnet_project (root)) {
                launch ({ "dotnet", "test", "--list-tests", "--nologo" }, 240, (output) => {
                    found.add_all (Parsers.dotnet_tests (output));
                });
                break;
            }
        }

        dispatched = true;
        if (outstanding > 0) {
            yield;
        }

        cache[key] = found;
        return found;
    }

    private static bool has_dotnet_project (string root) {
        try {
            var dir = Dir.open (root);
            string? name;
            while ((name = dir.read_name ()) != null) {
                if (name.has_suffix (".sln") || name.has_suffix (".slnx") || name.has_suffix (".csproj") || name.has_suffix (".fsproj")) {
                    return true;
                }
            }
        } catch (Error e) {
            // Unreadable directory
        }

        return false;
    }
}
