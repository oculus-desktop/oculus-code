/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** One running language server for one project root. */
public class Scratch.Plugins.Lsp.Session : Object {
    public signal void diagnostics (string uri, Json.Array list);
    public signal void ended ();

    public ServerSpec spec { get; construct; }
    public string root { get; construct; }
    public RpcClient client { get; private set; default = new RpcClient (); }
    public bool ready { get; private set; default = false; }
    public bool failed { get; private set; default = false; }
    public string trigger_characters { get; private set; default = ""; }
    public string signature_triggers { get; private set; default = "(,"; }
    public bool can_rename { get; private set; default = false; }
    public bool can_code_action { get; private set; default = false; }
    public bool can_format { get; private set; default = false; }
    public bool can_symbols { get; private set; default = false; }
    public int open_documents = 0;
    public uint shutdown_timeout = 0;

    private bool starting = false;
    private class Waiter {
        public SourceFunc func;
        public Waiter (owned SourceFunc f) {
            func = (owned) f;
        }
    }

    private Gee.ArrayList<Waiter> waiters = new Gee.ArrayList<Waiter> ();

    public Session (ServerSpec spec, string root) {
        Object (spec: spec, root: root);
    }

    /** Start (once) and run the initialize handshake; resumes every caller when the server is ready or failed. */
    public async bool ensure_ready () {
        if (ready || failed) {
            return ready;
        }

        if (starting) {
            waiters.add (new Waiter (ensure_ready.callback));
            yield;
            return ready;
        }

        starting = true;
        var notification_id = "lsp-start-%s".printf (spec.id);
        // First use may install the server with mise, which takes a while: say so once
        uint notice = 0;
        notice = Timeout.add_seconds (3, () => {
            notice = 0;
            var app = GLib.Application.get_default ();
            if (app != null) {
                var n = new Notification (_("Starting the %s language server").printf (spec.id));
                n.set_body (_("It is installed on first use and may take a minute."));
                app.send_notification (notification_id, n);
            }

            return Source.REMOVE;
        });

        client.notification.connect (on_notification);
        client.exited.connect (() => {
            ready = false;
            failed = true;
            ended ();
        });

        failed = !client.start (spec.launch_argv (root), root) || !(yield initialize ());
        ready = !failed;
        if (failed) {
            client.stop ();
        }

        if (notice != 0) {
            Source.remove (notice);
        } else {
            var app = GLib.Application.get_default ();
            if (app != null) {
                app.withdraw_notification (notification_id);
            }
        }

        starting = false;
        var resume = waiters;
        waiters = new Gee.ArrayList<Waiter> ();
        foreach (var w in resume) {
            w.func ();
        }

        return ready;
    }

    private async bool initialize () {
        var params = new Json.Object ();
        params.set_int_member ("processId", (int64) Posix.getpid ());
        var root_uri = File.new_for_path (root).get_uri ();
        params.set_string_member ("rootUri", root_uri);
        var folder = new Json.Object ();
        folder.set_string_member ("uri", root_uri);
        folder.set_string_member ("name", Path.get_basename (root));
        var folders = new Json.Array ();
        folders.add_object_element (folder);
        params.set_array_member ("workspaceFolders", folders);
        params.set_object_member ("capabilities", capabilities ());
        var info = new Json.Object ();
        info.set_string_member ("name", "Oculus Code");
        params.set_object_member ("clientInfo", info);

        string? error;
        // The first start can include installing the server through mise: allow a long time
        var result = yield client.request ("initialize", Text.node (params), 600, out error);
        if (result == null) {
            warning ("%s language server did not initialize: %s", spec.id, error ?? "no answer");
            return false;
        }

        var caps = result.get_object ().has_member ("capabilities") ? result.get_object ().get_object_member ("capabilities") : null;
        if (caps != null && caps.has_member ("completionProvider")) {
            var cp = caps.get_member ("completionProvider");
            if (cp.get_node_type () == Json.NodeType.OBJECT && cp.get_object ().has_member ("triggerCharacters")) {
                var sb = new StringBuilder ();
                cp.get_object ().get_array_member ("triggerCharacters").foreach_element ((a, i, n) => {
                    sb.append (n.get_string ());
                });
                trigger_characters = sb.str;
            }
        }

        if (caps != null) {
            can_rename = provides (caps, "renameProvider");
            can_code_action = provides (caps, "codeActionProvider");
            can_format = provides (caps, "documentFormattingProvider");
            can_symbols = provides (caps, "documentSymbolProvider");
            if (caps.has_member ("signatureHelpProvider")) {
                var sp = caps.get_member ("signatureHelpProvider");
                if (sp.get_node_type () == Json.NodeType.OBJECT && sp.get_object ().has_member ("triggerCharacters")) {
                    var sb = new StringBuilder ();
                    sp.get_object ().get_array_member ("triggerCharacters").foreach_element ((a, i, n) => {
                        sb.append (n.get_string ());
                    });
                    signature_triggers = sb.str;
                }
            }
        }

        client.notify_server ("initialized", Text.node (new Json.Object ()));
        return true;
    }

    /** A server capability is either `true` or an options object. */
    private static bool provides (Json.Object caps, string name) {
        if (!caps.has_member (name)) {
            return false;
        }

        var node = caps.get_member (name);
        return node.get_node_type () == Json.NodeType.OBJECT || (node.get_node_type () == Json.NodeType.VALUE && node.get_boolean ());
    }

    private static Json.Object capabilities () {
        var markup = new Json.Array ();
        markup.add_string_element ("plaintext");
        markup.add_string_element ("markdown");

        var completion_item = new Json.Object ();
        completion_item.set_boolean_member ("snippetSupport", false);
        completion_item.set_array_member ("documentationFormat", markup);
        var completion = new Json.Object ();
        completion.set_object_member ("completionItem", completion_item);

        var hover = new Json.Object ();
        hover.set_array_member ("contentFormat", markup);

        var sync = new Json.Object ();
        sync.set_boolean_member ("didSave", true);
        sync.set_boolean_member ("dynamicRegistration", false);

        var publish = new Json.Object ();
        publish.set_boolean_member ("relatedInformation", false);

        var text_document = new Json.Object ();
        text_document.set_object_member ("synchronization", sync);
        text_document.set_object_member ("completion", completion);
        text_document.set_object_member ("hover", hover);
        text_document.set_object_member ("publishDiagnostics", publish);
        text_document.set_object_member ("definition", new Json.Object ());

        var signature_info = new Json.Object ();
        signature_info.set_array_member ("documentationFormat", markup);
        var signature = new Json.Object ();
        signature.set_object_member ("signatureInformation", signature_info);
        text_document.set_object_member ("signatureHelp", signature);

        var rename = new Json.Object ();
        rename.set_boolean_member ("prepareSupport", false);
        text_document.set_object_member ("rename", rename);
        text_document.set_object_member ("formatting", new Json.Object ());
        var symbol = new Json.Object ();
        symbol.set_boolean_member ("hierarchicalDocumentSymbolSupport", true);
        text_document.set_object_member ("documentSymbol", symbol);
        var code_action_literal = new Json.Object ();
        var kinds = new Json.Object ();
        kinds.set_array_member ("valueSet", new Json.Array ());
        code_action_literal.set_object_member ("codeActionKind", kinds);
        var code_action = new Json.Object ();
        code_action.set_object_member ("codeActionLiteralSupport", code_action_literal);
        text_document.set_object_member ("codeAction", code_action);

        var workspace = new Json.Object ();
        workspace.set_boolean_member ("workspaceFolders", true);
        var edit_caps = new Json.Object ();
        edit_caps.set_boolean_member ("documentChanges", true);
        workspace.set_object_member ("workspaceEdit", edit_caps);

        var caps = new Json.Object ();
        caps.set_object_member ("textDocument", text_document);
        caps.set_object_member ("workspace", workspace);
        return caps;
    }

    private void on_notification (string method, Json.Node? params) {
        if (method == "textDocument/publishDiagnostics" && params != null) {
            var o = params.get_object ();
            diagnostics (o.get_string_member ("uri"), o.get_array_member ("diagnostics"));
        }
    }

    public async void shutdown () {
        if (ready) {
            string? error;
            yield client.request ("shutdown", null, 3, out error);
            client.notify_server ("exit");
        }

        client.stop ();
        ready = false;
    }
}
