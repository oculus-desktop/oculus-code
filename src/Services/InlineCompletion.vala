/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * Inline code completions (ADR 0041): after a pause in typing, asks the local model service for the text between the
 * cursor and the rest of the file (fill-in-the-middle) and shows the first line as ghost text. Tab accepts, Escape or
 * any edit clears it.
 *
 * Everything is behind Marble.AiGate: with AI off nothing exists to send. Only the text around the cursor of the
 * current document leaves the editor, and never that of a git-ignored file or one named like a secret.
 */
public class Scratch.Services.InlineCompletion : Object {
    private const uint DEBOUNCE_MS = 250;
    private const int64 DROP_AFTER_US = 2000000;

    public Scratch.Widgets.SourceView view { get; construct; }

    private Marble.AiGate gate;
    private Marble.ModelsClient client;
    private Marble.CompletionModel? model = null;
    private uint timer = 0;
    private Cancellable? cancellable = null;
    private bool accepting = false;
    private bool popup_shown = false;

    public InlineCompletion (Scratch.Widgets.SourceView view) {
        Object (view: view);
    }

    construct {
        gate = Marble.AiGate.get_default ();
        client = new Marble.ModelsClient ();

        view.completion.show.connect (() => {
            popup_shown = true;
            clear ();
        });
        view.completion.hide.connect (() => {
            popup_shown = false;
        });
        view.buffer.changed.connect (on_changed);
        view.buffer.notify["cursor-position"].connect (() => {
            if (!accepting && view.ghost_text != "") {
                clear ();
            }
        });
        gate.notify["available"].connect (() => {
            if (!gate.available) {
                clear ();
                model = null;
            }
        });
    }

    public void clear () {
        if (timer != 0) {
            Source.remove (timer);
            timer = 0;
        }

        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        view.ghost_text = "";
    }

    /** Inserts the suggestion at the cursor as one undo step. Returns false when there is none. */
    public bool accept () {
        var text = view.ghost_text;
        if (text == "") {
            return false;
        }

        clear ();
        accepting = true;
        view.buffer.begin_user_action ();
        view.buffer.insert_at_cursor (text, -1);
        view.buffer.end_user_action ();
        accepting = false;
        return true;
    }

    private bool may_send () {
        if (!gate.available || view.location == null || Scratch.Services.CompletionPolicy.is_excluded_name (view.location.get_basename ())) {
            return false;
        }

        // On battery, only when the user allows it
        if (!Scratch.settings.get_boolean ("completions-on-battery") && Scratch.Services.CompletionPolicy.on_battery ()) {
            return false;
        }

        // A file that git ignores is never sent
        var repo = view.project != null ? view.project.monitored_repo : null;
        if (repo != null && Scratch.Services.CompletionPolicy.is_git_ignored (repo.git_repo, view.project.file.file, view.location)) {
            return false;
        }

        return true;
    }

    private void on_changed () {
        if (accepting) {
            return;
        }

        clear ();
        if (!may_send ()) {
            return;
        }

        timer = Timeout.add (DEBOUNCE_MS, () => {
            timer = 0;
            request.begin ();
            return Source.REMOVE;
        });
    }

    private Gtk.TextIter end_of_line (Gtk.TextIter from) {
        var end = from;
        if (!end.ends_line ()) {
            end.forward_to_line_end ();
        }

        return end;
    }

    private async void request () {
        if (popup_shown || !view.is_focus () || view.buffer.has_selection || !may_send ()) {
            return;
        }

        Gtk.TextIter cursor;
        view.buffer.get_iter_at_mark (out cursor, view.buffer.get_insert ());
        var offset = cursor.get_offset ();
        string prefix, suffix;
        Scratch.Services.CompletionPolicy.window (view.buffer.text, offset, out prefix, out suffix);
        // An empty file gives the model nothing to go on: it makes something up
        if (Scratch.Services.CompletionPolicy.is_blank_context (prefix, suffix)) {
            return;
        }

        // At the end of the file there is no text to stop at: ask for less and keep the first block
        var at_end = suffix.strip () == "";

        cancellable = new Cancellable ();
        var cancel = cancellable;
        var began = get_monotonic_time ();
        try {
            if (model == null) {
                model = yield client.find_completion_model (cancel);
            }

            bool cut;
            var answer = yield client.complete_marked (model, prefix, suffix, at_end ? 40 : 64, cancel, out cut);
            if (cancel.is_cancelled () || get_monotonic_time () - began > DROP_AFTER_US) {
                return;
            }

            Gtk.TextIter now;
            view.buffer.get_iter_at_mark (out now, view.buffer.get_insert ());
            answer = Scratch.Services.CompletionPolicy.whole_lines (answer, cut);
            var shown = Scratch.Services.CompletionPolicy.suggestion (at_end ? Scratch.Services.CompletionPolicy.first_block (answer) : answer);
            // With text after the cursor on its line, only the first line fits there
            if (!now.ends_line () && now.get_slice (end_of_line (now)).strip () != "") {
                shown = Scratch.Services.CompletionPolicy.first_line (shown);
            }

            if (now.get_offset () == offset && shown != "") {
                view.ghost_text = shown;
            }
        } catch (Marble.ModelsError.NO_MODEL e) {
            debug ("No completion model installed");
        } catch (Error e) {
            if (!(e is IOError.CANCELLED)) {
                debug ("No completion: %s", e.message);
            }
        }
    }
}
