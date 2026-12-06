/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** One language server definition from lsp-servers.json. */
public class Scratch.Plugins.Lsp.ServerSpec : Object {
    public string id;
    public string lsp_id;
    public string command;
    public string[] args;
    public string[] tools;
    public string[] languages;
    /** Shipped inside the Flatpak (so it must run in the sandbox, never through flatpak-spawn --host). */
    public bool bundled = false;

    /**
     * argv that starts the server in the project, on the host when the app may. Resolution order, all in one shell
     * script so it behaves the same as in a terminal: the project's own copy (node_modules/.bin, .venv/bin), the host
     * PATH, then `mise x <tools> -- <command>` (installs the tools on first use, honouring the project's mise.toml).
     */
    public string[] launch_argv (string directory) {
        if (bundled && Environment.find_program_in_path (command) != null) {
            string[] direct = { command };
            foreach (var arg in args) {
                direct += arg;
            }

            return direct;
        }

        string[] argv = {
            "sh", "-c",
            "cmd=$1; tools=$2; shift 2; " +
            "if [ -x \"./node_modules/.bin/$cmd\" ]; then exec \"./node_modules/.bin/$cmd\" \"$@\"; " +
            "elif [ -x \"./.venv/bin/$cmd\" ]; then exec \"./.venv/bin/$cmd\" \"$@\"; " +
            "elif command -v \"$cmd\" >/dev/null 2>&1; then exec \"$cmd\" \"$@\"; " +
            "elif command -v mise >/dev/null 2>&1; then exec mise x $tools -- \"$cmd\" \"$@\"; " +
            "else echo \"$cmd not found and mise is not installed\" >&2; exit 127; fi",
            "oculus-lsp", command, string.joinv (" ", tools)
        };
        foreach (var arg in args) {
            argv += arg;
        }

        if (Scratch.Services.HostExec.available) {
            return Scratch.Services.HostExec.wrap (argv, directory);
        }

        return argv;
    }
}

public class Scratch.Plugins.Lsp.Registry : Object {
    private Gee.ArrayList<ServerSpec> specs = new Gee.ArrayList<ServerSpec> ();

    public Registry (string path) {
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (path);
            var servers = parser.get_root ().get_object ().get_array_member ("servers");
            servers.foreach_element ((array, index, node) => {
                var o = node.get_object ();
                var spec = new ServerSpec () {
                    id = o.get_string_member ("id"),
                    lsp_id = o.get_string_member ("lsp_id"),
                    command = o.get_string_member ("command")
                };
                spec.args = strings (o.get_array_member ("args"));
                spec.tools = strings (o.get_array_member ("tools"));
                spec.languages = strings (o.get_array_member ("languages"));
                spec.bundled = o.has_member ("bundled") && o.get_boolean_member ("bundled");
                specs.add (spec);
            });
        } catch (Error e) {
            warning ("Could not read %s: %s", path, e.message);
        }
    }

    private static string[] strings (Json.Array array) {
        string[] result = {};
        array.foreach_element ((a, i, n) => {
            result += n.get_string ();
        });
        return result;
    }

    /** The LSP `languageId` for a GtkSourceView language id. */
    public static string lsp_language (ServerSpec spec, string language_id, string basename) {
        switch (language_id) {
            case "js":
            case "javascript": return "javascript";
            case "jsx": return "javascriptreact";
            case "typescript-jsx": return "typescriptreact";
            case "c":
            case "chdr":
            case "objc": return "c";
            case "cpp":
            case "cpphdr": return "cpp";
            case "rubyonrails": return "ruby";
            case "c-sharp": return "csharp";
            default: return spec.lsp_id;
        }
    }

    /** The server for a GtkSourceView language id (or, failing that, a file name). */
    public ServerSpec? for_language (string language_id, string basename) {
        var id = language_id;
        if (id == "") {
            // Languages GtkSourceView does not know
            if (basename.has_suffix (".toml")) {
                id = "toml";
            } else if (basename.has_suffix (".zig")) {
                id = "zig";
            } else if (basename.has_suffix (".tf") || basename.has_suffix (".hcl")) {
                id = "terraform";
            }
        }

        foreach (var spec in specs) {
            foreach (var language in spec.languages) {
                if (language == id) {
                    return spec;
                }
            }
        }

        return null;
    }
}
