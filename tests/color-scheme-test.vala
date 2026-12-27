// Which editor colour scheme goes with which setting and desktop theme, and that the schemes can be read

using Scratch.Services;

private const string[] SCHEMES = { "watson-light", "watson-dark", "tokyo-day", "tokyo-night" };

private void the_schemes_of_each_theme () {
    assert_cmpstr (ColorScheme.for_theme ("watson", false), CompareOperator.EQ, "watson-light");
    assert_cmpstr (ColorScheme.for_theme ("watson", true), CompareOperator.EQ, "watson-dark");
    assert_cmpstr (ColorScheme.for_theme ("stained-glass", false), CompareOperator.EQ, "watson-light");
    assert_cmpstr (ColorScheme.for_theme ("stained-glass", true), CompareOperator.EQ, "watson-dark");
    assert_cmpstr (ColorScheme.for_theme ("tokyo", false), CompareOperator.EQ, "tokyo-day");
    assert_cmpstr (ColorScheme.for_theme ("tokyo", true), CompareOperator.EQ, "tokyo-night");
}

private void what_the_settings_show () {
    // Following the system, the stored scheme doesn't count
    assert_cmpstr (ColorScheme.resolve ("classic", true, true, "tokyo"), CompareOperator.EQ, "tokyo-night");
    assert_cmpstr (ColorScheme.resolve ("classic", true, false, "watson"), CompareOperator.EQ, "watson-light");

    // Light and Dark, as stored now and before, are the theme's
    foreach (unowned var light in new string[] { "watson-light", "elementary-light" }) {
        assert_cmpstr (ColorScheme.resolve (light, false, true, "tokyo"), CompareOperator.EQ, "tokyo-day");
    }
    foreach (unowned var dark in new string[] { "watson-dark", "elementary-dark" }) {
        assert_cmpstr (ColorScheme.resolve (dark, false, false, "tokyo"), CompareOperator.EQ, "tokyo-night");
    }

    // Anything else chosen stays
    foreach (unowned var chosen in new string[] { "elementary-highcontrast-light", "solarized-dark", "tokyo-night" }) {
        assert_cmpstr (ColorScheme.resolve (chosen, false, true, "watson"), CompareOperator.EQ, chosen);
    }
}

// WCAG 2's contrast ratio between two "#rrggbb" colours
private double contrast (string a, string b) {
    var one = luminance (a) + 0.05;
    var other = luminance (b) + 0.05;
    return double.max (one, other) / double.min (one, other);
}

private double luminance (string color) {
    var rgba = Gdk.RGBA ();
    assert_true (rgba.parse (color));
    return 0.2126 * linear (rgba.red) + 0.7152 * linear (rgba.green) + 0.0722 * linear (rgba.blue);
}

private double linear (double channel) {
    return channel <= 0.04045 ? channel / 12.92 : Math.pow ((channel + 0.055) / 1.055, 2.4);
}

private void text_is_readable_in_every_scheme () {
    var manager = new GtkSource.StyleSchemeManager ();
    manager.set_search_path ({ Environment.get_variable ("STYLES_DIR") });

    foreach (unowned var id in SCHEMES) {
        var scheme = manager.get_scheme (id);
        assert_nonnull (scheme);
        var text = scheme.get_style ("text");
        var line = scheme.get_style ("current-line").background;

        foreach (unowned var name in new string[] {
            "text", "cursor", "secondary-cursor", "current-line-number", "line-numbers", "draw-spaces", "right-margin",
            "bracket-match", "bracket-mismatch", "search-match", "def:comment", "def:constant", "def:string",
            "def:character", "def:special-char", "def:number", "def:boolean", "def:identifier", "def:function",
            "def:statement", "def:keyword", "def:type", "def:operator", "def:preprocessor", "def:error", "def:note",
            "def:strong-emphasis", "def:inline-code", "def:link-text", "def:link-symbol", "def:link-destination",
            "def:heading", "def:thematic-break", "def:preformatted-section", "def:list-marker", "diff:added-line",
            "diff:removed-line", "diff:changed-line", "xml:tags", "xml:attribute-name", "xml:namespace",
            "latex:command", "sh:variable"
        }) {
            var style = scheme.get_style (name);
            assert_nonnull (style);
            var foreground = style.foreground;
            assert_nonnull (foreground);
            var background = style.background_set ? style.background : text.background;
            if (contrast (foreground, background) < 4.5) {
                error ("%s %s: %s has too little contrast on %s", id, name, foreground, background);
            }
            // Text is also read on the line the cursor is on
            if (!style.background_set && contrast (foreground, line) < 4.5) {
                error ("%s %s: %s has too little contrast on the current line, %s", id, name, foreground, line);
            }
        }

        // Selected text keeps its colours
        assert_true (contrast (text.foreground, scheme.get_style ("selection").background) >= 4.5);
    }
}

public static int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/color-scheme/themes", the_schemes_of_each_theme);
    Test.add_func ("/color-scheme/settings", what_the_settings_show);
    Test.add_func ("/color-scheme/contrast", text_is_readable_in_every_scheme);
    return Test.run ();
}
