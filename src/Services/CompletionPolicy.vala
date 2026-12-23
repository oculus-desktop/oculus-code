/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * What inline completions may send to the model, and when (ADR 0041). No widgets, so it is tested on its own
 * (tests/completion-policy-run.sh).
 */
namespace Scratch.Services.CompletionPolicy {
    public const int PREFIX_CHARS = 1500;
    public const int SUFFIX_CHARS = 500;

    /** Files that are never sent, by name: secrets, keys, credentials and lock files. */
    public bool is_excluded_name (string? basename) {
        if (basename == null) {
            return false;
        }

        var name = basename.down ();
        return name.has_prefix (".env") || name.has_suffix (".pem") || name.has_suffix (".key")
            || name.has_suffix (".p12") || name.has_prefix ("id_") || name.contains ("secret")
            || name.contains ("credential") || name.has_suffix (".lock") || name == ".netrc";
    }

    public const int MAX_LINES = 8;

    /**
     * What is shown of an answer: up to max_lines lines without trailing space and without trailing blank lines. An
     * answer that starts with a new line is empty (the model has nothing for this line).
     */
    public string suggestion (string answer, int max_lines = MAX_LINES) {
        if (answer.has_prefix ("\n")) {
            return "";
        }

        string[] lines = {};
        foreach (var line in answer.split ("\n")) {
            lines += line.chomp ();
        }

        int count = int.min (lines.length, max_lines);
        while (count > 0 && lines[count - 1] == "") {
            count--;
        }

        return string.joinv ("\n", lines[0:count]);
    }

    /**
     * When the model ran out of tokens (`cut`), its last line may be half written ("def power(a,"): drop it and keep the
     * whole lines before it. Nothing is left when it was only one line.
     */
    public string whole_lines (string suggestion, bool cut) {
        if (!cut) {
            return suggestion;
        }

        var last = suggestion.last_index_of_char ('\n');
        return last < 0 ? "" : suggestion.substring (0, last);
    }

    /**
     * Cuts a suggestion at its first blank line. With nothing after the cursor the model has no end to stop at and runs
     * on into unrelated code; the first block is what was asked for.
     */
    public string first_block (string suggestion) {
        var cut = suggestion.index_of ("\n\n");
        return cut >= 0 ? suggestion.substring (0, cut) : suggestion;
    }

    /** True when there is nothing to complete from: no text before and none after the cursor. */
    public bool is_blank_context (string prefix, string suffix) {
        return prefix.strip () == "" && suffix.strip () == "";
    }

    /** The first line of a suggestion, for a cursor that has text after it on its line. */
    public string first_line (string suggestion) {
        var nl = suggestion.index_of_char ('\n');
        return nl >= 0 ? suggestion.substring (0, nl) : suggestion;
    }

    /**
     * Cuts the window around the cursor: at most PREFIX_CHARS before it and SUFFIX_CHARS after it, from the current
     * document only. Offsets count characters.
     */
    public void window (string text, int cursor, out string prefix, out string suffix) {
        var total = text.char_count ();
        var from = int.max (0, cursor - PREFIX_CHARS);
        var to = int.min (total, cursor + SUFFIX_CHARS);
        prefix = text.substring (text.index_of_nth_char (from), text.index_of_nth_char (cursor) - text.index_of_nth_char (from));
        suffix = text.substring (text.index_of_nth_char (cursor), text.index_of_nth_char (to) - text.index_of_nth_char (cursor));
    }

    /**
     * True when git ignores the file. A file that cannot be placed in the project's repository, or whose status cannot
     * be read, counts as ignored: when in doubt nothing is sent.
     */
    public bool is_git_ignored (Ggit.Repository repo, File project_root, File file) {
        var relative = project_root.get_relative_path (file);
        if (relative == null) {
            return true;
        }

        try {
            return repo.path_is_ignored (relative);
        } catch (Error e) {
            return true;
        }
    }

    /**
     * True when the computer runs on battery. Same rule as the model service and Myna's policy (sysfs, not D-Bus): any
     * mains supply that is online means mains, otherwise a battery means battery, and no battery means mains.
     * OCULUS_MODELS_POWER=ac|battery forces the answer. `sysfs` is a parameter for the tests.
     */
    public bool on_battery (string sysfs = "/sys/class/power_supply") {
        var forced = Environment.get_variable ("OCULUS_MODELS_POWER");
        if (forced == "battery") {
            return true;
        }

        if (forced == "ac") {
            return false;
        }

        bool battery = false;
        try {
            var dir = Dir.open (sysfs);
            string? name;
            while ((name = dir.read_name ()) != null) {
                string type = "";
                string online = "";
                try { FileUtils.get_contents (Path.build_filename (sysfs, name, "type"), out type); } catch (Error e) {}
                try { FileUtils.get_contents (Path.build_filename (sysfs, name, "online"), out online); } catch (Error e) {}
                type = type.strip ();
                if (type == "Mains" && online.strip () == "1") {
                    return false;
                }

                if (type == "Battery") {
                    battery = true;
                }
            }
        } catch (Error e) {
        }

        return battery;
    }
}
