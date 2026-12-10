/*
 * SPDX-License-Identifier: LGPL-3.0-or-later
 * SPDX-FileCopyrightText: 2022-2026 elementary, Inc. (https://elementary.io)
 *                         2011-2013 Mario Guerriero <mario@elementaryos.org>
 */

public class Code.Terminal : Gtk.Box {
    public const string ACTION_GROUP = "term";
    public const string ACTION_COPY = "action-copy";
    public const string ACTION_PASTE = "action-paste";

    private const double SCROLL_THRESHOLD = 1.0;
    private const double MAX_SCALE = 2.0;
    private const double MIN_SCALE = 0.5;
    private const string LEGACY_SETTINGS_SCHEMA = "org.pantheon.terminal.settings";
    private const string SETTINGS_SCHEMA = "io.elementary.terminal.settings";
    private const string GNOME_DESKTOP_INTERFACE_SCHEMA = "org.gnome.desktop.interface";
    private const string GNOME_DESKTOP_WM_PREFERENCES_SCHEMA = "org.gnome.desktop.wm.preferences";
    private const string TERMINAL_FONT_KEY = "font";
    private const string TERMINAL_BELL_KEY = "audible-bell";
    private const string TERMINAL_CURSOR_KEY = "cursor-shape";
    private const string TERMINAL_FOREGROUND_KEY = "foreground";
    private const string TERMINAL_BACKGROUND_KEY = "background";
    private const string TERMINAL_PALETTE_KEY = "palette";
    private const string GNOME_BELL_KEY = "audible-bell";

    public GhosttyGtk.Terminal terminal { get; construct; }
    private Gtk.EventControllerKey key_controller;
    private Gtk.EventControllerScroll scroll_controller;
    private Gtk.GestureClick button_controller;
    private Settings? terminal_settings = null;
    private Settings? gnome_interface_settings = null;
    private Settings? gnome_wm_settings = null;

    public SimpleActionGroup actions { get; construct; }

    private GLib.Pid child_pid;
    private Gdk.Clipboard current_clipboard;
    private double total_delta_y = 0;
    private Menu menu_model;
    private Gtk.PopoverMenu context_menu;

    private Scratch.Application application;

    construct {
        application = (Scratch.Application) (GLib.Application.get_default ());
        // The cursor blink follows the system (gtk-cursor-blink) in libghostty-gtk
        terminal = new GhosttyGtk.Terminal () {
            hexpand = true,
            vexpand = true,
            scroll_unit_is_pixels = true,
            enable_fallback_scrolling = false,
            scrollback_lines = 100000
        };

        var scrolled_window = new Gtk.ScrolledWindow () {
            vadjustment = terminal.vadjustment,
            child = terminal
        };

        // Set font, allow-bold, audible-bell, background, foreground, and palette of pantheon-terminal
        var schema_source = SettingsSchemaSource.get_default ();
        var terminal_schema = schema_source.lookup (SETTINGS_SCHEMA, true);
        if (terminal_schema == null) {
            terminal_schema = schema_source.lookup (LEGACY_SETTINGS_SCHEMA, true);
        }

        if (terminal_schema != null) {
            terminal_settings = new Settings.full (terminal_schema, null, null);
            terminal_settings.changed.connect ((key) => {
                switch (key) {
                    case TERMINAL_FONT_KEY:
                        update_font ();
                        break;
                    case TERMINAL_BELL_KEY:
                        update_audible_bell ();
                        break;
                    case TERMINAL_CURSOR_KEY:
                        update_cursor ();
                        break;
                    case TERMINAL_FOREGROUND_KEY:
                    case TERMINAL_BACKGROUND_KEY:
                    case TERMINAL_PALETTE_KEY:
                        update_colors ();
                        break;
                    default:
                        //TODO Handle other relevant terminal settings?
                        // "theme"
                        // "prefer-dark-style"
                        break;
                }
            });
        } else {
            var gnome_wm_settings_schema = schema_source.lookup (GNOME_DESKTOP_WM_PREFERENCES_SCHEMA, true);
            if (gnome_wm_settings_schema != null) {
                gnome_wm_settings = new Settings.full (gnome_wm_settings_schema, null, null);
                gnome_wm_settings.changed.connect ((key) => {
                    switch (key) {
                        case GNOME_BELL_KEY:
                            update_audible_bell ();
                            break;
                        default:
                            break;
                    }
                });
            }
            //TODO monitor changes in relevant system settings?
            // "org.gnome.desktop.interface.color-scheme"
        }

        Scratch.settings.bind ("terminal-fontscale", terminal, "font-scale", DEFAULT);
        // Always monitor changes in systen font as that is what Terminal usually follows
        // The terminal font key is by default "" and can only be changed by editing the settings externally
        application.notify["system-monospace-font"].connect (() => {
            update_font ();
        });

        update_font ();
        update_audible_bell ();
        update_cursor ();
        update_colors ();

        terminal.child_exited.connect ((status) => {
            //Hide the exited terminal
            activate_action_variant ("win." + Scratch.MainWindow.ACTION_TOGGLE_TERMINAL, null);
            //Get ready to resume at last saved location
            spawn_shell (Scratch.saved_state.get_string ("last-opened-path"));
            //Clear screen of new shell
            terminal.feed_child ("clear -x\n".data);
        });

        var copy_action = new SimpleAction (ACTION_COPY, null);
        copy_action.set_enabled (false);
        copy_action.activate.connect (() => terminal.copy_clipboard ());

        var paste_action = new SimpleAction (ACTION_PASTE, null);
        paste_action.activate.connect (() => terminal.paste_clipboard ());

        actions = new SimpleActionGroup ();
        actions.add_action (copy_action);
        actions.add_action (paste_action);
        terminal.insert_action_group (ACTION_GROUP, actions);

        menu_model = new GLib.Menu ();
        menu_model.append (_("Copy"), ACTION_GROUP + "." + ACTION_COPY);
        menu_model.append (_("Paste"), ACTION_GROUP + "." + ACTION_PASTE);

        context_menu = new Gtk.PopoverMenu.from_model (menu_model) {
            has_arrow = false,
            halign = START
        };
        context_menu.set_parent (terminal);

        key_controller = new Gtk.EventControllerKey () {
            propagation_phase = BUBBLE
        };
        key_controller.key_pressed.connect (key_pressed);
        terminal.add_controller (key_controller);

        // Ctrl-scroll changes the font size; any other scroll is left for the scrolled window
        scroll_controller = new Gtk.EventControllerScroll (VERTICAL) {
            propagation_phase = CAPTURE
        };
        scroll_controller.scroll.connect ((dx, dy) => {
            var mods = scroll_controller.get_current_event_state () & Gtk.accelerator_get_default_mod_mask ();
            if ((mods & Gdk.ModifierType.CONTROL_MASK) > 0) {
                total_delta_y += dy;
                if (total_delta_y > SCROLL_THRESHOLD) {
                    total_delta_y = 0;
                    decrement_size ();
                } else if (total_delta_y < -SCROLL_THRESHOLD) {
                    total_delta_y = 0;
                    increment_size ();
                }

                return Gdk.EVENT_STOP;
            }

            return Gdk.EVENT_PROPAGATE;
        });
        add_controller (scroll_controller);

        var motion_controller = new Gtk.EventControllerMotion ();
        motion_controller.enter.connect (() => {
            if (!terminal.has_focus) {
                terminal.grab_focus ();
            }
        });
        terminal.add_controller (motion_controller);

        button_controller = new Gtk.GestureClick () {
            propagation_phase = CAPTURE,
            button = 0
        };
        button_controller.pressed.connect ((n, x, y) => {
            if (button_controller.get_current_button () == Gdk.BUTTON_SECONDARY) {
                paste_action.set_enabled (current_clipboard.get_formats ().contain_gtype (typeof (string)));
                context_menu.pointing_to = Gdk.Rectangle () {x = (int) x, y = (int) y, height = 1, width = 1};
                context_menu.popup ();
            }
        });
        terminal.add_controller (button_controller);

        realize.connect (() => {
            current_clipboard = get_display ().get_clipboard ();
            copy_action.set_enabled (terminal.get_has_selection ());
        });

        terminal.selection_changed.connect (() => {
            copy_action.set_enabled (terminal.get_has_selection ());
        });

        spawn_shell (Scratch.saved_state.get_string ("last-opened-path"));

        append (scrolled_window);
    }

    public override void dispose () {
        if (context_menu != null) {
            context_menu.unparent ();
            context_menu = null;
        }

        base.dispose ();
    }

    // Oculus: the shell runs on the host (flatpak-spawn --host) when the app may and the setting is on
    private bool on_host {
        get {
            return Scratch.Services.HostExec.available && Scratch.settings.get_boolean ("terminal-on-host");
        }
    }

    private void spawn_shell (string start_dir = GLib.Environment.get_current_dir ()) {
        // A remembered folder may be gone (or never set); the shell cannot start in it
        var dir = start_dir != "" && FileUtils.test (start_dir, FileTest.IS_DIR) ? start_dir : Environment.get_home_dir ();
        string[] shell_argv = { GhosttyGtk.get_user_shell () };
        if (on_host) {
            shell_argv = Scratch.Services.HostExec.host_shell (dir);
        }

        terminal.spawn_async (
            GhosttyGtk.PtyFlags.DEFAULT,
            dir,
            shell_argv,
            utf8_locale_env (),
            SpawnFlags.SEARCH_PATH,
            null,
            -1,
            null,
            (terminal, pid, error) => {
                if (error == null) {
                    child_pid = pid;
                } else {
                    warning (error.message);
                }
            }
        );
    }

    /* The terminal decodes the child's output as UTF-8 whatever the locale says, so the child must
     * encode as UTF-8 too. A session LANG without a codeset (e.g. "en_US") selects ISO-8859-1 in glibc,
     * which makes programs such as flatpak print "?" for their progress-bar glyphs.
     * Returns the entries to add to the child's environment (empty if the locale is already UTF-8). */
    internal static string[] utf8_locale_env () {
        string? name = null;
        string? var_name = null;
        foreach (unowned string candidate in new string[] { "LC_ALL", "LC_CTYPE", "LANG" }) {
            var value = Environment.get_variable (candidate);
            if (value != null && value != "") {
                name = value;
                var_name = candidate;
                break;
            }
        }

        string utf8_name;
        if (name == null || name == "C" || name == "POSIX") {
            utf8_name = "C.UTF-8";
        } else {
            // language[_territory][.codeset][@modifier]
            var at = name.index_of_char ('@');
            var modifier = at >= 0 ? name.substring (at) : "";
            var base_name = at >= 0 ? name.substring (0, at) : name;
            var dot = base_name.index_of_char ('.');
            var codeset = dot >= 0 ? base_name.substring (dot + 1) : "";
            if (codeset.down ().replace ("-", "") == "utf8") {
                return {};
            }

            utf8_name = (dot >= 0 ? base_name.substring (0, dot) : base_name) + ".UTF-8" + modifier;
        }

        // LC_ALL overrides every other variable, so it is the one to fix when set
        return { (var_name ?? "LC_CTYPE") + "=" + utf8_name };
    }

    public void change_location (string dir) {
        Posix.kill (child_pid, Posix.Signal.TERM);
        terminal.reset (true, true);
        spawn_shell (dir);
        Scratch.saved_state.set_string ("last-opened-path", dir);
    }

    private string get_shell_location () {
        if (on_host) {
            // The child here is flatpak-spawn and libghostty-gtk does not expose the working directory the host
            // shell reports (OSC 7), so the last known location is kept.
            return Scratch.saved_state.get_string ("last-opened-path");
        }

        int pid = (!) (this.child_pid);
        try {
            return GLib.FileUtils.read_link ("/proc/%d/cwd".printf (pid));
        } catch (GLib.FileError error) {
            warning ("An error occurred while fetching the current dir of shell: %s", error.message);
            return "";
        }
    }

    private void update_font () {
        var font_name = "";
        if (terminal_settings != null) {
            font_name = terminal_settings.get_string (TERMINAL_FONT_KEY);
        }

        if (font_name == "" ) {
            font_name = application.system_monospace_font;
        }

        var fd = Pango.FontDescription.from_string (font_name);
        terminal.set_font (fd);
    }

    private void update_audible_bell () {
        var audible_bell = false;
        if (terminal_settings != null) {
            audible_bell = terminal_settings.get_boolean (TERMINAL_BELL_KEY);
        } else if (gnome_wm_settings != null) {
            audible_bell = gnome_wm_settings.get_boolean (GNOME_BELL_KEY);
        }

        terminal.audible_bell = audible_bell;
    }

    private void update_cursor () {
        if (terminal_settings != null) {
            var cursor_shape_setting = terminal_settings.get_string (TERMINAL_CURSOR_KEY);
            switch (cursor_shape_setting) {
                case "Block":
                    terminal.set_cursor_shape (GhosttyGtk.CursorShape.BLOCK);
                    break;
                case "I-Beam":
                    terminal.set_cursor_shape (GhosttyGtk.CursorShape.IBEAM);
                    break;
                case "Underline":
                    terminal.set_cursor_shape (GhosttyGtk.CursorShape.UNDERLINE);
                    break;
            }
        } //No corresponding system keymap
    }

    private void update_colors () {
        if (terminal_settings != null) {
            string background_setting = terminal_settings.get_string (TERMINAL_BACKGROUND_KEY);
            Gdk.RGBA background_color = Gdk.RGBA ();
            background_color.parse (background_setting);

            string foreground_setting = terminal_settings.get_string (TERMINAL_FOREGROUND_KEY);
            Gdk.RGBA foreground_color = Gdk.RGBA ();
            foreground_color.parse (foreground_setting);

            string palette_setting = terminal_settings.get_string (TERMINAL_PALETTE_KEY);

            string[] hex_palette = {"#000000", "#FF6C60", "#A8FF60", "#FFFFCC", "#96CBFE",
                                    "#FF73FE", "#C6C5FE", "#EEEEEE", "#000000", "#FF6C60",
                                    "#A8FF60", "#FFFFB6", "#96CBFE", "#FF73FE", "#C6C5FE",
                                    "#EEEEEE"};

            string current_string = "";
            int current_color = 0;
            for (var i = 0; i < palette_setting.length; i++) {
                if (palette_setting[i] == ':') {
                    hex_palette[current_color] = current_string;
                    current_string = "";
                    current_color++;
                } else {
                    current_string += palette_setting[i].to_string ();
                }
            }

            Gdk.RGBA[] palette = new Gdk.RGBA[16];

            for (int i = 0; i < hex_palette.length; i++) {
                Gdk.RGBA new_color = Gdk.RGBA ();
                new_color.parse (hex_palette[i]);
                palette[i] = new_color;
            }

            terminal.set_colors (foreground_color, background_color, palette);
        } //No suitable system keys
    }

    public void save_settings () {
        Scratch.saved_state.set_string ("last-opened-path", get_shell_location ());
    }

    public void increment_size () {
        terminal.font_scale = (terminal.font_scale + 0.1).clamp (MIN_SCALE, MAX_SCALE);
    }

    public void decrement_size () {
        terminal.font_scale = (terminal.font_scale - 0.1).clamp (MIN_SCALE, MAX_SCALE);
    }

    public void set_default_font_size () {
        terminal.font_scale = 1.0;
    }

    private bool key_pressed (uint keyval, uint keycode, Gdk.ModifierType modifiers) {
        // Use hardware keycodes so the key used is unaffected by internationalized layout
        bool match_keycode (uint keyval, uint code) {
            // In Gtk4 Gdk.Keymap does not exist so look up the keyvals corresponding to the code
            Gdk.KeymapKey[] keys;
            uint[] keyvals;
            if (get_display ().map_keycode (code, out keys, out keyvals)) {
                foreach (var kv in keyvals) {
                    if (kv == keyval) {
                        return true;
                    }
                }
            }

            return false;
        }

        if (CONTROL_MASK in modifiers && (SHIFT_MASK in modifiers ||
            terminal_settings != null && terminal_settings.get_boolean ("natural-copy-paste"))) {

            if (match_keycode (Gdk.Key.c, keycode) && terminal.get_has_selection ()) {
                actions.activate_action (ACTION_COPY, null);
                return Gdk.EVENT_STOP;
            } else if (match_keycode (Gdk.Key.v, keycode) &&
                       current_clipboard != null && current_clipboard.get_formats ().contain_gtype (typeof (string))) {
                actions.activate_action (ACTION_PASTE, null);
                return Gdk.EVENT_STOP;
            }
        }


        return Gdk.EVENT_PROPAGATE;
    }
}
