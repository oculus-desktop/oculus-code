/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** "Run Task": lists the tasks of the active project (see Providers.vala) and runs one in the terminal pane. */
public class Scratch.Plugins.Tasks.Plugin : Peas.ExtensionBase, Scratch.Services.ActivatablePlugin {
    public Object object { owned get; set construct; }

    private Scratch.Services.Interface plugins;
    private Scratch.MainWindow? main_window = null;
    private Gtk.MenuButton? button = null;
    private Gtk.SearchEntry search;
    private Gtk.ListBox list;
    private Gtk.Label empty_label;
    private string root = "";
    private SimpleAction? action = null;
    private Discovery discovery = new Discovery ();
    private uint reload_serial = 0;

    private class TaskRow : Gtk.ListBoxRow {
        public Task task;

        public TaskRow (Task task) {
            this.task = task;
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) { margin = 6 };
            box.add (new Gtk.Label (task.title) { xalign = 0 });
            var command = new Gtk.Label (task.command) {
                xalign = 0,
                ellipsize = Pango.EllipsizeMode.END
            };
            command.get_style_context ().add_class (Gtk.STYLE_CLASS_DIM_LABEL);
            box.add (command);
            add (box);
            show_all ();
        }
    }

    public void activate () {
        plugins = (Scratch.Services.Interface) object;
        plugins.hook_window.connect ((w) => {
            main_window = w;
            action = new SimpleAction ("run-task", null);
            action.activate.connect (() => {
                if (button != null) {
                    button.active = true;
                }
            });
            w.actions.add_action (action);
            ((Gtk.Application) GLib.Application.get_default ()).set_accels_for_action ("win.run-task", { "<Control><Shift>t" });
        });
        plugins.hook_toolbar.connect (build_button);
        plugins.hook_document.connect (on_document);
    }

    public void deactivate () {
        plugins.hook_document.disconnect (on_document);
        if (button != null) {
            button.destroy ();
            button = null;
        }

        if (main_window != null && action != null) {
            main_window.actions.remove_action ("run-task");
        }
    }

    public void update_state () {
    }

    private void build_button (Scratch.HeaderBar toolbar) {
        search = new Gtk.SearchEntry () {
            placeholder_text = _("Run task…"),
            margin = 6
        };
        list = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.BROWSE,
            activate_on_single_click = true
        };
        list.set_filter_func (filter);
        list.row_activated.connect (run);
        search.search_changed.connect (() => list.invalidate_filter ());
        search.activate.connect (() => {
            foreach (var child in list.get_children ()) {
                if (child.get_child_visible () && filter ((Gtk.ListBoxRow) child)) {
                    run ((Gtk.ListBoxRow) child);
                    return;
                }
            }
        });

        empty_label = new Gtk.Label (_("No tasks found in this project")) {
            margin = 12,
            no_show_all = true
        };
        var scrolled = new Gtk.ScrolledWindow (null, null) {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            min_content_width = 420,
            max_content_height = 360,
            propagate_natural_height = true
        };
        scrolled.add (list);
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        box.add (search);
        box.add (scrolled);
        box.add (empty_label);
        box.show_all ();
        empty_label.hide ();

        var pop = new Gtk.Popover (null);
        pop.add (box);
        pop.show.connect (() => {
            reload ();
            search.text = "";
            search.grab_focus ();
        });

        button = new Gtk.MenuButton () {
            image = new Gtk.Image.from_icon_name ("media-playback-start-symbolic", Gtk.IconSize.LARGE_TOOLBAR),
            popover = pop,
            tooltip_markup = Granite.markup_accel_tooltip ({ "<Control><Shift>t" }, _("Run Task"))
        };
        button.show_all ();
        toolbar.pack_start (button);
    }

    private bool filter (Gtk.ListBoxRow row) {
        var item = row as TaskRow;
        if (item == null) {
            return true;
        }

        var needle = search.text.down ();
        return needle == "" || item.task.title.down ().contains (needle) || item.task.command.down ().contains (needle);
    }

    private void on_document (Scratch.Services.Document doc) {
        var project = doc.project_path;
        if (project != "") {
            root = project;
        } else if (doc.file != null && doc.file.get_parent () != null) {
            root = doc.file.get_parent ().get_path ();
        }
    }

    private void reload () {
        list.foreach ((c) => c.destroy ());
        if (root == "") {
            empty_label.show ();
            return;
        }

        var tasks = Providers.detect (root);
        foreach (var task in tasks) {
            list.add (new TaskRow (task));
        }

        empty_label.visible = tasks.size == 0;
        list.invalidate_filter ();
        discover_more.begin (tasks);
    }

    /** Add the tasks the build tools report once they answer, skipping any command already listed. */
    private async void discover_more (Gee.List<Task> known) {
        var my_serial = ++reload_serial;
        var project = root;
        var extra = yield discovery.discover (project);
        if (my_serial != reload_serial || project != root) {
            return;
        }

        var commands = new Gee.HashSet<string> ();
        foreach (var task in known) {
            commands.add (task.command);
        }

        foreach (var task in extra) {
            if (commands.add (task.command)) {
                list.add (new TaskRow (task));
            }
        }

        empty_label.visible = list.get_children ().length () == 0;
        list.invalidate_filter ();
    }

    private void run (Gtk.ListBoxRow row) {
        var item = row as TaskRow;
        if (item == null || main_window == null) {
            return;
        }

        button.popover.popdown ();
        main_window.run_in_terminal (item.task.command, root);
    }
}

[ModuleInit]
public void peas_register_types (GLib.TypeModule module) {
    var objmodule = module as Peas.ObjectModule;
    objmodule.register_extension_type (typeof (Scratch.Services.ActivatablePlugin),
                                       typeof (Scratch.Plugins.Tasks.Plugin));
}
