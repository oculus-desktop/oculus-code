#!/usr/bin/env python3
"""A language server for the plugin test: every request the client makes gets a fixed answer, and what it sent is logged."""
import json, os, sys

def read():
    length = 0
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        line = line.strip()
        if not line:
            break
        if line.lower().startswith(b"content-length:"):
            length = int(line.split(b":")[1])
    return json.loads(sys.stdin.buffer.read(length))

def send(msg):
    body = json.dumps(msg).encode()
    sys.stdout.buffer.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
    sys.stdout.buffer.flush()

def rng(l1, c1, l2, c2):
    return {"start": {"line": l1, "character": c1}, "end": {"line": l2, "character": c2}}

def reply(m, result):
    send({"jsonrpc": "2.0", "id": m["id"], "result": result})

while True:
    m = read()
    if m is None:
        break
    method = m.get("method")
    params = m.get("params") or {}
    if "LSP_LOG" in os.environ:
        with open(os.environ["LSP_LOG"], "a") as log:
            log.write(json.dumps({"method": method, "params": params}) + "\n")
    uri = params.get("textDocument", {}).get("uri", "")
    if method == "initialize":
        reply(m, {"capabilities": {
            "completionProvider": {"triggerCharacters": ["."]},
            "signatureHelpProvider": {"triggerCharacters": ["("]},
            "renameProvider": True, "codeActionProvider": True, "documentFormattingProvider": {},
            "documentSymbolProvider": True}})
    elif method == "textDocument/didOpen":
        send({"jsonrpc": "2.0", "method": "textDocument/publishDiagnostics", "params": {"uri": uri, "diagnostics": [
            {"range": rng(0, 0, 0, 3), "severity": 1, "message": "first is broken\nmore detail"},
            {"range": rng(1, 2, 1, 2), "severity": 2, "message": "second looks odd"}]}})
    elif method == "textDocument/completion":
        reply(m, {"isIncomplete": False, "items": [
            {"label": "alphabet", "insertText": "alphabet_soup", "documentation": {"kind": "plaintext", "value": "Letters\nAll of them"}},
            {"label": "alpine", "textEdit": {"newText": "alpine_peak", "range": rng(2, 0, 2, 2)}, "detail": "A mountain"},
            {"label": "zebra"}]})
    elif method == "textDocument/hover":
        reply(m, {"contents": [{"language": "python", "value": "def hovered()"}, "Says what it is"]})
    elif method == "textDocument/definition":
        target = uri.rsplit("/", 1)[0] + "/other.py"
        reply(m, [{"targetUri": target, "targetSelectionRange": rng(1, 4, 1, 9)}])
    elif method == "textDocument/signatureHelp":
        reply(m, {"signatures": [{"label": "greet(name, loud)", "parameters": [{"label": "name"}, {"label": [12, 16]}]}],
                  "activeSignature": 0, "activeParameter": 1})
    elif method == "textDocument/rename":
        reply(m, {"changes": {uri: [{"range": rng(0, 0, 0, 3), "newText": params["newName"]},
                                    {"range": rng(1, 0, 1, 3), "newText": params["newName"]}]}})
    elif method == "textDocument/codeAction":
        here = params["range"]["start"]["line"]
        if here > 1:
            reply(m, [])
        else:
            reply(m, [{"title": "Shout it", "edit": {"documentChanges": [
                {"textDocument": {"uri": uri, "version": 1}, "edits": [{"range": rng(0, 0, 0, 3), "newText": "FOO"}]}]},
                "command": {"title": "after", "command": "stub.after", "arguments": [1]}},
                {"title": "Just run", "command": "stub.run"}])
    elif method == "textDocument/formatting":
        reply(m, [{"range": rng(0, 0, 0, 0), "newText": "# formatted\n"}] if "format" in uri else [])
    elif method == "textDocument/documentSymbol":
        def sym(name, kind, line, children=None):
            s = {"name": name, "kind": kind, "range": rng(line, 0, line, 1), "selectionRange": rng(line, 0, line, 1)}
            if children:
                s["children"] = children
            return s
        reply(m, [sym("Kitchen", 5, 0, [sym("cook", 6, 1), sym("stove", 8, 1), sym("__init__", 9, 1)]),
                  sym("pantry", 3, 0), sym("Colour", 10, 0), sym("Shape", 11, 0), sym("LIMIT", 14, 1), sym("Point", 23, 1),
                  sym("odd", 99, 1),
                  {"name": "flat", "kind": 12, "location": {"uri": uri, "range": rng(2, 0, 2, 1)}},
                  {"name": "nowhere", "kind": 12}])
    elif method == "shutdown":
        reply(m, None)
    elif method == "exit":
        break
    elif "id" in m:
        reply(m, None)
