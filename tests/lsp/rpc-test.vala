// Exercises Session + RpcClient against tests/lsp/stub-server.py (no GUI).
void a_session_talks_to_the_server () {
    var loop = new MainLoop ();
    var spec = new Scratch.Plugins.Lsp.ServerSpec () {
        id = "stub", lsp_id = "stub", command = "stub-server.py", args = {}, tools = {}, languages = { "stub" }
    };
    var session = new Scratch.Plugins.Lsp.Session (spec, Environment.get_current_dir ());
    string? diag_message = null;
    session.diagnostics.connect ((uri, list) => {
        diag_message = list.get_object_element (0).get_string_member ("message");
    });

    session.ensure_ready.begin ((o, r) => {
        assert_true (session.ensure_ready.end (r));

        assert_cmpstr (session.trigger_characters, EQ, ".:");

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
            assert_null (error);
            assert_nonnull (res);
            assert_cmpuint (res.get_object ().get_array_member ("items").get_length (), EQ, 2);

            session.client.request.begin ("textDocument/hover", Scratch.Plugins.Lsp.Text.node (p), 5, (o3, r3) => {
                var hover = session.client.request.end (r3, out error);
                assert_nonnull (hover);
                assert_cmpstr (Scratch.Plugins.Lsp.Text.markup_text (hover.get_object ().get_member ("contents")), EQ, "hover text");

                session.shutdown.begin ((o4, r4) => {
                    session.shutdown.end (r4);
                    loop.quit ();
                });
            });
        });
    });

    var timeout = Timeout.add_seconds (20, () => {
        error ("Timed out talking to the server");
    });
    loop.run ();
    Source.remove (timeout);
    assert_cmpstr (diag_message, EQ, "stub error");
}

int main (string[] args) {
    Test.init (ref args);
    // What the server writes and the client warns about is not this test's subject
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    Test.add_func ("/lsp/session", a_session_talks_to_the_server);
    return Test.run ();
}
