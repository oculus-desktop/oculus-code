// The sidebar's projects with their menus and file operations, the project dialogs, the symbol outlines and the
// helpers behind them, driven in a real window on temporary folders

private Scratch.FolderManager.FileView tree () {
    return window.folder_manager_view;
}

private Scratch.FolderManager.Item? item_at (string path) {
    return (Scratch.FolderManager.Item?) tree ().expand_to_path (path);
}

/** Every action a menu offers, with its target, and every label, through sections and submenus. */
private string describe (MenuModel menu) {
    var text = new StringBuilder ();
    for (var i = 0; i < menu.get_n_items (); i++) {
        var label = menu.get_item_attribute_value (i, "label", null);
        if (label != null) {
            text.append (label.get_string ());
            var action = menu.get_item_attribute_value (i, "action", null);
            if (action != null) {
                text.append (" [" + action.get_string ());
                var target = menu.get_item_attribute_value (i, "target", null);
                if (target != null) {
                    text.append (" " + target.print (false));
                }

                text.append ("]");
            }

            text.append_c ('\n');
        }

        var links = menu.iterate_item_links (i);
        string name;
        MenuModel link;
        while (links.get_next (out name, out link)) {
            text.append (describe (link));
        }
    }

    return text.str;
}

private void tree_action (string name, Variant parameter) {
    tree ().actions.activate_action (name, parameter);
}

/** Types a name over the item being renamed and confirms it. */
private void type_name (string name) {
    Gtk.Text? field = null;
    wait_for (() => {
        foreach (var widget in find_widgets (tree (), typeof (Gtk.Text))) {
            if (widget.get_mapped () && tree ().editing) {
                field = (Gtk.Text) widget;
                return true;
            }
        }

        return false;
    }, "a name to be edited");
    field.text = name;
    field.activate ();
    wait_for (() => !tree ().editing, "editing to end");
}

private void open_folder (string path) {
    window.open_folder (File.new_for_path (path));
    wait_for (() => tree ().project_is_open (path), "the project " + path);
    settle (300);
}

private void close_projects () {
    close_all ();
    string[] paths = {};
    foreach (var child in tree ().root.children) {
        paths += ((Scratch.FolderManager.Item) child).path;
    }

    foreach (unowned var path in paths) {
        tree_action ("close-folder", new Variant.string (path));
    }

    wait_for (() => tree ().root.children.size == 0, "the projects to close");
}

private void respond (Gtk.Window dialog, int response) {
    ((Gtk.Dialog) dialog).response (response);
    wait_for (() => !dialog.visible, "the dialog to close");
    settle ();
}

private string make_repository (string name) {
    var dir = Path.build_filename (root, name);
    make_file (name + "/readme.txt", "needle in the readme\n");
    make_file (name + "/src/main.py", "needle = 1\nNeedle = 2\n");
    make_file (name + "/src/deep/more.txt", "haystack\n");
    make_file (name + "/po/de.txt", "needle\n");
    make_file (name + "/.gitignore", "ignored.txt\n");
    make_file (name + "/ignored.txt", "needle\n");
    git (dir, { "init", "-q", "-b", "main" });
    git (dir, { "add", "." });
    git (dir, { "commit", "-q", "-m", "one" });
    git (dir, { "branch", "topic" });
    return dir;
}

private string current_branch (string dir) {
    var head = file_text (dir + "/.git/HEAD").strip ();
    return head.replace ("ref: refs/heads/", "");
}

private void the_tree_shows_a_project_and_follows_the_disk () {
    var dir = make_repository ("tree");
    open_folder (dir);
    var project = (Scratch.FolderManager.ProjectFolderItem) item_at (dir);
    assert_true (project.is_git_repo);
    wait_for (() => project.markup.contains ("main"), "the branch under the name");
    assert_cmpstr (project.get_current_branch_name (), EQ, "main");

    var file = item_at (dir + "/src/deep/more.txt");
    assert_nonnull (file);
    assert_true (item_at (dir + "/ignored.txt").markup.contains ("<i>"));
    assert_false (item_at (dir + "/readme.txt").markup.contains ("<i>"));

    // New, removed and changed files
    make_file ("tree/src/added.txt", "new\n");
    wait_for (() => item_at (dir + "/src/added.txt") != null, "the new file");
    wait_for (() => item_at (dir + "/src/added.txt").activatable != null, "the new mark");
    assert_cmpstr (item_at (dir + "/src/added.txt").activatable_tooltip, EQ, "New");
    make_file ("tree/readme.txt", "changed\n");
    wait_for (() => item_at (dir + "/readme.txt").activatable != null, "the changed mark");
    assert_cmpstr (item_at (dir + "/readme.txt").activatable_tooltip, EQ, "Modified");
    FileUtils.unlink (dir + "/src/added.txt");
    wait_for (() => item_at (dir + "/src/added.txt") == null, "the removed file to go");
    DirUtils.create (dir + "/src/fresh", 0755);
    wait_for (() => item_at (dir + "/src/fresh") is Scratch.FolderManager.FolderItem, "the new folder");

    // Collapsing keeps the project itself listed
    tree ().collapse_all ();
    assert_false (((Marble.SourceList.ExpandableItem) item_at (dir + "/src")).expanded);
    tree ().select_path (dir + "/readme.txt");
    assert_nonnull (tree ().selected);
    assert_cmpstr (((Scratch.FolderManager.Item) tree ().selected).path, EQ, dir + "/readme.txt");
    tree ().unselect_all ();
    assert_null (tree ().selected);
}

private void menus_offer_what_suits_each_item () {
    var dir = make_repository ("menus");
    var plain = Path.get_dirname (make_file ("plain/a.txt", "a\n"));
    make_file ("home/Templates/note.txt", "A note\n");
    make_file ("home/Templates/code/script.py", "print()\n");
    DirUtils.create_with_parents (root + "/home/Templates/empty", 0755);
    open_folder (dir);
    var alone = describe (item_at (dir).get_context_menu ());
    assert_true (alone.contains ("Set as Active Project [win.action-set-active-project '%s']".printf (dir)));
    assert_true (alone.contains ("Branch Actions…"));
    assert_false (tree ().actions.get_action_enabled ("close-other-folders"));
    open_folder (plain);
    var menu = describe (item_at (plain).get_context_menu ());
    assert_true (menu.contains ("Open in Terminal Pane"));
    assert_false (menu.contains ("Branch Actions…"));
    assert_true (menu.contains ("Find in Project…"));
    assert_true (tree ().actions.get_action_enabled ("close-other-folders"));

    var folder = describe (item_at (dir + "/src").get_context_menu ());
    assert_true (folder.contains ("Find in Folder…"));
    assert_true (folder.contains ("file-view.rename-folder"));
    assert_true (folder.contains ("Move to Trash"));
    assert_true (folder.contains ("Terminal Pane"));
    // Templates, with folders first and folders without any left out
    assert_true (folder.contains ("note.txt"));
    assert_true (folder.contains ("script.py"));
    assert_false (folder.contains ("empty\n"));

    var file = describe (item_at (dir + "/readme.txt").get_context_menu ());
    assert_true (file.contains ("New Window [win.action-open-in-new-window"));
    assert_true (file.contains ("Other Application…"));
    assert_true (file.contains ("file-view.rename-file"));

    // Open documents of the project can be hidden and brought back
    open_doc (dir + "/readme.txt");
    menu = describe (item_at (dir).get_context_menu ());
    assert_true (menu.contains ("Close 1 Open Document"));
    activate_action ("action-hide-project-docs", new Variant.string (dir));
    wait_for (() => window.document_view.docs.length () == 0, "the tab to hide");
    menu = describe (item_at (dir).get_context_menu ());
    assert_true (menu.contains ("Restore 1 Hidden Document"));
    activate_action ("action-restore-project-docs", new Variant.string (dir));
    wait_for (() => window.document_view.docs.length () == 1, "the tab to come back");
    settle (300);
    activate_action ("action-close-project-docs", new Variant.string (dir));
    wait_for (() => window.document_view.docs.length () == 0, "the tab to close");

    // Only the chosen project stays, as the active one; the other's tabs go with it
    open_doc (plain + "/a.txt");
    tree_action ("close-other-folders", new Variant.string (dir));
    wait_for (() => tree ().root.children.size == 1, "the other project to close");
    assert_cmpstr (Scratch.Services.GitManager.get_instance ().active_project_path, EQ, dir);
    wait_for (() => window.document_view.docs.length () == 0, "the closed project's tab to close");
    open_doc (dir + "/readme.txt");
    tree_action ("close-folder", new Variant.string (dir));
    wait_for (() => tree ().root.children.size == 0 && window.document_view.docs.length () == 0,
              "closing a folder to close its documents");
}

private void files_are_created_renamed_and_trashed_from_the_tree () {
    var dir = Path.get_dirname (make_file ("ops/keep.txt", "k\n"));
    DirUtils.create (dir + "/inner", 0755);
    open_folder (dir);

    tree_action ("new-file", new Variant.string (dir + "/inner"));
    type_name ("made.txt");
    wait_for (() => FileUtils.test (dir + "/inner/made.txt", FileTest.IS_REGULAR), "the new file");
    wait_for (() => window.get_current_document () != null &&
                    window.get_current_document ().get_basename () == "made.txt", "it to be opened");
    settle (500);

    tree_action ("new-folder", new Variant.string (dir));
    type_name ("made-folder");
    wait_for (() => FileUtils.test (dir + "/made-folder", FileTest.IS_DIR), "the new folder");
    settle (500);

    var template = make_file ("home/Templates/letter.txt", "Dear you\n");
    tree_action ("new-from-template", new Variant ("(ss)", dir, template));
    type_name ("renamed-letter.txt");
    wait_for (() => file_text (dir + "/renamed-letter.txt") == "Dear you\n", "the file made from the template");
    settle (500);

    wait_for (() => item_at (dir + "/keep.txt") != null, "the tree");
    item_at (dir + "/keep.txt").get_context_menu ();
    tree_action ("rename-file", new Variant.string (dir + "/keep.txt"));
    type_name ("kept.txt");
    wait_for (() => file_text (dir + "/kept.txt") == "k\n", "the renamed file");
    assert_false (FileUtils.test (dir + "/keep.txt", FileTest.EXISTS));
    settle (500);

    tree_action ("rename-folder", new Variant.string (dir + "/made-folder"));
    type_name ("moved-folder");
    wait_for (() => FileUtils.test (dir + "/moved-folder", FileTest.IS_DIR), "the renamed folder");
    settle (500);

    wait_for (() => item_at (dir + "/kept.txt") != null, "the tree");
    tree_action ("delete", new Variant.string (dir + "/kept.txt"));
    wait_for (() => !FileUtils.test (dir + "/kept.txt", FileTest.EXISTS), "the file to be trashed");
    assert_cmpstr (file_text (root + "/home/data/Trash/files/kept.txt"), EQ, "k\n");

    // Trashing a project closes it first
    close_all ();
    tree_action ("delete", new Variant.string (dir));
    wait_for (() => !FileUtils.test (dir, FileTest.EXISTS), "the project to be trashed");
    assert_cmpuint (tree ().root.children.size, EQ, 0);
}

private void projects_inside_each_other_ask_first () {
    make_file ("nest/outer/a.txt", "a\n");
    make_file ("nest/outer/sub/b.txt", "b\n");
    var outer = root + "/nest/outer";
    var sub = outer + "/sub";
    open_folder (outer);
    window.open_folder (File.new_for_path (sub));
    respond (wait_for_window (typeof (Scratch.Dialogs.CloseProjectsConfirmationDialog)), Gtk.ResponseType.REJECT);
    assert_cmpuint (tree ().root.children.size, EQ, 1);
    assert_cmpstr (((Scratch.FolderManager.Item) tree ().root.children.to_array ()[0]).path, EQ, outer);

    window.open_folder (File.new_for_path (sub));
    respond (wait_for_window (typeof (Scratch.Dialogs.CloseProjectsConfirmationDialog)), Gtk.ResponseType.ACCEPT);
    wait_for (() => tree ().root.children.size == 1 &&
                    ((Scratch.FolderManager.Item) tree ().root.children.to_array ()[0]).path == sub,
              "the inner folder to replace the outer");

    window.open_folder (File.new_for_path (outer));
    respond (wait_for_window (typeof (Scratch.Dialogs.CloseProjectsConfirmationDialog)), Gtk.ResponseType.ACCEPT);
    wait_for (() => tree ().root.children.size == 1 &&
                    ((Scratch.FolderManager.Item) tree ().root.children.to_array ()[0]).path == outer,
              "the outer folder again");
    close_projects ();

    // Two projects with one name are told apart by their parents, and can be kept in order
    make_file ("one/same/a.txt", "a\n");
    make_file ("two/same/a.txt", "a\n");
    make_file ("zed/aaa/a.txt", "a\n");
    open_folder (root + "/one/same");
    open_folder (root + "/two/same");
    assert_cmpstr (item_at (root + "/one/same").name, EQ, "one/same");
    assert_cmpstr (item_at (root + "/two/same").name, EQ, "two/same");
    Scratch.saved_state.set_boolean ("order-folders", true);
    open_folder (root + "/zed/aaa");
    tree ().order_folders ();
    assert_cmpuint (tree ().root.children.size, EQ, 3);
    assert_nonnull (item_at (root + "/zed/aaa"));
    Scratch.saved_state.reset ("order-folders");
}

private void search_answers_with_badges (string path, int response, string term) {
    activate_action ("action-find-global", new Variant.string (path));
    var dialog = wait_for_window (typeof (Scratch.Dialogs.GlobalSearchDialog));
    var entry = (Granite.ValidatedEntry) find_widgets (dialog, typeof (Granite.ValidatedEntry)).get (0);
    entry.text = term;
    respond (dialog, response);
    settle (300);
}

private void search_in_project_marks_the_matching_files () {
    var dir = make_repository ("search");
    open_folder (dir);
    Scratch.settings.set_boolean ("wholeword-search", false);

    search_answers_with_badges (dir + "/src", Gtk.ResponseType.ACCEPT, "needle");
    wait_for (() => item_at (dir + "/src/main.py").badge == "2", "the count");
    assert_cmpstr (item_at (dir + "/readme.txt").badge ?? "", EQ, "");
    tree ().clear_badges ();
    assert_cmpstr (item_at (dir + "/src/main.py").badge, EQ, "");

    // Cancelling searches nothing
    search_answers_with_badges (dir + "/src", Gtk.ResponseType.CANCEL, "needle");
    assert_cmpstr (item_at (dir + "/src/main.py").badge ?? "", EQ, "");

    // The whole project leaves translations and ignored files out; case and whole words count when asked
    Scratch.settings.set_boolean ("wholeword-search", true);
    Scratch.settings.set_enum ("case-sensitive-search", 2);
    tree ().search_global (dir, "needle");
    var dialog = wait_for_window (typeof (Scratch.Dialogs.GlobalSearchDialog));
    respond (dialog, Gtk.ResponseType.ACCEPT);
    wait_for (() => item_at (dir + "/readme.txt").badge == "1", "the count in the project");
    assert_cmpstr (item_at (dir + "/src/main.py").badge, EQ, "1");
    assert_cmpstr (item_at (dir + "/po/de.txt").badge ?? "", EQ, "");
    Scratch.settings.reset ("wholeword-search");
    Scratch.settings.reset ("case-sensitive-search");
    tree ().clear_badges ();
}

private void branches_are_switched_and_created () {
    var dir = make_repository ("branches");
    open_folder (dir);
    var project = (Scratch.FolderManager.ProjectFolderItem) item_at (dir);
    assert_true (project.has_local_branch_name ("topic"));
    assert_false (project.has_remote_branch_name ("topic"));
    bool remote;
    assert_true (project.has_branch_name ("main", out remote));
    assert_false (project.has_branch_name ("nothing", out remote));
    assert_true (project.is_valid_new_branch_name ("feature/one"));
    assert_false (project.is_valid_new_branch_name ("bad name"));
    assert_cmpuint (project.get_all_branch_refs ().size, EQ, 2);

    activate_action ("action-branch-actions", new Variant.string (dir));
    var dialog = (Scratch.Dialogs.BranchActionDialog) wait_for_window (typeof (Scratch.Dialogs.BranchActionDialog));
    Gtk.ListBox? branches = null;
    foreach (var list in find_widgets (dialog, typeof (Gtk.ListBox))) {
        if (find_label (list, "topic") != null) {
            branches = (Gtk.ListBox) list;
        }
    }

    assert_nonnull (branches);
    for (var i = 0; branches.get_row_at_index (i) != null; i++) {
        if (find_label (branches.get_row_at_index (i), "topic") != null) {
            branches.select_row (branches.get_row_at_index (i));
        }
    }

    wait_for (() => dialog.can_apply, "the branch to be chosen");
    respond (dialog, Gtk.ResponseType.APPLY);
    wait_for (() => current_branch (dir) == "topic", "the checkout");
    wait_for (() => project.markup.contains ("topic"), "the sidebar to say so");

    activate_action ("action-branch-actions", new Variant.string (dir));
    dialog = (Scratch.Dialogs.BranchActionDialog) wait_for_window (typeof (Scratch.Dialogs.BranchActionDialog));
    var stack = (Gtk.Stack) find_widgets (dialog, typeof (Gtk.Stack)).get (0);
    var page = stack.get_first_child ().get_next_sibling ();
    stack.visible_child = page;
    var entry = (Granite.ValidatedEntry) find_widgets (page, typeof (Granite.ValidatedEntry)).get (0);
    entry.text = "topic";
    assert_false (dialog.can_apply);
    entry.text = "bad name";
    assert_false (dialog.can_apply);
    entry.text = "feature";
    assert_true (dialog.can_apply);
    respond (dialog, Gtk.ResponseType.APPLY);
    wait_for (() => current_branch (dir) == "feature", "the new branch");
}

private void a_clone_needs_an_https_repository_and_a_name () {
    var dialog = new Scratch.Dialogs.CloneRepositoryDialog (root + "/clones", "https://example.invalid/me/");
    var entries = find_widgets (dialog, typeof (Granite.ValidatedEntry));
    var uri = (Granite.ValidatedEntry) entries.get (0);
    var name = (Granite.ValidatedEntry) entries.get (1);
    assert_false (dialog.can_clone);
    assert_cmpstr (dialog.get_remote (), EQ, "https://example.invalid/me/");

    foreach (var bad in new string[] { "http://example.invalid/me/a.git", "https://example.invalid/a.git",
                                       "https://u@example.invalid/me/a.git", "https://example.invalid/me/a",
                                       "https://example.invalid/me/a.git?x=1", "not a url" }) {
        uri.text = bad;
        assert_false (dialog.can_clone);
    }

    uri.text = "https://example.invalid/you/thing.git";
    assert_true (dialog.can_clone);
    assert_cmpstr (name.text, EQ, "thing");
    assert_cmpstr (dialog.get_remote (), EQ, "https://example.invalid/you/");
    assert_cmpstr (dialog.get_valid_source_repository_uri (), EQ, "https://example.invalid/you/thing.git");
    assert_cmpstr (dialog.get_valid_target (), EQ, root + "/clones/thing");
    assert_cmpstr (dialog.get_projects_folder (), EQ, root + "/clones");
    name.text = "thing.git";
    assert_false (dialog.can_clone);
    name.text = "-thing";
    assert_false (dialog.can_clone);
    dialog.cloning_in_progress = true;
    assert_cmpstr (((Gtk.Stack) find_widgets (dialog, typeof (Gtk.Stack)).get (0)).visible_child_name, EQ, "cloning");
    dialog.cloning_in_progress = false;
    dialog.destroy ();
}

private void a_failed_clone_says_why_and_can_be_given_up () {
    DirUtils.create_with_parents (root + "/clones", 0755);
    Scratch.settings.set_string ("default-projects-folder", root + "/clones");
    Scratch.settings.set_string ("default-remote", "");
    activate_action ("action-clone-repo");
    var dialog = (Scratch.Dialogs.CloneRepositoryDialog)
        wait_for_window (typeof (Scratch.Dialogs.CloneRepositoryDialog));
    // Nothing listens on this port of this machine
    ((Granite.ValidatedEntry) find_widgets (dialog, typeof (Granite.ValidatedEntry)).get (0)).text =
        "https://localhost/nobody/nothing.git";
    ((Gtk.Dialog) dialog).response (Gtk.ResponseType.APPLY);

    Granite.MessageDialog? message = null;
    wait_for (() => {
        var toplevels = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < toplevels.get_n_items (); i++) {
            var candidate = toplevels.get_item (i) as Granite.MessageDialog;
            if (candidate != null && candidate.visible && candidate.primary_text.contains ("Unable to clone")) {
                message = candidate;
            }
        }

        return message != null;
    }, "the failure to be reported");
    respond (message, Gtk.ResponseType.CLOSE);
    wait_for (() => find_window (typeof (Scratch.Dialogs.CloneRepositoryDialog)) == null, "the clone to be dropped");
    assert_cmpstr (Scratch.settings.get_string ("default-remote"), EQ, "https://localhost/nobody/");
}

private void preferences_change_the_settings () {
    Scratch.settings.set_boolean ("show-right-margin", false);
    activate_action ("preferences");
    Gtk.Widget? preferences = null;
    wait_for (() => {
        var toplevels = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < toplevels.get_n_items (); i++) {
            var found = find_widgets ((Gtk.Widget) toplevels.get_item (i), typeof (Scratch.Dialogs.Preferences));
            if (found.size > 0) {
                preferences = found.get (0);
                return true;
            }
        }

        return false;
    }, "the preferences");
    settle (300);
    var switches = find_widgets (preferences, typeof (Gtk.Switch));
    assert_cmpuint (switches.size, GT, 3);
    var changed = new Gee.ArrayList<string> ();
    var handler = Scratch.settings.changed.connect ((key) => changed.add (key));
    foreach (var widget in switches) {
        var toggle = (Gtk.Switch) widget;
        if (toggle.sensitive) {
            var was = toggle.active;
            toggle.active = !was;
            toggle.active = was;
        }
    }

    Scratch.settings.disconnect (handler);
    assert_true (changed.contains ("show-right-margin"));
    ((Adw.Dialog) preferences).force_close ();
    settle ();
}

private void reverting_asks_first () {
    Scratch.settings.set_boolean ("autosave", false);
    var doc = open_doc (make_file ("revert/a.txt", "original\n"));
    doc.source_view.buffer.text = "edited\n";
    activate_action ("action-revert");
    respond (wait_for_window (typeof (Scratch.Dialogs.RestoreConfirmationDialog)), Gtk.ResponseType.CANCEL);
    assert_cmpstr (doc.source_view.buffer.text, EQ, "edited\n");
    activate_action ("action-revert");
    respond (wait_for_window (typeof (Scratch.Dialogs.RestoreConfirmationDialog)), Gtk.ResponseType.ACCEPT);
    // The loader leaves the last newline out of the buffer
    wait_for (() => doc.source_view.buffer.text == "original", "the text as opened");
    Scratch.settings.reset ("autosave");
}

/** The outline of a document, once it lists `expected`; it fills in from another process or thread. */
private Gtk.Widget outline_of (Scratch.Services.Document doc, string expected) {
    doc.show_outline (true);
    Gtk.Widget? outline = null;
    wait_for (() => {
        foreach (var widget in find_widgets (doc, typeof (Scratch.Services.SymbolOutline))) {
            outline = widget;
            return find_label (widget, expected) != null;
        }

        return false;
    }, "the outline to list " + expected);
    return outline;
}

private bool shown (Gtk.Widget outline, string name) {
    var label = find_label (outline, name);
    return label != null && label.get_mapped ();
}

private void filter_the_outline (Gtk.Widget outline, string name, Scratch.Services.SymbolType type) {
    wait_for (() => shown (outline, name), name + " to be shown");
    outline.activate_action_variant ("symbol.toggle-%u".printf ((uint) type), null);
    wait_for (() => !shown (outline, name), "the type to be filtered out");
    outline.activate_action_variant ("symbol.action-select", new Variant.boolean (false));
    settle (800);
    outline.activate_action_variant ("symbol.action-select", new Variant.boolean (true));
    wait_for (() => shown (outline, name), "everything to be shown again");
}

private void find_item (Marble.SourceList.ExpandableItem parent, string name, ref Marble.SourceList.Item? found) {
    foreach (var child in parent.children) {
        if (child.name.has_prefix (name)) {
            found = child;
        }

        if (child is Marble.SourceList.ExpandableItem) {
            find_item ((Marble.SourceList.ExpandableItem) child, name, ref found);
        }
    }
}

private void choose_symbol (Gtk.Widget outline, Scratch.Services.Document doc, string name, int line) {
    var list = (Marble.SourceList) find_widgets (outline, typeof (Marble.SourceList)).get (0);
    Marble.SourceList.Item? item = null;
    find_item (list.root, name, ref item);
    assert_nonnull (item);
    list.selected = item;
    wait_for (() => {
        Gtk.TextIter at;
        doc.source_view.buffer.get_iter_at_mark (out at, doc.source_view.buffer.get_insert ());
        return at.get_line () == line;
    }, "the cursor on " + name);
}

private void vala_files_have_an_outline () {
    // Following the system style must do without the elementary style schemes where they are not installed
    Scratch.settings.set_boolean ("follow-system-style", true);
    var doc = open_doc (make_file ("outline/a.vala", """namespace Shapes {
    public errordomain Broken { BADLY }
    public delegate void Draw (int size);
    public interface Sided : Object {
        public abstract int sides ();
    }
    public struct Point {
        int x;
    }
    public enum Colour {
        RED,
        GREEN
    }
    public class Square : Object, Sided {
        public const int CORNERS = 4;
        private int edge;
        public string title { get; set; }
        public signal void resized (int edge);
        static construct { }
        construct { }
        public Square () { }
        public Square.with_edge (int edge) { this.edge = edge; }
        ~Square () { }
        public int sides () { return CORNERS; }
    }
}
"""));
    var outline = outline_of (doc, "Square");
    foreach (var name in new string[] { "Shapes", "Broken", "Draw", "Sided", "Point", "Colour", "CORNERS", "title",
                                        "resized", "sides", "edge" }) {
        wait_for (() => find_label (outline, name) != null, name);
    }

    filter_the_outline (outline, "CORNERS", Scratch.Services.SymbolType.CONSTANT);

    var search = (Gtk.SearchEntry) find_widgets (outline, typeof (Gtk.SearchEntry)).get (0);
    search.text = "resiz";
    wait_for (() => !shown (outline, "title"), "the search to narrow");
    assert_true (shown (outline, "resized"));
    search.text = "";
    wait_for (() => shown (outline, "title"), "the search to clear");

    choose_symbol (outline, doc, "title", 16);
    doc.show_outline (false);
    Scratch.settings.set_boolean ("follow-system-style", false);
}

private void c_files_have_an_outline_from_ctags () {
    make_program ("ctags", """for f; do :; done
tag () { printf '%s\t%s\t%s;"\t%s\tline:%s%b\n' "$1" "$f" "$3" "$2" "$3" "$4"; }
tag Widget class 1
tag Widget constructor 2 '\tclass:Widget'
tag size member 3 '\tstruct:Box'
tag Box struct 4
tag RED enumerator 5 '\tenum:Hue'
tag Hue enum 6
tag LIMIT macro 7
tag run function 8
tag global variable 9
tag space namespace 10
tag pack package 11
tag prop property 12
tag alias typedef 13 '\ttyperef:Box'
tag orphan method 14 '\tclass:Missing'
echo short
echo
""");
    var doc = open_doc (make_file ("outline/a.c", "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n"));
    var outline = outline_of (doc, "Widget");
    foreach (var name in new string[] { "size", "Box", "RED", "Hue", "LIMIT", "run", "global", "space", "prop",
                                        "alias" }) {
        wait_for (() => find_label (outline, name) != null, name);
    }

    filter_the_outline (outline, "LIMIT", Scratch.Services.SymbolType.CONSTANT);
    choose_symbol (outline, doc, "run", 7);
    doc.show_outline (false);
}

private void files_are_read_moved_and_copied () {
    var path = make_file ("files/a.txt", "one\n\ntwo\n");
    var file = File.new_for_path (path);
    bool folder;
    assert_true (Scratch.Services.FileHandler.can_open_file (file, out folder));
    assert_false (folder);
    assert_true (Scratch.Services.FileHandler.can_open_file (file.get_parent (), out folder));
    assert_true (folder);
    assert_true (Scratch.Services.FileHandler.can_open_file (File.new_for_path (path + ".none"), out folder));
    assert_cmpstr (Scratch.Services.FileHandler.load_content_from_file_sync (file), EQ, "one\n\ntwo");
    var done = false;
    string? text = null;
    Scratch.Services.FileHandler.load_content_from_file.begin (file, (obj, res) => {
        text = Scratch.Services.FileHandler.load_content_from_file.end (res);
        done = true;
    });
    wait_for (() => done, "the file to be read");
    assert_cmpstr (text, EQ, "one\n\ntwo");

    var copy = root + "/files/b.txt";
    assert_true (Scratch.Services.FileHandler.copy (path, copy));
    assert_cmpstr (file_text (copy), EQ, "one\n\ntwo\n");
    assert_false (Scratch.Services.FileHandler.copy (path, copy));
    assert_false (Scratch.Services.FileHandler.move (path, copy));
    assert_true (Scratch.Services.FileHandler.move (path, root + "/files/c.txt"));
    assert_false (FileUtils.test (path, FileTest.EXISTS));
    var from = File.new_for_path (copy).get_uri ();
    var to = File.new_for_path (root + "/files/e.txt").get_uri ();
    assert_true (Scratch.Services.FileHandler.move_uri (from, to));
    assert_false (Scratch.Services.FileHandler.move_uri (from, to));
}

private void locations_to_jump_to_are_parsed () {
    var jumps = new Scratch.LocationJumpManager ();
    assert_false (jumps.has_override_target ());
    assert_false (jumps.has_selection_range ());
    jumps.parse_selection_range_string ("3.2-5.7");
    assert_true (jumps.has_selection_range ());
    assert_cmpint (jumps.range.start_line, EQ, 3);
    assert_cmpint (jumps.range.start_column, EQ, 2);
    assert_cmpint (jumps.range.end_line, EQ, 5);
    assert_cmpint (jumps.range.end_column, EQ, 7);
    jumps.parse_selection_range_string ("12");
    assert_cmpint (jumps.range.start_line, EQ, 12);
    assert_cmpint (jumps.range.end_line, EQ, 0);
    jumps.parse_selection_range_string ("junk");
    assert_cmpint (jumps.range.start_line, EQ, 12);

    var path = make_file ("jump/a.txt", "a\nb\n");
    Scratch.settings.set_value ("opened-files", new Variant.parsed ("[(%s, 0), ('', 0)]",
                                                                    File.new_for_path (path).get_uri ()));
    jumps.file = File.new_for_path (path);
    assert_true (jumps.has_override_target ());
    assert_true (jumps.create_restore_override ().file.equal (jumps.file));
    jumps.file = File.new_for_path (path + ".other");
    assert_false (jumps.has_override_target ());
    jumps.clear ();
    assert_null (jumps.file);
    assert_false (jumps.has_selection_range ());
    Scratch.settings.reset ("opened-files");
}

private void paths_are_told_apart () {
    string? first, second;
    assert_false (Scratch.Utils.find_unique_path (File.new_for_path ("/a/b"), File.new_for_path ("/a/b"),
                                                  out first, out second));
    assert_true (Scratch.Utils.find_unique_path (File.new_for_path ("/x/one/b"), File.new_for_path ("/x/two/b"),
                                                 out first, out second));
    assert_cmpstr (first, EQ, "one/b");
    assert_cmpstr (second, EQ, "two/b");
    assert_true (Scratch.Utils.find_unique_path (File.new_for_path ("/b"), File.new_for_path ("/y/b"),
                                                 out first, out second));
    assert_cmpstr (second, EQ, "y/b");
    assert_cmpstr (Scratch.Utils.replace_home_with_tilde (Environment.get_home_dir () + "/x"), EQ, "~/x");
    assert_cmpstr (Scratch.Utils.replace_home_with_tilde ("/elsewhere"), EQ, "/elsewhere");
}

/** After each case: no open tabs or projects, whatever the case got through. */
private void tidy_up () {
    if (window != null) {
        close_projects ();
        Scratch.settings.reset ("wholeword-search");
        Scratch.settings.reset ("case-sensitive-search");
        Scratch.saved_state.reset ("order-folders");
    }
}

/** Refused files are said so on stderr, which only a child process can show. */
private void files_that_cannot_be_read_are_refused () {
    if (Test.subprocess ()) {
        bool folder;
        assert_false (Scratch.Services.FileHandler.can_open_file (File.new_for_path ("/dev/null"), out folder));
        assert_null (Scratch.Services.FileHandler.load_content_from_file_sync (File.new_for_path (root + "/none")));
        return;
    }

    Test.trap_subprocess (null, 0, 0);
    Test.trap_assert_passed ();
    Test.trap_assert_stderr ("*Cannot handle file type*");
    Test.trap_assert_stderr ("*Cannot read*");
}

public int main (string[] args) {
    if (!prepare_home ()) {
        return 77;
    }

    make_file ("home/config/user-dirs.dirs", "XDG_TEMPLATES_DIR=\"$HOME/Templates\"\n");
    DirUtils.create_with_parents (root + "/home/Templates", 0755);
    Test.init (ref args);
    start_application ();
    Scratch.settings.set_boolean ("follow-system-style", false);
    // A case's child process only looks at files
    if (!Test.subprocess ()) {
        open_window ();
    }

    var project_suite = new TestSuite ("project");
    add_case (project_suite, "tree", the_tree_shows_a_project_and_follows_the_disk, tidy_up);
    add_case (project_suite, "menus", menus_offer_what_suits_each_item, tidy_up);
    add_case (project_suite, "file-operations", files_are_created_renamed_and_trashed_from_the_tree, tidy_up);
    add_case (project_suite, "nested", projects_inside_each_other_ask_first, tidy_up);
    add_case (project_suite, "search", search_in_project_marks_the_matching_files, tidy_up);
    add_case (project_suite, "branches", branches_are_switched_and_created, tidy_up);
    TestSuite.get_root ().add_suite ((owned) project_suite);
    var dialogs_suite = new TestSuite ("dialogs");
    add_case (dialogs_suite, "clone", a_clone_needs_an_https_repository_and_a_name, tidy_up);
    add_case (dialogs_suite, "failed-clone", a_failed_clone_says_why_and_can_be_given_up, tidy_up);
    add_case (dialogs_suite, "preferences", preferences_change_the_settings, tidy_up);
    add_case (dialogs_suite, "revert", reverting_asks_first, tidy_up);
    TestSuite.get_root ().add_suite ((owned) dialogs_suite);
    var outline_suite = new TestSuite ("outline");
    add_case (outline_suite, "vala", vala_files_have_an_outline, tidy_up);
    add_case (outline_suite, "ctags", c_files_have_an_outline_from_ctags, tidy_up);
    TestSuite.get_root ().add_suite ((owned) outline_suite);
    var files_suite = new TestSuite ("files");
    add_case (files_suite, "handler", files_are_read_moved_and_copied, tidy_up);
    add_case (files_suite, "refused", files_that_cannot_be_read_are_refused, tidy_up);
    add_case (files_suite, "jump", locations_to_jump_to_are_parsed, tidy_up);
    add_case (files_suite, "paths", paths_are_told_apart, tidy_up);
    TestSuite.get_root ().add_suite ((owned) files_suite);

    var result = Test.run ();
    if (window != null) {
        window.destroy ();
    }

    stop_bus ();
    return result;
}
