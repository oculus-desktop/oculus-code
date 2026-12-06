/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * A JSON-RPC 2.0 client for one language server process (stdio, "Content-Length" framing, as the Language Server
 * Protocol specifies). Requests are async; notifications from the server are re-emitted as signals.
 */
public class Scratch.Plugins.Lsp.RpcClient : Object {
    private class Pending {
        public SourceFunc? continuation;
        public Json.Node? result = null;
        public string? error = null;
        public uint timeout_id = 0;
    }

    public signal void notification (string method, Json.Node? params);
    public signal void exited ();
    /** The server asked us to apply a WorkspaceEdit (workspace/applyEdit). */
    public signal void edit_requested (Json.Node edit);

    public bool running { get; private set; default = false; }

    private Subprocess? process;
    private OutputStream? to_server;
    private DataInputStream? from_server;
    private int next_id = 1;
    private Gee.HashMap<int, Pending> pending = new Gee.HashMap<int, Pending> ();

    /** Start the server. `argv` must be NULL-terminated (build it with +=). */
    public bool start (string[] argv, string? directory = null) {
        try {
            var launcher = new SubprocessLauncher (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            if (directory != null) {
                launcher.set_cwd (directory);
            }

            process = launcher.spawnv (argv);
        } catch (Error e) {
            warning ("Could not start language server: %s", e.message);
            return false;
        }

        to_server = process.get_stdin_pipe ();
        from_server = new DataInputStream (process.get_stdout_pipe ());
        from_server.set_newline_type (DataStreamNewlineType.ANY);
        running = true;
        read_loop.begin ();
        process.wait_async.begin (null, () => {
            running = false;
            fail_all ("language server exited");
            exited ();
        });

        return true;
    }

    public void stop () {
        if (process != null && running) {
            process.force_exit ();
        }
    }

    private void fail_all (string reason) {
        foreach (var entry in pending.entries.to_array ()) {
            var p = entry.value;
            p.error = reason;
            if (p.timeout_id != 0) {
                Source.remove (p.timeout_id);
            }

            if (p.continuation != null) {
                var c = (owned) p.continuation;
                c ();
            }
        }

        pending.clear ();
    }

    private async void read_loop () {
        while (running) {
            try {
                int length = -1;
                while (true) {
                    var line = yield from_server.read_line_async ();
                    if (line == null) {
                        return;
                    }

                    if (line == "") {
                        break;
                    }

                    if (line.down ().has_prefix ("content-length:")) {
                        length = int.parse (line.substring (line.index_of_char (':') + 1).strip ());
                    }
                }

                if (length < 0) {
                    continue;
                }

                var buffer = new uint8[length + 1];
                size_t done = 0;
                yield from_server.read_all_async (buffer[0:length], Priority.DEFAULT, null, out done);
                if ((int) done < length) {
                    return;
                }

                buffer[length] = 0;
                handle_message ((string) buffer);
            } catch (Error e) {
                debug ("language server read ended: %s", e.message);
                return;
            }
        }
    }

    private void handle_message (string text) {
        var parser = new Json.Parser ();
        try {
            parser.load_from_data (text);
        } catch (Error e) {
            warning ("Invalid JSON from language server: %s", e.message);
            return;
        }

        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
            return;
        }

        var obj = root.get_object ();
        if (obj.has_member ("method")) {
            var method = obj.get_string_member ("method");
            var params = obj.has_member ("params") ? obj.get_member ("params").copy () : null;
            if (obj.has_member ("id")) {
                // A request from the server (progress creation, dynamic registration, configuration): answer with an
                // empty result so it does not wait on us
                if (method == "workspace/applyEdit" && params != null && params.get_object ().has_member ("edit")) {
                    edit_requested (params.get_object ().get_member ("edit").copy ());
                    var applied = new Json.Object ();
                    applied.set_boolean_member ("applied", true);
                    respond (obj.get_member ("id"), new Json.Node.alloc ().init_object (applied));
                } else {
                    respond (obj.get_member ("id"), method == "workspace/configuration" ? new Json.Node.alloc ().init_array (new Json.Array ()) : null);
                }
            } else {
                notification (method, params);
            }

            return;
        }

        if (obj.has_member ("id") && obj.get_member ("id").get_node_type () == Json.NodeType.VALUE) {
            int id = (int) obj.get_int_member ("id");
            Pending? p;
            if (pending.unset (id, out p) && p != null) {
                if (p.timeout_id != 0) {
                    Source.remove (p.timeout_id);
                }

                if (obj.has_member ("error")) {
                    var err = obj.get_member ("error");
                    p.error = err.get_node_type () == Json.NodeType.OBJECT && err.get_object ().has_member ("message") ?
                        err.get_object ().get_string_member ("message") : "error";
                } else if (obj.has_member ("result")) {
                    p.result = obj.get_member ("result").copy ();
                }

                if (p.continuation != null) {
                    var c = (owned) p.continuation;
                    c ();
                }
            }
        }
    }

    private void send (Json.Object message) {
        if (!running || to_server == null) {
            return;
        }

        message.set_string_member ("jsonrpc", "2.0");
        var node = new Json.Node.alloc ().init_object (message);
        var generator = new Json.Generator ();
        generator.set_root (node);
        var body = generator.to_data (null);
        var header = "Content-Length: %d\r\n\r\n".printf (body.length);
        try {
            to_server.write_all (header.data, null);
            to_server.write_all (body.data, null);
            to_server.flush ();
        } catch (Error e) {
            debug ("write to language server failed: %s", e.message);
        }
    }

    private void respond (Json.Node id, Json.Node? result) {
        var message = new Json.Object ();
        message.set_member ("id", id.copy ());
        message.set_member ("result", result ?? new Json.Node (Json.NodeType.NULL));
        send (message);
    }

    public void notify_server (string method, Json.Node? params = null) {
        var message = new Json.Object ();
        message.set_string_member ("method", method);
        if (params != null) {
            message.set_member ("params", params);
        }

        send (message);
    }

    /** Send a request and wait for the response. Returns null on error or timeout (see `error`). */
    public async Json.Node? request (string method, Json.Node? params, uint timeout_seconds = 30, out string? error = null) {
        error = null;
        if (!running) {
            error = "language server is not running";
            return null;
        }

        var id = next_id++;
        var p = new Pending ();
        pending[id] = p;
        p.continuation = request.callback;
        p.timeout_id = Timeout.add_seconds (timeout_seconds, () => {
            p.timeout_id = 0;
            if (pending.unset (id) && p.continuation != null) {
                p.error = "timeout";
                var c = (owned) p.continuation;
                c ();
            }

            return Source.REMOVE;
        });

        var message = new Json.Object ();
        message.set_int_member ("id", id);
        message.set_string_member ("method", method);
        if (params != null) {
            message.set_member ("params", params);
        }

        send (message);
        yield;
        error = p.error;
        return p.result;
    }
}
