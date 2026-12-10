/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2021-2026 elementary Inc. (https://elementary.io)
 */

public class Code.ChooseProjectButton : Granite.Bin {
    public bool cloning_in_progress { get; set; }

    private const string NO_PROJECT_SELECTED = N_("No Project Selected");
    private const string PROJECT_TOOLTIP = N_("Active Git Project: %s");
    private Gtk.Label label_widget;
    private Gtk.ListBox project_listbox;

    construct {
        var img = new Gtk.Image.from_icon_name ("git-symbolic");

        label_widget = new Gtk.Label (_(NO_PROJECT_SELECTED)) {
            ellipsize = MIDDLE,
            xalign = 0.0f,
            hexpand = true
        };

        var cloning_spinner = new Gtk.Spinner () {
            halign = END
        };
        bind_property ("cloning-in-progress", cloning_spinner, "spinning");
        bind_property ("cloning-in-progress", cloning_spinner, "visible", SYNC_CREATE);

        var box = new Gtk.Box (HORIZONTAL, 3) {
            hexpand = true,
            vexpand = false
        };
        box.append (img);
        box.append (label_widget);
        box.append (cloning_spinner);

        project_listbox = new Gtk.ListBox () {
            selection_mode = SINGLE
        };

        var project_filter = new Gtk.SearchEntry () {
            margin_top = 12,
            margin_bottom = 6,
            margin_start = 12,
            margin_end = 12,
            placeholder_text = _("Filter projects")
        };

        project_listbox.set_filter_func ((row) => {
            //Both are lowercased so that the case doesn't matter when comparing.
            return (((ProjectRow) row).project_name.down ().contains (project_filter.text.down ().strip ()));
        });

        project_filter.changed.connect (() => {
            project_listbox.invalidate_filter ();
        });

        var project_scrolled = new Gtk.ScrolledWindow () {
            child = project_listbox,
            hscrollbar_policy = NEVER,
            hexpand = true,
            vexpand = true,
            margin_top = 3,
            margin_bottom = 3,
            max_content_height = 350,
            propagate_natural_height = true
        };

        var add_folder_button = new PopoverMenuItem (_("Open Folder…")) {
            action_name = Scratch.MainWindow.ACTION_PREFIX + Scratch.MainWindow.ACTION_OPEN_PROJECT,
            icon_name = "folder-open-symbolic",
        };

        var clone_button = new PopoverMenuItem (_("Clone Git Repository…")) {
            action_name = Scratch.MainWindow.ACTION_PREFIX + Scratch.MainWindow.ACTION_CLONE_REPO,
            icon_name = "git-symbolic"
        };

        var popover_content = new Gtk.Box (VERTICAL, 0);
        popover_content.append (project_filter);
        popover_content.append (project_scrolled);
        popover_content.append (new Gtk.Separator (HORIZONTAL));
        popover_content.append (add_folder_button);
        popover_content.append (clone_button);

        var project_popover = new Gtk.Popover () {
            position = BOTTOM,
            child = popover_content
        };

        var menu_button = new Gtk.MenuButton () {
            child = box,
            popover = project_popover
        };

        child = menu_button;

        // Initialise with any pre-existing projects (needed for second and subsequent window)
        var git_manager = Scratch.Services.GitManager.get_instance ();
        var src = git_manager.project_liststore;
        for (int index = 0; index < src.n_items; index++) {
            var item = src.get_object (index);
            if (item is Scratch.FolderManager.ProjectFolderItem) {
                var row = create_project_row ((Scratch.FolderManager.ProjectFolderItem)item);
                project_listbox.insert (row, index);
            }
        }

        git_manager.project_liststore.items_changed.connect ((src, pos, n_removed, n_added) => {
            for (int index = (int)pos; index < pos + n_removed; index++) {
                var row = project_listbox.get_row_at_index ((int) pos);
                if (row != null) {
                    project_listbox.remove (row);
                }
            }

            for (int index = (int)pos; index < pos + n_added; index++) {
                var item = src.get_object (index);
                if (item is Scratch.FolderManager.ProjectFolderItem) {
                    var row = create_project_row ((Scratch.FolderManager.ProjectFolderItem)item);
                    project_listbox.insert (row, index);
                }
            }
        });

        menu_button.notify["active"].connect (() => {
            if (menu_button.active) {
                unowned var active_path = Scratch.Services.GitManager.get_instance ().active_project_path;
                for (var row = project_listbox.get_first_child (); row != null; row = row.get_next_sibling ()) {
                    var project_row = row as ProjectRow;
                    if (project_row != null) {
                        // All paths must not end in directory separator so can be compared directly
                        project_row.is_active_project = active_path == project_row.project_path;
                    }
                }
            }
        });

        git_manager.notify["active-project-path"].connect (update_button);
        update_button ();
    }

    // Set appearance (only) of project chooser button and list according to active path
    private void update_button () {
        unowned var active_path = Scratch.Services.GitManager.get_instance ().active_project_path;
        if (active_path != "") {
            label_widget.label = Path.get_basename (active_path);
            tooltip_text = _(PROJECT_TOOLTIP).printf (Scratch.Utils.replace_home_with_tilde (active_path));
        } else {
            label_widget.label = Path.get_basename (_(NO_PROJECT_SELECTED));
            tooltip_text = _(PROJECT_TOOLTIP).printf (_(NO_PROJECT_SELECTED));
        }
    }

    private Gtk.Widget create_project_row (Scratch.FolderManager.ProjectFolderItem project_folder) {
        var project_path = project_folder.file.file.get_path ();
        var project_row = new ProjectRow (project_path);
        // Project folder items cannot be renamed in UI, no need to handle

        return project_row;
    }

    public class ProjectRow : Gtk.ListBoxRow {
        private Gtk.CheckButton check_button;
        public bool is_active_project {
            get {
                return check_button.active;
            }

            set {
                check_button.active = value;
            }
        }

        public string project_path { get; construct; }
        public string project_name {
            get {
                return check_button.label;
            }
        }

        public ProjectRow (string project_path) {
            Object (
                project_path: project_path
            );
        }

        private Gtk.GestureClick button_controller;

        class construct {
            set_css_name ("modelbutton");
        }

        construct {
            can_focus = true;
            action_name = Scratch.MainWindow.ACTION_PREFIX + Scratch.MainWindow.ACTION_SET_ACTIVE_PROJECT;
            action_target = new Variant.string (project_path);

            check_button = new Gtk.CheckButton.with_label (Path.get_basename (project_path)) {
                can_focus = false,
                margin_top = 3,
                margin_bottom = 3,
                margin_start = 6,
                margin_end = 6
            };

            child = check_button;

            button_controller = new Gtk.GestureClick () {
                propagation_phase = CAPTURE,
                button = 0
            };
            check_button.add_controller (button_controller);
            button_controller.released.connect (() => {
                activate ();
            });
        }
    }
}
