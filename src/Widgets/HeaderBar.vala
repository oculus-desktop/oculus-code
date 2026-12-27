/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2017–2025 elementary, Inc. <https://elementary.io>
 *                         2013 Mario Guerriero <mefrio.g@gmail.com>
 */

// Gtk.HeaderBar cannot be subclassed in Gtk4 so this wraps one
public class Scratch.HeaderBar : Granite.Bin {
    // Plugins segfault without full access
    public Code.FormatBar format_bar;
    public GLib.Menu share_menu;
    public Gtk.MenuButton share_menu_button;

    public Gtk.ToggleButton find_button { get; private set; }
    public Gtk.ToggleButton outline_button { get; private set; }
    public Gtk.ToggleButton sidebar_button { get; private set; }
    public Gtk.ToggleButton terminal_button { get; private set; }

    private Gtk.HeaderBar header_bar;
    private Gtk.CheckButton color_button_light;
    private Gtk.CheckButton color_button_dark;
    // The preview colors of the three scheme buttons, by button
    private HashTable<Gtk.CheckButton, Gtk.CssProvider> preview_providers =
        new HashTable<Gtk.CheckButton, Gtk.CssProvider> (direct_hash, direct_equal);

    public HeaderBar () {
        Object ();
    }

    public void pack_start (Gtk.Widget child) {
        header_bar.pack_start (child);
    }

    public void pack_end (Gtk.Widget child) {
        header_bar.pack_end (child);
    }

    construct {
        // Window controls are drawn only on the edge they belong to: the sidebar's header bar owns the
        // start edge, this one the end edge (GTK 4 would otherwise draw them on every header bar)
        header_bar = new Gtk.HeaderBar () {
            show_title_buttons = false
        };
        header_bar.pack_end (new Gtk.WindowControls (Gtk.PackType.END));
        child = header_bar;

        var app_instance = (Gtk.Application) GLib.Application.get_default ();

        var open_button = new Gtk.Button.from_icon_name ("document-open") {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_OPEN
        };
        open_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (open_button.action_name),
            _("Open a file")
        );


        var save_button = new Gtk.Button.from_icon_name ("document-save") {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_SAVE
        };
        save_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (save_button.action_name),
            _("Save this file")
        );

        var save_as_button = new Gtk.Button.from_icon_name ("document-save-as") {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_SAVE_AS
        };
        save_as_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (save_as_button.action_name),
            _("Save this file with a different name")
        );

        var revert_button = new Gtk.Button.from_icon_name ("document-revert") {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_REVERT
        };
        revert_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (revert_button.action_name),
            _("Restore this file")
        );

        share_menu = new GLib.Menu ();

        share_menu_button = new Gtk.MenuButton () {
            icon_name = "document-export",
            visible = false,
            menu_model = share_menu,
            tooltip_text = _("Share")
        };

        var zoom_out_button = new Gtk.Button.from_icon_name ("zoom-out-symbolic") {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_ZOOM_OUT
        };
        zoom_out_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (zoom_out_button.action_name),
            _("Zoom Out")
        );

        var zoom_default_button = new Gtk.Button.with_label ("100%") {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_ZOOM_DEFAULT
        };
        zoom_default_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (zoom_default_button.action_name),
            _("Zoom 1:1")
        );

        var zoom_in_button = new Gtk.Button.from_icon_name ("zoom-in-symbolic") {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_ZOOM_IN
        };
        zoom_in_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (zoom_in_button.action_name),
            _("Zoom In")
        );

        var font_size_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            homogeneous = true,
            hexpand = true,
            margin_top = 12,
            margin_end = 12,
            margin_bottom = 6,
            margin_start = 12
        };
        font_size_box.add_css_class ("linked");
        font_size_box.append (zoom_out_button);
        font_size_box.append (zoom_default_button);
        font_size_box.append (zoom_in_button);

        find_button = new Gtk.ToggleButton () {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_TOGGLE_SHOW_FIND,
            icon_name = "edit-find-on-page-symbolic"
        };
        find_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (MainWindow.ACTION_PREFIX + MainWindow.ACTION_FIND + "::"),
            _("Find on Page…")
        );

        var search_button = new Gtk.Button.from_icon_name ("edit-find-symbolic") {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_FIND_GLOBAL,
            action_target = new Variant.string ("")
        };
        search_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (search_button.action_name + "::"),
            _("Find in Project…")
        );

        var find_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            hexpand = true,
            homogeneous = true,
            margin_end = 12,
            margin_bottom = 12,
            margin_start = 12
        };
        find_box.add_css_class ("linked");
        find_box.append (find_button);
        find_box.append (search_button);

        var follow_system_switchmodelbutton = new Granite.SwitchModelButton (_("Follow System Style")) {
            margin_top = 3
        };

        // Intentionally never attached so we can have a non-selected state
        var color_button_none = new Gtk.CheckButton ();

        var color_button_white = new Gtk.CheckButton () {
            group = color_button_none,
            halign = Gtk.Align.CENTER
        };
        style_color_button (color_button_white, Scratch.Services.ColorScheme.HIGH_CONTRAST);

        color_button_light = new Gtk.CheckButton () {
            group = color_button_none,
            halign = Gtk.Align.CENTER
        };

        color_button_dark = new Gtk.CheckButton () {
            group = color_button_none,
            halign = Gtk.Align.CENTER
        };
        preview_theme_schemes ();
        Marble.DesktopTheme.get_default ().notify["name"].connect (preview_theme_schemes);

        var color_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3) {
            homogeneous = true,
            margin_top = 6,
            margin_bottom = 6
        };
        color_box.append (color_button_white);
        color_box.append (color_button_light);
        color_box.append (color_button_dark);

        var color_revealer = new Gtk.Revealer ();
        color_revealer.child = color_box;

        var menu_separator = new Gtk.Separator (Gtk.Orientation.HORIZONTAL) {
            margin_bottom = 3,
            margin_top = 3
        };

        sidebar_button = new Gtk.ToggleButton () {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_TOGGLE_SIDEBAR,
            icon_name = "panel-left-symbolic"
        };

        terminal_button = new Gtk.ToggleButton () {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_TOGGLE_TERMINAL,
            icon_name = "panel-bottom-symbolic"
        };
        terminal_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action (terminal_button.action_name),
            _("Show Terminal")
        );

        outline_button = new Gtk.ToggleButton () {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_TOGGLE_OUTLINE,
            icon_name = "panel-right-symbolic"
        };

        var panels_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            homogeneous = true,
            margin_top = 6,
            margin_end = 12,
            margin_bottom = 6,
            margin_start = 12
        };
        panels_box.add_css_class ("linked");
        panels_box.append (sidebar_button);
        panels_box.append (terminal_button);
        panels_box.append (outline_button);

        var preferences_menuitem = new Code.PopoverMenuItem (_("Preferences")) {
            action_name = MainWindow.ACTION_PREFIX + MainWindow.ACTION_PREFERENCES
        };

        var menu_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
            margin_bottom = 3
        };
        menu_box.append (font_size_box);
        menu_box.append (find_box);
        menu_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        menu_box.append (follow_system_switchmodelbutton);
        menu_box.append (color_revealer);
        menu_box.append (panels_box);
        menu_box.append (menu_separator);
        menu_box.append (preferences_menuitem);

        var menu = new Gtk.Popover () {
            child = menu_box
        };

        var app_menu = new Gtk.MenuButton () {
            icon_name = "open-menu",
            popover = menu,
            tooltip_text = _("Menu")
        };

        format_bar = new Code.FormatBar () {
            visible = false,
            valign = Gtk.Align.CENTER
        };
        header_bar.title_widget = format_bar;

        pack_start (open_button);
        pack_start (save_button);
        pack_start (save_as_button);
        pack_start (revert_button);
        pack_end (app_menu);
        pack_end (share_menu_button);

        share_menu.items_changed.connect (on_share_menu_changed);

        realize.connect (() => {
            save_button.visible = !Scratch.settings.get_boolean ("autosave");
        });

        Scratch.settings.changed["autosave"].connect (() => {
            save_button.visible = !Scratch.settings.get_boolean ("autosave");
        });

        Scratch.settings.changed["font"].connect (() => {
            var active_window = (MainWindow) app_instance.active_window;
            if (active_window != null) {
                zoom_default_button.label = "%.0f%%".printf (active_window.get_current_font_size () * 10);
            }
        });

        follow_system_switchmodelbutton.bind_property (
            "active",
            color_revealer,
            "reveal-child",
            GLib.BindingFlags.SYNC_CREATE | BindingFlags.INVERT_BOOLEAN
        );

        Scratch.settings.bind (
            "follow-system-style",
            follow_system_switchmodelbutton,
            "active",
            SettingsBindFlags.DEFAULT
        );

        switch (Scratch.settings.get_string ("style-scheme")) {
            case Scratch.Services.ColorScheme.HIGH_CONTRAST:
                color_button_white.active = true;
                break;
            case Scratch.Services.ColorScheme.LIGHT:
            case "elementary-light":
                color_button_light.active = true;
                break;
            case Scratch.Services.ColorScheme.DARK:
            case "elementary-dark":
                color_button_dark.active = true;
                break;
            default:
                color_button_none.active = true;
        }

        color_button_dark.notify["active"].connect (() => {
            if (!color_button_dark.active) {
                return;
            }

            Scratch.settings.set_boolean ("prefer-dark-style", true);
            Scratch.settings.set_string ("style-scheme", Scratch.Services.ColorScheme.DARK);
        });

        color_button_light.notify["active"].connect (() => {
            if (!color_button_light.active) {
                return;
            }

            Scratch.settings.set_boolean ("prefer-dark-style", false);
            Scratch.settings.set_string ("style-scheme", Scratch.Services.ColorScheme.LIGHT);
        });

        color_button_white.notify["active"].connect (() => {
            if (!color_button_white.active) {
                return;
            }

            Scratch.settings.set_boolean ("prefer-dark-style", false);
            Scratch.settings.set_string ("style-scheme", Scratch.Services.ColorScheme.HIGH_CONTRAST);
        });
    }

    // The Light and Dark buttons show the desktop theme's schemes
    private void preview_theme_schemes () {
        var theme = Marble.DesktopTheme.get_default ().name;
        style_color_button (color_button_light, Scratch.Services.ColorScheme.for_theme (theme, false));
        style_color_button (color_button_dark, Scratch.Services.ColorScheme.for_theme (theme, true));
    }

    private void style_color_button (Gtk.CheckButton color_button, string style_id) {
        var background = "";
        var foreground = "";

        GtkSource.StyleScheme? scheme = null;
        var sssm = GtkSource.StyleSchemeManager.get_default ();
        if (style_id in sssm.scheme_ids) {
            scheme = sssm.get_scheme (style_id);
            // We currently ship and hard-code the style schemes so can assume the "text" key
            // is present but if in future we permit the user to specify their own default
            // schemes (e.g. through separate settings keys) then this may not be the case.
            // so do a certain amount of validity checking
            var text_style = scheme.get_style ("text");
            var background_pattern_style = scheme.get_style ("background-pattern");
            if (text_style != null) {
                if (text_style.background_set) {
                    background = text_style.background;
                }

                if (text_style.foreground_set) {
                    foreground = text_style.foreground;
                }
            }

            if (background_pattern_style != null) {
                if (background == "" && background_pattern_style.background_set) {
                    background = background_pattern_style.background;
                }

                if (foreground == "" && background_pattern_style.foreground_set) {
                    foreground = background_pattern_style.foreground;
                }
            }

            //Fallback to white and grey  if necessary
            if (background == "" || background.contains ("rgba")) {
                background = "";
            }

            if (foreground == "" || foreground.contains ("rgba")) {
                foreground = "";
            }
        }

        if (background != "" && foreground != "") {
            var style_css = """
            .color-button radio {
                background-color: %s;
                color: %s;
                padding: 10px;
                -gtk-icon-shadow: none;
            }
        """.printf (background, foreground);

            var css_provider = preview_providers[color_button];
            if (css_provider == null) {
                css_provider = new Gtk.CssProvider ();
                preview_providers[color_button] = css_provider;
                color_button.add_css_class (Granite.STYLE_CLASS_COLOR_BUTTON);
                color_button.get_style_context ().add_provider (css_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
            }
            css_provider.load_from_string (style_css);
            color_button.tooltip_text = scheme.name;
        } else if (scheme != null || background == "" || foreground == "") {
            //Fallback to standard radio buttons (should not happen)
            switch (style_id) {
                case Scratch.Services.ColorScheme.HIGH_CONTRAST:
                    color_button.label = _("Contrast");
                    break;
                case "watson-light":
                case "tokyo-day":
                    color_button.label = _("Light");
                    break;
                default:
                    color_button.label = _("Dark");
                    break;
            }
        }
    }

    private void on_share_menu_changed () {
        if (share_menu.get_n_items () > 0) {
            share_menu_button.visible = true;
        } else {
            share_menu_button.visible = false;
        }
    }

    public void document_available (bool has_document) {
        if (has_document) {
            format_bar.visible = true;
        } else {
            format_bar.visible = false;
        }
    }

    public void set_document_focus (Scratch.Services.Document doc) {
        format_bar.set_document (doc);
    }
}
