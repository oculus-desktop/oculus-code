/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. <https://elementary.io>
 *
 * Authored by: Jeremy Wootten <jeremywootten@gmail.com>
 */

public class Scratch.Widgets.GitGutterRenderer : GtkSource.GutterRenderer {
    // These style_ids must be present in the "classic" SourceStyleScheme (or allowed Code SourceStyleSchemes) to avoid terminal spam)
    public const string ADDED_STYLE_ID = "diff:added-line";
    public const string REMOVED_STYLE_ID = "diff:removed-line";
    public const string CHANGED_STYLE_ID = "diff:changed-line";
    public const string REPLACES_DELETED_STYLE_ID = "diff:special-case";
    public const string NONE_STYLE_ID = "background-pattern";

    private static GtkSource.StyleScheme? fallback_scheme;

    public Gee.HashMap<int, Services.VCStatus> line_status_map;
    public Gee.HashMap<Services.VCStatus, Gdk.RGBA?> status_color_map;
    public FolderManager.ProjectFolderItem? project { get; set; default = null; }

    static construct {
        fallback_scheme = GtkSource.StyleSchemeManager.get_default ().get_scheme ("classic"); // We can assume this always exists
    }

    construct {
        line_status_map = new Gee.HashMap<int, Services.VCStatus> ();
        status_color_map = new Gee.HashMap<Services.VCStatus, Gdk.RGBA?> ();

        width_request = 5;
        set_visible (true);
    }

    public void set_style_scheme (GtkSource.StyleScheme? scheme) {
        update_status_color_map (Services.VCStatus.ADDED, scheme, ADDED_STYLE_ID);
        update_status_color_map (Services.VCStatus.REMOVED, scheme, REMOVED_STYLE_ID);
        update_status_color_map (Services.VCStatus.CHANGED, scheme, CHANGED_STYLE_ID);
        update_status_color_map (Services.VCStatus.REPLACES_DELETED, scheme, REPLACES_DELETED_STYLE_ID);
        update_status_color_map (Services.VCStatus.NONE, scheme, NONE_STYLE_ID, false);
    }

    private void update_status_color_map (Services.VCStatus status,
                                          GtkSource.StyleScheme? scheme,
                                          string style_id,
                                          bool use_foreground = true) {

        GtkSource.Style style = null;
        if (scheme != null) {
            style = scheme.get_style (style_id);
            if (style != null) {
                if (use_foreground && style.foreground == null || !use_foreground && style.background == null) {
                    style = null;
                }
            }
        }

        if (style == null) {
            style = fallback_scheme.get_style (style_id);
        }

        var color = Gdk.RGBA ();
        color.parse (use_foreground ? style.foreground : style.background);
        status_color_map.set (status, color);
    }

    public override void snapshot_line (Gtk.Snapshot snapshot, GtkSource.GutterLines lines, uint line) {
        //Gutter and diff lines numbers start at one, source lines start at 0
        var gutter_line_no = (int) line + 1;
        Services.VCStatus status = Services.VCStatus.NONE;
        if (line_status_map.has_key (gutter_line_no)) {
            status = line_status_map[gutter_line_no];
        }

        Gdk.RGBA? color = status_color_map[status];
        if (color == null) {
            return;
        }

        int y, height;
        lines.get_line_yrange (line, GtkSource.GutterRendererAlignmentMode.CELL, out y, out height);
        snapshot.append_color (color, Graphene.Rect ().init (0, y, get_width (), height));
    }
}
