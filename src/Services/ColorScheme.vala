/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/**
 * Which editor colour scheme to use. The light and dark choices go with the desktop theme (data/styles); a scheme
 * chosen otherwise, such as high contrast, is used as it is.
 */
namespace Scratch.Services.ColorScheme {
    public const string HIGH_CONTRAST = "elementary-highcontrast-light";
    /** What the Light and Dark choices are stored as, whatever the theme. */
    public const string LIGHT = "watson-light";
    public const string DARK = "watson-dark";
    // How earlier versions stored them
    private const string OLD_LIGHT = "elementary-light";
    private const string OLD_DARK = "elementary-dark";

    /** The scheme of a desktop theme. Stained Glass shares Watson's. */
    public string for_theme (string desktop_theme, bool dark) {
        if (desktop_theme == Marble.DesktopTheme.TOKYO) {
            return dark ? "tokyo-night" : "tokyo-day";
        }
        return dark ? DARK : LIGHT;
    }

    /** The scheme to show for the stored `style-scheme` and `follow-system-style` settings. */
    public string resolve (string setting, bool follow_system, bool system_dark, string desktop_theme) {
        if (follow_system) {
            return for_theme (desktop_theme, system_dark);
        }
        switch (setting) {
            case LIGHT:
            case OLD_LIGHT:
                return for_theme (desktop_theme, false);
            case DARK:
            case OLD_DARK:
                return for_theme (desktop_theme, true);
            default:
                return setting;
        }
    }

    /** The scheme to show now. */
    public string current () {
        return resolve (
            Scratch.settings.get_string ("style-scheme"),
            Scratch.settings.get_boolean ("follow-system-style"),
            Granite.Settings.get_default ().prefers_color_scheme == Granite.Settings.ColorScheme.DARK,
            Marble.DesktopTheme.get_default ().name
        );
    }
}
