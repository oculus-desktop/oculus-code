// Exercises Session + RpcClient against tests/lsp/stub-server.py (no GUI).
int main (string[] args) {
    var loop = new MainLoop ();
    int failures = 0;
    var spec = new Scratch.Plugins.Lsp.ServerSpec () {
        id = "stub", lsp_id = "stub", command = "stub-server.py", args = {}, tools = {}, languages = { "stub" }
    };
    var session = new Scratch.Plugins.Lsp.Session (spec, Environment.get_current_dir ());
    string? diag_message = null;
    session.diagnostics.connect ((uri, list) => {
        diag_message = list.get_object_element (0).get_string_member ("message");
    });

    session.ensure_ready.begin ((o, r) => {
        if (!session.ensure_ready.end (r)) {
            stderr.printf ("FAIL: session did not start\n");
            failures++;
            loop.quit ();
            return;
        }

        if (session.trigger_characters != ".:") {
            stderr.printf ("FAIL: trigger characters '%s'\n", session.trigger_characters);
            failures++;
        }

        var item = new Json.Object ();
        item.set_string_member ("uri", "file:///x.txt");
        item.set_string_member ("languageId", "stub");
        item.set_int_member ("version", 1);
        item.set_string_member ("text", "abc");
        var open = new Json.Object ();
        open.set_object_member ("textDocument", item);
        session.client.notify_server ("textDocument/didOpen", Scratch.Plugins.Lsp.Text.node (open));

        var doc = new Json.Object ();
        doc.set_string_member ("uri", "file:///x.txt");
        var p = new Json.Object ();
        p.set_object_member ("textDocument", doc);
        var pos = new Json.Object ();
        pos.set_int_member ("line", 0);
        pos.set_int_member ("character", 1);
        p.set_object_member ("position", pos);
        string? error = null;
        session.client.request.begin ("textDocument/completion", Scratch.Plugins.Lsp.Text.node (p), 5, (o2, r2) => {
            var res = session.client.request.end (r2, out error);
            if (res == null || res.get_object ().get_array_member ("items").get_length () != 2) {
                stderr.printf ("FAIL: completion %s\n", error ?? "wrong items");
                failures++;
            }

            session.client.request.begin ("textDocument/hover", Scratch.Plugins.Lsp.Text.node (p), 5, (o3, r3) => {
                var hover = session.client.request.end (r3, out error);
                if (hover == null || Scratch.Plugins.Lsp.Text.markup_text (hover.get_object ().get_member ("contents")) != "hover text") {
                    stderr.printf ("FAIL: hover\n");
                    failures++;
                }

                session.shutdown.begin ((o4, r4) => {
                    session.shutdown.end (r4);
                    loop.quit ();
                });
            });
        });
    });

    Timeout.add_seconds (20, () => {
        stderr.printf ("FAIL: timeout\n");
        failures++;
        loop.quit ();
        return Source.REMOVE;
    });
    loop.run ();
    if (diag_message != "stub error") {
        stderr.printf ("FAIL: diagnostics '%s'\n", diag_message ?? "none");
        failures++;
    }

    if (failures == 0) {
        print ("ok\n");
    }

    return failures;
}
