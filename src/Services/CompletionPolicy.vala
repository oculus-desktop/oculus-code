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

    /** The first line of an answer, without trailing space. A completion is shown one line at a time. */
    public string first_line (string answer) {
        var nl = answer.index_of_char ('\n');
        return (nl >= 0 ? answer.substring (0, nl) : answer).chomp ();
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
}
