/*-
 * Copyright 2017-2026 elementary, Inc. (https://elementary.io)
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 *
 * Authored by: Corentin Noël <corentin@elementary.io>
 */

public class Code.Sidebar : Gtk.Box {
    public const string SIDEBAR_ACTION_GROUP = "sidebar";
    public const string SIDEBAR_ACTION_PREFIX = SIDEBAR_ACTION_GROUP + ".";
    public Gtk.Stack stack { get; private set; }
    public Code.ChooseProjectButton choose_project_button { get; private set; }
    public Gtk.Widget headerbar { get; private set; }
    public GLib.MenuModel project_menu_model { get; construct; }
    // May show progress in different way in future
    public bool cloning_in_progress {
        get {
            return choose_project_button.cloning_in_progress;
        }

        set {
            choose_project_button.cloning_in_progress = value;
        }
    }

    private Gtk.StackSwitcher stack_switcher;
    private Granite.Toast cloning_success_toast;

    construct {
        orientation = Gtk.Orientation.VERTICAL;
        add_css_class ("sidebar");

        choose_project_button = new Code.ChooseProjectButton () {
            hexpand = true,
            margin_start = 8,
            margin_end = 8,
            valign = Gtk.Align.CENTER
        };

        cloning_success_toast = new Granite.Toast (_("Cloning complete")) {
            halign = CENTER,
            valign = START
        };

        // The project button fills the whole header, so this is a draggable box rather than a Gtk.HeaderBar
        // (a HeaderBar only centres its title widget at its natural width)
        var header_box = new Gtk.Box (HORIZONTAL, 0);
        header_box.append (new Gtk.WindowControls (Gtk.PackType.START));
        header_box.append (choose_project_button);
        header_box.add_css_class ("titlebar");
        header_box.add_css_class ("flat");
        header_box.add_css_class ("sidebar-header");
        headerbar = new Gtk.WindowHandle () {
            child = header_box
        };

        stack = new Gtk.Stack () {
            transition_type = Gtk.StackTransitionType.SLIDE_LEFT_RIGHT,
            vexpand = true
        };

        var overlay = new Gtk.Overlay () {
            child = stack,
            vexpand = true
        };
        overlay.add_overlay (cloning_success_toast);

        stack_switcher = new Gtk.StackSwitcher () {
            stack = stack,
            visible = false
        };

        var actionbar = new Gtk.ActionBar ();
        actionbar.add_css_class ("inline-toolbar");

        var collapse_all_menu_item = new GLib.MenuItem (_("Collapse All"), Scratch.MainWindow.ACTION_PREFIX
        + Scratch.MainWindow.ACTION_COLLAPSE_ALL_FOLDERS);

        var action_group = new SimpleActionGroup ();
        var sort_action = Scratch.saved_state.create_action ("order-folders");
        action_group.add_action (sort_action);
        insert_action_group (SIDEBAR_ACTION_GROUP, action_group);

        var order_projects_menu_item = new GLib.MenuItem (
            _("Keep Sorted"),
            SIDEBAR_ACTION_PREFIX + sort_action.name
        );

        var project_menu = new GLib.Menu ();
        project_menu.append_item (collapse_all_menu_item);
        project_menu.append_item (order_projects_menu_item);
        project_menu_model = project_menu;

        var label = new Gtk.Label ( _("Manage project folders…")) {
            halign = START
        };
        var project_menu_button = new Gtk.MenuButton () {
            hexpand = true,
            menu_model = project_menu_model,
            child = label
        };

        actionbar.pack_start (project_menu_button);

        append (headerbar);
        append (stack_switcher);
        append (overlay);
        append (actionbar);

        // Folders dropped on the sidebar are opened as projects
        var drop_target = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop_target.drop.connect (on_drop);
        add_controller (drop_target);
    }

    private bool on_drop (Value val, double x, double y) {
        var file_list = (Gdk.FileList?) val.get_boxed ();
        if (file_list == null) {
            return false;
        }

        GLib.List<GLib.File> folder_list = null;
        foreach (unowned var file in file_list.get_files ()) {
            // Blocking but for simplicity omit cancellable for now
            var ftype = file.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
            if (ftype == GLib.FileType.DIRECTORY) {
                folder_list.prepend (file);
            }
        }

        foreach (var folder in folder_list) {
            var win_group = get_root () as ActionGroup;
            win_group.activate_action (
                Scratch.MainWindow.ACTION_OPEN_FOLDER,
                new Variant.string (folder.get_path ())
            );
        }

        return folder_list.length () > 0;
    }

    private void update_switcher_visibility () {
        stack_switcher.visible = stack.pages.get_n_items () > 1;
    }

    public void add_tab (Code.PaneSwitcher tab) {
        var page = stack.add_titled (tab, null, tab.title);
        page.icon_name = tab.icon_name;

        tab.notify["title"].connect (() => {
            page.title = tab.title;
        });

        tab.notify["icon-name"].connect (() => {
            page.icon_name = tab.icon_name;
        });

        update_switcher_visibility ();
    }

    public void remove_tab (Code.PaneSwitcher tab) {
        stack.remove (tab);
        update_switcher_visibility ();
    }

    public void notify_cloning_success () {
        cloning_success_toast.send_notification ();
    }

    public void focus_sidebar () {
        if (stack.visible_child is Code.Widgets.SourceList) {
            ((Code.Widgets.SourceList) stack.visible_child).grab_focus ();
        }
    }
}
