/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * Oculus: run commands (git, the terminal's shell) on the host instead of inside the Flatpak sandbox, so they see the
 * host's git configuration (SSH commit signing, hooks, LFS, the oo7 credential helper), mise, podman and the SSH agent.
 * Uses `flatpak-spawn --host`, which needs `--talk-name=org.freedesktop.Flatpak` (see ADR 0009 and 0010).
 * Everything falls back to the in-process behaviour when host access is off (OCULUS_CODE_SANDBOXED=1, not running as
 * a Flatpak, or the permission removed).
 */
public class Scratch.Services.HostExec : Object {
    private static int available_cache = -1;

    public static bool available {
        get {
            if (available_cache < 0) {
                available_cache = detect () ? 1 : 0;
            }

            return available_cache == 1;
        }
    }

    private static bool detect () {
        if (Environment.get_variable ("OCULUS_CODE_SANDBOXED") == "1") {
            return false;
        }

        if (Environment.find_program_in_path ("flatpak-spawn") == null) {
            return false;
        }

        try {
            string contents;
            FileUtils.get_contents ("/.flatpak-info", out contents);
            return contents.contains ("org.freedesktop.Flatpak=talk");
        } catch (Error e) {
            return false;
        }
    }

    /**
     * Prefix a command line so it runs on the host. `env` entries are "NAME=value"; the sandbox's own environment is
     * not forwarded (its paths and sockets mean nothing outside).
     */
    public static string[] wrap (string[] argv, string? directory = null, string[]? env = null) {
        // Built with += so the array stays NULL-terminated (GSubprocess needs that; Gee's to_array () is not)
        string[] result = { "flatpak-spawn", "--host", "--watch-bus" };
        if (directory != null && directory != "") {
            result += "--directory=%s".printf (directory);
        }

        if (env != null) {
            foreach (var entry in env) {
                result += "--env=%s".printf (entry);
            }
        }

        foreach (var arg in argv) {
            result += arg;
        }

        return result;
    }

    /**
     * Run `git <args>` on the host in `directory`. Never prompts on a terminal (a prompt would hang the UI).
     * `message` is the combined output (the error text on failure). Blocks: for short operations only.
     */
    public static bool run_git (string? directory, string[] args, out string message) {
        message = "";
        string[] argv = { "git" };
        foreach (var arg in args) {
            argv += arg;
        }

        try {
            var process = new Subprocess.newv (
                wrap (argv, directory, { "GIT_TERMINAL_PROMPT=0" }),
                SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE
            );
            string? output;
            process.communicate_utf8 (null, null, out output, null);
            message = (output ?? "").strip ();
            return process.get_if_exited () && process.get_exit_status () == 0;
        } catch (Error e) {
            message = e.message;
            return false;
        }
    }

    /** Same as run_git without blocking the main loop (clone). */
    public static async bool run_git_async (string? directory, string[] args, out string message) {
        message = "";
        string[] argv = { "git" };
        foreach (var arg in args) {
            argv += arg;
        }

        try {
            var process = new Subprocess.newv (
                wrap (argv, directory, { "GIT_TERMINAL_PROMPT=0" }),
                SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE
            );
            string? output;
            yield process.communicate_utf8_async (null, null, out output, null);
            message = (output ?? "").strip ();
            return process.get_if_exited () && process.get_exit_status () == 0;
        } catch (Error e) {
            message = e.message;
            return false;
        }
    }

    /** argv that starts the user's login shell on the host (from the passwd database, not the sandbox's $SHELL). */
    public static string[] host_shell (string? directory) {
        // The Oculus build ships the shared helper (flatpak-remote), which also gives the shell a terminal on the
        // host. It takes the directory and environment from this process. The plain spawn below has no job control.
        if (Environment.find_program_in_path ("oculus-host-shell") != null) {
            return { "oculus-host-shell" };
        }

        // VTE_VERSION makes the host's /etc/profile.d/vte.sh report the working directory (OSC 7)
        var vte_version = "VTE_VERSION=%u".printf (Vte.get_minor_version () * 100 + Vte.get_micro_version ());
        return wrap (
            { "sh", "-c", "exec \"$(getent passwd \"$(id -u)\" | cut -d: -f7)\"" },
            directory,
            { "TERM=xterm-256color", "COLORTERM=truecolor", vte_version }
        );
    }
}
