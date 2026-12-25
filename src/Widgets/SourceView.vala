// -*- Mode: vala; indent-tabs-mode: nil; tab-width: 4 -*-
/*
* Copyright (c) 2013 Mario Guerriero <mefrio.g@gmail.com>
*               2017–2026 elementary, Inc. <https://elementary.io>
*
* This program is free software; you can redistribute it and/or
* modify it under the terms of the GNU General Public
* License as published by the Free Software Foundation; either
* version 3 of the License, or (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
* General Public License for more details.
*
* You should have received a copy of the GNU General Public
* License along with this program; if not, write to the
* Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
* Boston, MA 02110-1301 USA
*/

namespace Scratch.Widgets {
    public class SourceView : GtkSource.View {
        public GtkSource.LanguageManager manager;
        public GtkSource.StyleSchemeManager style_scheme_manager;
        public Gtk.CssProvider font_css_provider;
        public Gtk.TextTag warning_tag;
        public Gtk.TextTag error_tag;

        public GLib.File location { get; set; }
        public FolderManager.ProjectFolderItem project { get; set; default = null; }
        public SimpleActionGroup actions { get; construct; }

        private string font;
        private uint selection_changed_timer = 0;
        private uint size_allocate_timer = 0;
        private Gtk.TextIter last_select_start_iter;
        private Gtk.TextIter last_select_end_iter;
        private string selected_text = "";
        private GitGutterRenderer git_diff_gutter_renderer;
        private NavMarkGutterRenderer navmark_gutter_renderer;
        private Gtk.EventControllerKey key_controller;
        private Scratch.Services.InlineCompletion? inline_completion = null;

        // Grey suggestion drawn after the cursor (inline completions); set by InlineCompletion
        private string _ghost_text = "";
        public string ghost_text {
            get { return _ghost_text; }
            set {
                if (_ghost_text != value) {
                    _ghost_text = value;
                    queue_draw ();
                }
            }
        }

        private const uint THROTTLE_MS = 400;

        protected static Scratch.Application application;

        public signal void style_changed (GtkSource.StyleScheme style);
        // "selection_changed" signal now only emitted when the selected text changes (position ignored).
        // Listened to by searchbar and highlight word selection plugin
        public signal void selection_changed (Gtk.TextIter start_iter, Gtk.TextIter end_iter);

        //lang can be null, in the case of *No highlight style* aka Normal text
        public GtkSource.Language? language {
            set {
                ((GtkSource.Buffer) buffer).language = value;
            }

            get {
                return ((GtkSource.Buffer) buffer).language;
            }
        }

        public int cursor_position {
            get {
                return buffer.cursor_position;
            }

            set {
                // Values of -1 and greater than number of characters
                // in the buffer place the cursor at the end of the buffer.
                // Ignore lower values
                if (value <= -2) {
                    return;
                }

                Gtk.TextIter iter;
                buffer.get_iter_at_offset (out iter, value);
                buffer.place_cursor (iter);
                Idle.add (() => {
                    scroll_to_iter (iter, 0.25, false, 0, 0);
                    return Source.REMOVE;
                });
            }
        }

        public SourceView () {
            Object (
                show_line_numbers: true,
                smart_backspace: true,
                smart_home_end: GtkSource.SmartHomeEndType.BEFORE,
                wrap_mode: Gtk.WrapMode.WORD
            );
        }

        construct {
            application = (Scratch.Application) (GLib.Application.get_default ());
            space_drawer.enable_matrix = true;

            hexpand = true;
            vexpand = true;
            manager = GtkSource.LanguageManager.get_default ();
            style_scheme_manager = new GtkSource.StyleSchemeManager ();

            font_css_provider = new Gtk.CssProvider ();
            get_style_context ().add_provider (font_css_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);

            var source_buffer = new GtkSource.Buffer (null);
            set_buffer (source_buffer);
            source_buffer.highlight_syntax = Scratch.settings.get_boolean ("syntax-highlighting");
            source_buffer.mark_set.connect (on_mark_set);
            source_buffer.mark_deleted.connect (on_mark_deleted);
            highlight_current_line = true;

            var draw_spaces_tag = new GtkSource.Tag ("draw_spaces");
            draw_spaces_tag.draw_spaces = true;
            source_buffer.tag_table.add (draw_spaces_tag);

            // Make the gutter renderer and insert into the left side of the source view.
            git_diff_gutter_renderer = new GitGutterRenderer ();
            navmark_gutter_renderer = new NavMarkGutterRenderer (source_buffer);

            get_gutter (Gtk.TextWindowType.LEFT).insert (git_diff_gutter_renderer, 10);
            get_gutter (Gtk.TextWindowType.LEFT).insert (navmark_gutter_renderer, -48);

            smart_home_end = GtkSource.SmartHomeEndType.AFTER;

            // Create common tags
            warning_tag = new Gtk.TextTag ("warning_bg");
            warning_tag.underline = Pango.Underline.ERROR;
            warning_tag.underline_rgba = Gdk.RGBA () { red = 0.13f, green = 0.55f, blue = 0.13f, alpha = 1.0f };

            error_tag = new Gtk.TextTag ("error_bg");
            error_tag.underline = Pango.Underline.ERROR;

            source_buffer.tag_table.add (error_tag);
            source_buffer.tag_table.add (warning_tag);

            inline_completion = new Scratch.Services.InlineCompletion (this);

            restore_settings ();
            settings.changed.connect ((key) => {
                // Which files are open says nothing about the editor, and restoring here would undo the indentation
                // that plugins (.editorconfig, detected indentation) chose for this file
                if (key != "focused-document" && key != "opened-files") {
                    restore_settings ();
                }
            });

            var granite_settings = Granite.Settings.get_default ();
            granite_settings.notify["prefers-color-scheme"].connect (restore_settings);


            cut_clipboard.connect (() => {
                if (!Scratch.settings.get_boolean ("smart-cut-copy")) {
                    return;
                }

                /* If no text is selected, cut the current line */
                if (!buffer.has_selection) {
                    Gtk.TextIter iter_start, iter_end;

                    if (get_current_line (out iter_start, out iter_end)) {
                        var clipboard = get_clipboard ();
                        string cut_text = iter_start.get_slice (iter_end);

                        buffer.begin_user_action ();
                        clipboard.set_text (cut_text);
                        buffer.delete_range (iter_start, iter_end);
                        buffer.end_user_action ();
                    }
                }
            });

            copy_clipboard.connect (() => {
                if (!Scratch.settings.get_boolean ("smart-cut-copy")) {
                    return;
                }

                /* If no text is selected, copy the current line */
                if (!buffer.has_selection) {
                    Gtk.TextIter iter_start, iter_end;

                    if (get_current_line (out iter_start, out iter_end)) {
                        var clipboard = get_clipboard ();
                        string copy_text = iter_start.get_slice (iter_end);

                        clipboard.set_text (copy_text);
                    }
                }
            });

            // Actions and menumodel for additional context menu items
            var sort_action = new SimpleAction ("sort-lines", null);
            var mark_action = new SimpleAction ("mark", null);
            var next_mark_action = new SimpleAction ("next-mark", null);
            var prev_mark_action = new SimpleAction ("prev-mark", null);
            var toggle_comment_action = new SimpleAction ("toggle-comment", null);
            var go_to_matching_action = new SimpleAction ("go-to-matching", null);
            var change_case_action = new SimpleAction ("change-case", VariantType.STRING);
            change_case_action.set_enabled (false);

            actions = new SimpleActionGroup ();
            actions.add_action (sort_action);
            actions.add_action (mark_action);
            actions.add_action (next_mark_action);
            actions.add_action (prev_mark_action);
            actions.add_action (toggle_comment_action);
            actions.add_action (go_to_matching_action);
            actions.add_action (change_case_action);

            insert_action_group ("sourceview", actions);
            sort_action.activate.connect (sort_selected_lines);
            mark_action.activate.connect (add_mark_at_cursor);
            next_mark_action.activate.connect (goto_next_mark);
            prev_mark_action.activate.connect (goto_previous_mark);
            toggle_comment_action.activate.connect (() => {
                CommentToggler.toggle_comment (buffer as GtkSource.Buffer);
            });
            go_to_matching_action.activate.connect (() => {
                goto_matching ();
            });
            change_case_action.activate.connect ((param) => {
                Gtk.TextIter start, end;
                if (!buffer.get_selection_bounds (out start, out end)) {
                    return;
                }

                switch (param.get_string ()) {
                    case "upper":
                        ((GtkSource.Buffer) buffer).change_case (GtkSource.ChangeCaseType.UPPER, start, end);
                        break;
                    case "lower":
                        ((GtkSource.Buffer) buffer).change_case (GtkSource.ChangeCaseType.LOWER, start, end);
                        break;
                    case "toggle":
                        ((GtkSource.Buffer) buffer).change_case (GtkSource.ChangeCaseType.TOGGLE, start, end);
                        break;
                    case "title":
                        ((GtkSource.Buffer) buffer).change_case (GtkSource.ChangeCaseType.TITLE, start, end);
                        break;
                }
            });

            var change_case_menu = new Menu ();
            change_case_menu.append (_("All Upper Case"), "sourceview.change-case('upper')");
            change_case_menu.append (_("All Lower Case"), "sourceview.change-case('lower')");
            change_case_menu.append (_("Invert Case"), "sourceview.change-case('toggle')");
            change_case_menu.append (_("Title Case"), "sourceview.change-case('title')");

            var extra_menu = new Menu ();
            extra_menu.append_submenu (_("Change Case"), change_case_menu);
            extra_menu.append (_("Sort Lines"), "sourceview.sort-lines");
            extra_menu.append (_("Mark Line"), "sourceview.mark");
            extra_menu.append (_("Previous Mark"), "sourceview.next-mark");
            extra_menu.append (_("Next Mark"), "sourceview.prev-mark");
            extra_menu.append (_("Toggle Comment"), "sourceview.toggle-comment");
            extra_menu.append (_("Goto Matching Bracket"), "sourceview.go-to-matching");
            this.extra_menu = extra_menu;

            // enable/disable action depending on changes to language, selection, marks in document
            buffer.notify["has-selection"].connect (() => {
                sort_action.set_enabled (buffer.has_selection);
                change_case_action.set_enabled (buffer.has_selection);
            });
            buffer.notify["language"].connect (() => {
                toggle_comment_action.set_enabled (CommentToggler.language_has_comments (((GtkSource.Buffer)buffer).language));
            });
            buffer.notify_property ("has-selection");
            buffer.notify_property ("language");

            navmark_gutter_renderer.notify["has-marks"].connect (() => {
                next_mark_action.set_enabled (navmark_gutter_renderer.has_marks);
                prev_mark_action.set_enabled (next_mark_action.get_enabled ());
            });
            navmark_gutter_renderer.notify_property ("has-marks");

            // Handle context menu shortcuts here.
            key_controller = new Gtk.EventControllerKey () {
                propagation_phase = CAPTURE
            };
            add_controller (key_controller);
            key_controller.key_pressed.connect ((kv, kc, state) => {
                if (!is_focus ()) {
                    return false;
                }

                // Tab is not a valid accelerator for GTK, so the ghost text keys are checked before that test
                if (ghost_text != "" && (state & Gtk.accelerator_get_default_mod_mask ()) == 0) {
                    if (kv == Gdk.Key.Tab) {
                        return accept_ghost_text ();
                    }

                    if (kv == Gdk.Key.Escape) {
                        return dismiss_ghost_text ();
                    }
                }

                if (!Gtk.accelerator_valid (kv, state)) {
                    return false;
                }

                var mods = (state & Gtk.accelerator_get_default_mod_mask ());
                var accel = Gtk.accelerator_name (kv, mods);
                switch (accel) {
                    case "F5":
                        sort_selected_lines ();
                        return true;
                    case "<Alt>equal":
                            add_mark_at_cursor ();
                            return true;
                    case "<Alt>Left":
                            goto_next_mark ();
                            return true;
                    case "<Alt>Right":
                            goto_previous_mark ();
                            return true;
                    case "<Primary>m":
                    case "<Primary>slash":
                            CommentToggler.toggle_comment (buffer as GtkSource.Buffer);
                            return true;
                    case "<Primary><Shift>i":
                            goto_matching ();
                            return true;
                    default:
                        break;
                }

                return false;
            });

            application.notify["system-monospace-font"].connect (() => {
                if (Scratch.settings.get_boolean ("use-system-font")) {
                    update_font ();
                }
            });
        }

        public bool accept_ghost_text () {
            return inline_completion != null && inline_completion.accept ();
        }

        public bool dismiss_ghost_text () {
            if (inline_completion == null || ghost_text == "") {
                return false;
            }
            inline_completion.clear ();
            return true;
        }

        public override void snapshot_layer (Gtk.TextViewLayer layer, Gtk.Snapshot snapshot) {
            base.snapshot_layer (layer, snapshot);
            if (layer != Gtk.TextViewLayer.ABOVE_TEXT || _ghost_text == "") {
                return;
            }

            Gtk.TextIter iter;
            buffer.get_iter_at_mark (out iter, buffer.get_insert ());
            Gdk.Rectangle rect;
            get_iter_location (iter, out rect);

            var color = get_color ();
            color.alpha = 0.5f;
            var lines = _ghost_text.split ("\n");

            // The first line continues the cursor's line
            var first = create_pango_layout (lines[0]);
            snapshot.save ();
            snapshot.translate (Graphene.Point () { x = rect.x, y = rect.y });
            snapshot.append_layout (first, color);
            snapshot.restore ();
            if (lines.length == 1) {
                return;
            }

            // The others are drawn over the lines below, from the start of the line, on the editor's own background
            // so the code underneath does not show through
            Gtk.TextIter line_start = iter;
            line_start.set_line_offset (0);
            Gdk.Rectangle start_rect;
            get_iter_location (line_start, out start_rect);
            var background = Gdk.RGBA () { red = 1f, green = 1f, blue = 1f, alpha = 1f };
            var style = ((GtkSource.Buffer) buffer).style_scheme != null
                ? ((GtkSource.Buffer) buffer).style_scheme.get_style ("text") : null;
            if (style != null && style.background_set) {
                background.parse (style.background);
            }

            var top = rect.y + rect.height;
            snapshot.append_color (background, Graphene.Rect () {
                origin = { start_rect.x, top },
                size = { visible_rect_width (), rect.height * (lines.length - 1) }
            });
            var rest = create_pango_layout (string.joinv ("\n", lines[1:lines.length]));
            snapshot.save ();
            snapshot.translate (Graphene.Point () { x = start_rect.x, y = top });
            snapshot.append_layout (rest, color);
            snapshot.restore ();
        }

        private float visible_rect_width () {
            Gdk.Rectangle visible;
            get_visible_rect (out visible);
            return visible.x + visible.width;
        }

        public override void size_allocate (int width, int height, int baseline) {
            base.size_allocate (width, height, baseline);
            // Throttle for performance
            if (size_allocate_timer == 0) {
                size_allocate_timer = Timeout.add (THROTTLE_MS, () => {
                    size_allocate_timer = 0;
                    bottom_margin = calculate_bottom_margin (height);
                    return GLib.Source.REMOVE;
                });
            }
        }

        private bool get_current_line (out Gtk.TextIter start, out Gtk.TextIter end) {
            buffer.get_iter_at_offset (out start, buffer.cursor_position);
            start.backward_chars (start.get_line_offset ());
            end = start;
            end.forward_line ();

            // Have we returned valid iters?
            return !start.equal (end);
        }

        public void change_syntax_highlight_from_file (File file) {
            try {
                var info = file.query_info ("standard::*", FileQueryInfoFlags.NONE, null);
                var mime_type = ContentType.get_mime_type (
                    info.get_attribute_as_string (FileAttribute.STANDARD_CONTENT_TYPE)
                );
                language = manager.guess_language (file.get_path (), mime_type);
            } catch (Error e) {
                critical (e.message);
            }

            // Fake file type detection
            // "Not all files are equal"
            if (file.get_basename () == "CMakeLists.txt") {
                language = manager.get_language ("cmake");
            }

        }

        private void restore_settings () {
            auto_indent = Scratch.settings.get_boolean ("auto-indent");
            show_right_margin = Scratch.settings.get_boolean ("show-right-margin");
            right_margin_position = Scratch.settings.get_int ("right-margin-position");
            insert_spaces_instead_of_tabs = Scratch.settings.get_boolean ("spaces-instead-of-tabs");
            var source_buffer = (GtkSource.Buffer) buffer;
            source_buffer.highlight_matching_brackets = Scratch.settings.get_boolean ("highlight-matching-brackets");
            source_buffer.highlight_syntax = Scratch.settings.get_boolean ("syntax-highlighting");
            space_drawer.enable_matrix = false;
            switch ((ScratchDrawSpacesState) Scratch.settings.get_enum ("draw-spaces")) {
                case ScratchDrawSpacesState.ALWAYS:
                    space_drawer.set_types_for_locations (
                        GtkSource.SpaceLocationFlags.ALL,
                        GtkSource.SpaceTypeFlags.SPACE | GtkSource.SpaceTypeFlags.TAB
                    );
                    break;
                case ScratchDrawSpacesState.FOR_SELECTION:
                case ScratchDrawSpacesState.CURRENT:
                    space_drawer.set_types_for_locations (
                        GtkSource.SpaceLocationFlags.ALL,
                        GtkSource.SpaceTypeFlags.NONE
                    );
                    space_drawer.set_types_for_locations (
                        GtkSource.SpaceLocationFlags.TRAILING,
                        GtkSource.SpaceTypeFlags.SPACE | GtkSource.SpaceTypeFlags.TAB
                    );
                    break;
                default:
                    space_drawer.set_types_for_locations (
                        GtkSource.SpaceLocationFlags.ALL,
                        GtkSource.SpaceTypeFlags.NONE
                    );
                    break;
            }

            space_drawer.enable_matrix = true;
            update_draw_spaces ();


            tab_width = (uint) Scratch.settings.get_int ("indent-width");
            if (Scratch.settings.get_boolean ("line-wrap")) {
                set_wrap_mode (Gtk.WrapMode.WORD);
            } else {
                set_wrap_mode (Gtk.WrapMode.NONE);
            }

            update_font ();

            if (settings.get_boolean ("follow-system-style")) {
                var system_prefers_dark = Granite.Settings.get_default ().prefers_color_scheme == Granite.Settings.ColorScheme.DARK;
                if (system_prefers_dark) {
                    source_buffer.style_scheme = style_scheme_manager.get_scheme ("elementary-dark");
                } else {
                    source_buffer.style_scheme = style_scheme_manager.get_scheme ("elementary-light");
                }
            } else {
                var scheme = style_scheme_manager.get_scheme (Scratch.settings.get_string ("style-scheme"));
                source_buffer.style_scheme = scheme ?? style_scheme_manager.get_scheme ("classic");
            }

            git_diff_gutter_renderer.set_style_scheme (source_buffer.style_scheme);
            style_changed (source_buffer.style_scheme);
        }

        private void update_font () {
            if (Scratch.settings.get_boolean ("use-system-font")) {
                font = application.system_monospace_font;
            } else {
                font = Scratch.settings.get_string ("font");
            }

            /* Convert font description to css equivalent and apply to the .view node */
            var font_css = string.join (" ",
                ".view {",
                Scratch.Utils.pango_font_description_to_css (Pango.FontDescription.from_string (font)),
                "}"
            );

            font_css_provider.load_from_string (font_css);
        }

        public void go_to_line (int line, int offset = 0) {
            Gtk.TextIter it;
            buffer.get_iter_at_line (out it, line - 1);
            // Ensures offset is set to start of line when column is not set
            // offset = column - 1
            it.forward_chars (offset == -1 ? 0 : offset);
            scroll_to_iter (it, 0, false, 0, 0);
            buffer.place_cursor (it);
        }

        public string get_selected_text (bool replace_new_line = true) {
            Gtk.TextIter start, end;
            buffer.get_selection_bounds (out start, out end);
            string selected = buffer.get_text (start, end, true);
            if (replace_new_line) {
                return selected.chomp ().replace ("\n", " ");
            }

            return selected;
        }

        private int get_selected_line_count () {
            Gtk.TextIter start, end;
            buffer.get_selection_bounds (out start, out end);

            if (!start.equal (end)) {
                string selected = buffer.get_text (start, end, true);
                string[] lines = Regex.split_simple ("""\R""", selected);
                return lines.length;
            }

            return 0;
        }

        // If selected text does not exists duplicate current line.
        // If selected text is only in one line duplicate in place.
        // If selected text covers more than one line, duplicate all lines complete.
        public void duplicate_selection () {
            Gtk.TextIter? start = null;
            Gtk.TextIter? end = null;
            int selection_start_offset = 0;
            int selection_end_offset = 0;
            int start_line, end_line;
            var selection = get_selected_text ();

            if (selection != "") {
                buffer.get_selection_bounds (out start, out end);
                start_line = start.get_line ();
                end_line = end.get_line ();
                if (start_line != end_line) {
                    buffer.get_iter_at_line (out start, start_line);
                    buffer.get_iter_at_line (out end, end_line);
                    end.forward_to_line_end ();
                    //We do it this way to ensure creation of new line if selected lines include the last in buffer
                    selection = "\n" + buffer.get_text (start, end, true);
                }

                selection_start_offset = start.get_offset ();
                selection_end_offset = end.get_offset ();
            } else {
                buffer.get_iter_at_mark (out start, buffer.get_insert ());
                start.backward_chars (start.get_line_offset ());
                end = start.copy ();
                end.forward_chars (end.get_chars_in_line ());
                if (end.get_line () != start.get_line ()) { // Line lacked final return character
                    end.backward_char ();
                }

                selection = "\n" + buffer.get_text (start, end, true);
            }

            buffer.insert (ref end, selection, -1);
            // Re-establish any pre-exising selection (we do not want duplicate text selected)
            if (selection_start_offset > 0 || selection_end_offset > 0) {
                buffer.get_iter_at_offset (out start, selection_start_offset);
                buffer.get_iter_at_offset (out end, selection_end_offset);
                buffer.select_range (start, end);
            }
        }

        public void sort_selected_lines () {
            Gtk.TextIter start, end;
            buffer.get_selection_bounds (out start, out end);

            if (!start.equal (end)) {
                if (!start.starts_line ()) {
                    start.backward_chars (start.get_line_offset ());
                }

                // Go to the start of the next line so we get the newline character
                if (!end.starts_line ()) {
                    end.forward_line ();
                }

                bool end_included = end.is_end ();
                string selected = buffer.get_text (start, end, true);
                string[] lines = Regex.split_simple ("""(\R)""", selected);

                // We have two array elements for every line, don't continue if we have only 1 line
                if (lines.length <= 3) {
                    return;
                }

                // The split lines are split into pairs of the line's content and the newline character(s), so join them
                // back together as standalone lines again
                var line_array = new Gee.ArrayList<string> ();
                for (int i = 0; i < lines.length; i+= 2) {
                    if (i + 1 <= lines.length - 1) {
                        line_array.add (lines[i] + lines[i + 1]);
                    } else if (i == lines.length - 1 && end_included) {
                        // If this is the EOF line, give it a newline character copied from the line above
                        line_array.add (lines[i] + lines[i - 1]);
                    } else {
                        break;
                    }
                }

                line_array.sort ((a, b) => {
                    return a.collate (b);
                });

                // Strip the newline off the new last line in the file if we need to
                if (end_included) {
                    var orig_end = line_array[line_array.size - 1];
                    if (Regex.match_simple ("""\R""", orig_end)) {
                        line_array[line_array.size - 1] = Regex.split_simple ("""\R""", orig_end)[0];
                    }
                }

                var sorted = string.joinv ("", line_array.to_array ());
                buffer.begin_user_action ();
                buffer.@delete (ref start, ref end);
                buffer.insert_at_cursor (sorted, -1);
                buffer.end_user_action ();
            }
        }

        public void clear_selected_lines () {
            buffer.begin_user_action ();
            bool has_selection = buffer.has_selection;

            if (has_selection) {
                //Delete selected lines
                buffer.delete_selection (true, true);
            }

            //Clear current line.
            Gtk.TextIter start, end;
            get_current_line (out start, out end);
            end.backward_char ();

            //If line was empty to begin with, remove it entirely
            if (!has_selection && end.equal (start)) {
                end.forward_char ();
            }

            buffer.@delete (ref start, ref end);
            buffer.end_user_action ();
        }

        public void select_range (SelectionRange range) {
            if (range.start_line < 0) {
                return;
            }

            Gtk.TextIter start_iter;
            buffer.get_start_iter (out start_iter);
            start_iter.set_line (range.start_line - 1);

            if (range.start_column > 0) {
                start_iter.set_visible_line_offset (range.start_column - 1);
            }

            Gtk.TextIter end_iter = start_iter.copy ();
            if (range.end_line > 0) {
                end_iter.set_line (range.end_line - 1);

                if (range.end_column > 0) {
                    end_iter.set_visible_line_offset (range.end_column - 1);
                }
            }

            buffer.select_range (start_iter, end_iter);
            Idle.add (() => {
                scroll_to_iter (end_iter, 0.25, false, 0, 0);
                return Source.REMOVE;
            });
        }

        public void set_text (string text, bool opening = true) {
            var source_buffer = (GtkSource.Buffer) buffer;
            if (opening) {
                source_buffer.begin_irreversible_action ();
            }

            source_buffer.text = text;

            if (opening) {
                source_buffer.end_irreversible_action ();
            }

            Gtk.TextIter? start = null;
            buffer.get_start_iter (out start);
            buffer.place_cursor (start);
        }

        public string get_text () {
            return buffer.text;
        }

        public void add_mark_at_cursor () {
            Gtk.TextIter? cur_iter = null;
            buffer.get_iter_at_offset (out cur_iter, cursor_position);
            var cur_line = cur_iter.get_line ();
            navmark_gutter_renderer.add_mark_at_line (cur_line);
        }

        public void goto_previous_mark () {
            goto_nearest_mark (true);
        }

        public void goto_next_mark () {
            goto_nearest_mark (false);
        }

        private void goto_nearest_mark (bool before) {
            Gtk.TextIter? start, end;
            int line;
            if (get_current_line (out start, out end)) {
                navmark_gutter_renderer.get_nearest_marked_line (start.get_line (), before, out line);
                    Gtk.TextIter? iter;
                    buffer.get_iter_at_line (out iter, line);
                    if (iter != null) {
                        cursor_position = iter.get_offset ();
                    }
            }
        }

        private void update_draw_spaces () {
            Gtk.TextIter doc_start, doc_end;
            buffer.get_start_iter (out doc_start);
            buffer.get_end_iter (out doc_end);
            buffer.remove_tag_by_name ("draw_spaces", doc_start, doc_end);

            Gtk.TextIter start, end;
            var selection = buffer.get_selection_bounds (out start, out end);
            var draw_spaces_state = (ScratchDrawSpacesState) Scratch.settings.get_enum ("draw-spaces");
            /* Draw spaces in selection the same way if drawn at all */
            if (selection &&
                draw_spaces_state in (ScratchDrawSpacesState.FOR_SELECTION | ScratchDrawSpacesState.CURRENT | ScratchDrawSpacesState.ALWAYS)) {

                    buffer.apply_tag_by_name ("draw_spaces", start, end);
                    return;
            }

            if (draw_spaces_state == ScratchDrawSpacesState.CURRENT &&
                get_current_line (out start, out end)) {

                    buffer.apply_tag_by_name ("draw_spaces", start, end);
            }
        }

        private static int calculate_bottom_margin (int height_in_px) {
            const int LINES_TO_KEEP = 3;
            const double PT_TO_PX = 1.6667; // Normally 1.3333, but this accounts for line-height

            // Use a default size of 10pt
            double px_per_line = 10 * PT_TO_PX;

            var last_window = application.get_last_window ();
            if (last_window != null) {
                // Get the actual font size
                px_per_line = last_window.get_current_font_size () * PT_TO_PX;
            }

            return (int) (height_in_px - (LINES_TO_KEEP * px_per_line));
        }

        private void on_mark_set (Gtk.TextIter loc, Gtk.TextMark mar) {
            // Weed out user movement for text selection changes
            Gtk.TextIter start, end;
            buffer.get_selection_bounds (out start, out end);

            if (start.equal (last_select_start_iter) && end.equal (last_select_end_iter)) {
                return;
            }

            last_select_start_iter.assign (start);
            last_select_end_iter.assign (end);
            update_draw_spaces ();

            if (selection_changed_timer != 0) {
                Source.remove (selection_changed_timer);
                selection_changed_timer = 0;
            }

            selection_changed_timer = Timeout.add (THROTTLE_MS, selection_changed_event);
        }

        private void on_mark_deleted (Gtk.TextMark mark) {
            var name = mark.get_name ();
            if (name != null && name.has_prefix ("NavMark")) {
                warning ("NavMark deleted");
                navmark_gutter_renderer.remove_mark (mark);
            }
        }

        private bool selection_changed_event () {
            Gtk.TextIter start, end;
            buffer.get_selection_bounds (out start, out end);
            // No selection now treated as a potential selection change
            var prev_selected_text = selected_text;
            selected_text = buffer.get_text (start, end, true);
            if (selected_text != prev_selected_text) {
                selection_changed (start, end);
            }

            selection_changed_timer = 0;
            return false;
        }

        uint refresh_timeout_id = 0;
        public void schedule_refresh () {
            if (refresh_timeout_id > 0) {
                Source.remove (refresh_timeout_id);
            }

            refresh_timeout_id = Timeout.add (250, () => {
                refresh_timeout_id = 0;
                if (project != null && project.is_git_repo) {
                    git_diff_gutter_renderer.line_status_map.clear ();
                    project.refresh_diff (ref git_diff_gutter_renderer.line_status_map, location.get_path ());
                    git_diff_gutter_renderer.queue_draw ();
                }

                if (navmark_gutter_renderer.has_marks) {
                    navmark_gutter_renderer.queue_draw ();
                }

                return Source.REMOVE;
            });
        }

        private const string OPEN_BRACKETS = "{([";
        private const string CLOSE_BRACKETS = "})]";
        private bool is_open_bracket (unichar c, out unichar matching) {
            var index = OPEN_BRACKETS.index_of_char (c);
            if (index >= 0) {
                matching = CLOSE_BRACKETS[index];
                return true;
            }

            return false;
        }

        private bool is_close_bracket (unichar c, out unichar matching) {
            var index = CLOSE_BRACKETS.index_of_char (c);
            if (index >= 0) {
                matching = OPEN_BRACKETS[index];
                return true;
            }

            return false;
        }

        private uint get_indent_spaces (Gtk.TextIter t) {
            var indent_iter = t.copy ();
            // Move to beginning of line
            if (indent_iter.backward_line ()) {
                indent_iter.forward_line ();
            };

            uint spaces = 0;
            while (indent_iter.get_char ().isspace () && indent_iter.forward_char ()) {
                spaces++;
            }

            return spaces;
        }

        // Return index of next uncommented, not empty line
        private bool skip_commented_lines (out int new_line, int start_line, int step = 1) {
            new_line = start_line;
            while (CommentToggler.line_is_commented_or_empty (
                (GtkSource.Buffer)buffer, new_line, language
            )) {
                new_line += step;
            }

            return new_line != start_line;
        }

        public void goto_matching () {
            uint start_indent = 0, end_indent = 0, same = 0;
            int start_line = -1, end_line = -1, new_line = -1;
            unichar c;
            bool found = false;
            var insert_mark = buffer.get_mark ("insert");
            Gtk.TextIter insert_iter, start_iter, end_iter;

           // Ignore action if starting bracket is commented out
            if (skip_commented_lines (out new_line, start_line)) {
                return;
            }

            buffer.get_iter_at_mark (out insert_iter, insert_mark);
            start_line = insert_iter.get_line ();
            start_line++; // Change from index to visible number
            insert_iter.backward_char ();
            var insert_char = insert_iter.get_char ();
            var end = insert_iter.copy ();
            unichar matching;
            if (is_open_bracket (insert_char, out matching)) {
                // matching is closing bracket matching the open one
                start_indent = get_indent_spaces (insert_iter);
                end_line = buffer.get_line_count () - 1;
                while (end.forward_char ()) {
                    // Skip commented lines
                    if (end.starts_line () && skip_commented_lines (out new_line, end.get_line ())) {
                        end.set_line (new_line);
                        end.backward_char ();
                        continue;
                    }

                    c = end.get_char ();
                    if (is_open_bracket (c, out matching)) {
                        same++; // Keep track of nested brackets (we do not distinguish type at this stage)
                    } else if (is_close_bracket (c, out matching)) {
                        if (same > 0) {
                            same--;
                        } else {  // This matches the first bracket so is what we want
                            end_indent = get_indent_spaces (end);
                            end_line = end.get_line () + 1; // get end line number
                            end.forward_char ();
                            // Move cursor and scroll to desired point
                            buffer.place_cursor (end);
                            scroll_to_iter (end, 0.1, false, 0.0, 0.0);
                            found = true;
                            break;
                        }
                    }
                }
            } else if (is_close_bracket (insert_char, out matching)) {
                start_indent = get_indent_spaces (insert_iter);
                end_line = 0;
                while (end.backward_char ()) {
                    // Skip commented lines
                    if (end.ends_line () && skip_commented_lines (out new_line, end.get_line (), -1)) {
                        end.set_line (new_line);
                        end.forward_to_line_end ();
                        continue;
                    }

                    c = end.get_char ();
                    if (is_close_bracket (c, out matching)) {
                        same++;
                    } else if (is_open_bracket (c, out matching)) {
                        if (same > 0) {
                            same--;
                        } else {
                            end_indent = get_indent_spaces (end);
                            end_line = end.get_line () + 1;
                            end.forward_char ();
                            buffer.place_cursor (end);
                            scroll_to_iter (end, 0.1, false, 0.0, 0.0);
                            found = true;
                            // warning ("break found");
                            break;
                        }
                    }
                }
            } else {
                return;
            }

            if (start_indent != end_indent || !found) {
                var min_line = int.min (start_line, end_line);
                var max_line = int.max (start_line, end_line);
                var parent_window = get_root () as Gtk.Window;
                var no_match_s = _("A required bracket is missing or there is an extra bracket between lines %i and %i");
                var dialog = new Granite.MessageDialog (
                    found ? _("Matching bracket has different indent") : _("No matching bracket found"),
                    found ? _("You may need to adjust the indents") : no_match_s.printf (min_line, max_line),
                    new ThemedIcon ("dialog-warning"),
                    Gtk.ButtonsType.CLOSE
                );
                dialog.transient_for = parent_window;
                dialog.response.connect (dialog.destroy);
                dialog.present ();
            }
        }
    }
}
