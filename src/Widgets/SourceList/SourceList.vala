/*
 * Copyright 2019-2026 elementary, Inc. (https://elementary.io)
 * Copyright 2012-2014 Victor Martinez <victoreduardm@gmail.com>
 * SPDX-License-Identifier: LGPL-3.0-or-later
 */

namespace Code.Widgets {

/**
 * An interface for sorting items.
 *
 * @since 0.3
 */
public interface SourceListSortable : SourceList.ExpandableItem {
    /**
     * Emitted after a user has re-ordered an item via DnD.
     *
     * @param moved The item that was moved to a different position by the user.
     * @since 0.3
     */
    public signal void user_moved_item (SourceList.Item moved);

    /**
     * Whether this item will allow users to re-arrange its children via DnD.
     *
     * This feature can co-exist with a sort algorithm (implemented
     * by {@link Code.Widgets.SourceListSortable.compare}), but
     * the actual order of the items in the list will always
     * honor that method. The sort function has to be compatible with
     * the kind of DnD reordering the item wants to allow, since the user can
     * only reorder those items for which //compare// returns 0.
     *
     * @return Whether the item's children can be re-arranged by users.
     * @since 0.3
     */
    public abstract bool allow_dnd_sorting ();

    /**
     * Should return a negative integer, zero, or a positive integer if ''a''
     * sorts //before// ''b'', ''a'' sorts //with// ''b'', or ''a'' sorts
     * //after// ''b'' respectively. If two items compare as equal, their
     * order in the sorted source list is undefined.
     *
     * In order to ensure that the source list behaves as expected, this
     * method must define a partial order on the source list tree; i.e. it
     * must be reflexive, antisymmetric and transitive. Not complying with
     * those requirements could make the program fall into an infinite loop
     * and freeze the user interface.
     *
     * Should return //0// to allow any pair of items to be sortable via DnD.
     *
     * @param a First item.
     * @param b Second item.
     * @return A //negative// integer if //a// sorts before //b//,
     *         //zero// if //a// equals //b//, or a //positive//
     *         integer if //a// sorts after //b//.
     * @since 0.3
     */
    public abstract int compare (SourceList.Item a, SourceList.Item b);
}


/**
 * A widget that can display a list of items organized in categories.
 *
 * The source list widget consists of a collection of items, some of which are also expandable (and
 * thus can contain more items). All the items displayed in the source list are children of the widget's
 * root item. Expandable items located at the root level are treated as categories, and only support text.
 *
 * Add items to {@link Code.Widgets.SourceList.root} (and to the expandable items inside it); any change
 * made afterwards to the items or their properties is ''automatically'' reflected by the widget.
 * Connect to {@link Code.Widgets.SourceList.item_selected} to know about the selection.
 *
 * The widget is a Gtk.ListView, in a Gtk.ScrolledWindow, over a flat list of the rows that are currently visible.
 */
public class SourceList : Gtk.Box {
    /**
     * A source list entry.
     *
     * Any change made to any of its properties will be ''automatically'' reflected
     * by the {@link Code.Widgets.SourceList} widget.
     *
     * @since 0.2
     */
    public class Item : Object {

        /**
         * Emitted when the user has finished editing the item's name.
         *
         * By default, if the name doesn't consist of white space, it is automatically assigned
         * to the {@link Code.Widgets.SourceList.Item.name} property. The default behavior can
         * be changed by overriding this signal.
         * @param new_name The item's new name (result of editing.)
         * @since 0.2
         */
        public virtual signal void edited (string new_name) {
            if (editable && new_name.strip () != "")
                this.name = new_name;
        }

        /**
         * The {@link Code.Widgets.SourceList.Item.activatable} icon was activated.
         *
         * @see Code.Widgets.SourceList.Item.activatable
         * @since 0.2
         */
        public virtual signal void action_activated () { }

        /**
         * Emitted when the item is double-clicked or when it is selected and one of the keys:
         * Space, Shift+Space, Return or Enter is pressed. This signal is //also// for
         * editable items.
         *
         * @since 0.2
         */
        public virtual signal void activated () { }

        /**
         * Parent {@link Code.Widgets.SourceList.ExpandableItem} of the item.
         * ''Must not'' be modified.
         *
         * @since 0.2
         */
        public ExpandableItem parent { get; internal set; }

        /**
         * The item's name. Primary and most important information.
         *
         * @since 0.2
         */
        public string name { get; set; default = ""; }

        /**
         * The item's tooltip. If set to null (default), the tooltip for the item will be the
         * contents of the {@link Code.Widgets.SourceList.Item.name} property.
         *
         * @since 5.3
         */
        public string? tooltip { get; set; default = null; }

        /**
         * Markup to be used instead of {@link Code.Widgets.SourceList.ExpandableItem.name}
         * This would mean that &, <, etc have to be escaped in the text, but basic formatting
         * can be done on the item with HTML style tags.
         *
         * Note: Only the {@link Code.Widgets.SourceList.ExpandableItem.name} property
         * is modified for editable items. So this property will be need to updated and
         * reformatted with editable items.
         *
         * @since 5.0
         */
         public string? markup { get; set; default = null; }

        /**
         * A badge shown next to the item's name.
         *
         * It can be used for displaying the number of unread messages in the "Inbox" item,
         * for instance.
         *
         * @since 0.2
         */
        public string badge { get; set; default = ""; }

        /**
         * Whether the item's name can be edited from within the source list.
         *
         * When this property is set to //true//, users can edit the item by pressing
         * the F2 key, or by double-clicking its name.
         *
         * ''This property only works for selectable items''.
         *
         * @see Code.Widgets.SourceList.Item.selectable
         * @see Code.Widgets.SourceList.start_editing_item
         * @since 0.2
         */
        public bool editable { get; set; default = false; }

        /**
         * Whether the item should appear in the source list's tree or not.
         *
         * @since 0.2
         */
        public bool visible { get; set; default = true; }

        /**
         * Whether the item can be selected or not.
         *
         * Setting this property to true doesn't guarantee that the item will actually be
         * selectable, since there are other external factors to take into account, like the
         * item's {@link Code.Widgets.SourceList.Item.visible} property; whether the item is
         * a category; the parent item is collapsed, etc.
         *
         * @see Code.Widgets.SourceList.Item.visible
         * @since 0.2
         */
        public bool selectable { get; set; default = true; }

        /**
         * Primary icon.
         *
         * This property should be used to give the user an idea of what the item represents
         * (i.e. content type.)
         *
         * @since 0.2
         */
        public Icon icon { get; set; }

        /**
         * An activatable icon that works like a button.
         *
         * It can be used for e.g. showing an //"eject"// icon on a device's item.
         *
         * @see Code.Widgets.SourceList.Item.action_activated
         * @since 0.2
         */
        public Icon activatable { get; set; }

        /**
         * The tooltip for the activatable icon.
         *
         * @since 5.0
         */
        public string activatable_tooltip { get; set; default = ""; }

        /**
         * Creates a new {@link Code.Widgets.SourceList.Item}.
         *
         * @param name Name of the item.
         * @return (transfer full) A new {@link Code.Widgets.SourceList.Item}.
         * @since 0.2
         */
        public Item (string name = "") {
            this.name = name;
        }

        /**
         * Invoked when the item is secondary-clicked or when the usual menu keys are pressed.
         *
         * Note that since Granite 5.0, right clicking on an item no longer selects/activates it, so
         * any context menu items should be actioned on the item instance rather than the selected item
         * in the SourceList
         *
         * @return A {@link GLib.Menu} or //null// if nothing should be displayed.
         * @since 0.2
         */
        public virtual GLib.Menu? get_context_menu () {
            return null;
        }
    }



    /**
     * An item that can contain more items.
     *
     * It supports all the properties inherited from {@link Code.Widgets.SourceList.Item},
     * and behaves like a normal item, except when it is located at the root level; in that case,
     * the following properties are ignored by the widget:
     *
     * * {@link Code.Widgets.SourceList.Item.selectable}
     * * {@link Code.Widgets.SourceList.Item.editable}
     * * {@link Code.Widgets.SourceList.Item.icon}
     * * {@link Code.Widgets.SourceList.Item.activatable}
     * * {@link Code.Widgets.SourceList.Item.badge}
     *
     * Root-level expandable items (i.e. Main Categories) are ''not'' displayed when they contain
     * zero visible children.
     *
     * @since 0.2
     */
    public class ExpandableItem : Item {

        /**
         * Emitted when an item is added.
         *
         * @param item Item added.
         * @see Code.Widgets.SourceList.ExpandableItem.add
         * @since 0.2
         */
        public signal void child_added (Item item);

        /**
         * Emitted when an item is removed.
         *
         * @param item Item removed.
         * @see Code.Widgets.SourceList.ExpandableItem.remove
         * @since 0.2
         */
        public signal void child_removed (Item item);

        /**
         * Emitted when the item is expanded or collapsed.
         *
         * @since 0.2
         */
        public virtual signal void toggled () { }

        /**
         * Whether the item is collapsible or not.
         *
         * When set to //false//, the item is //always// expanded and the expander is
         * not shown. Please note that this will also affect the value returned by the
         * {@link Code.Widgets.SourceList.ExpandableItem.expanded} property.
         *
         * @see Code.Widgets.SourceList.ExpandableItem.expanded
         * @since 0.2
         */
        public bool collapsible { get; set; default = true; }

        /**
         * Whether the item is expanded or not.
         *
         * The source list widget will obey the value of this property when possible.
         *
         * This property has no effect when {@link Code.Widgets.SourceList.ExpandableItem.collapsible}
         * is set to //false//. Also keep in mind that, __when set to //true//__, this property
         * doesn't always represent the actual expansion state of an item. For example, it might
         * be the case that an expandable item is collapsed because it has zero visible children,
         * but its //expanded// property value is still //true//; in such case, once one of the
         * item's children becomes visible, the item will be expanded again. Same applies to items
         * hidden behind a collapsed parent item.
         *
         * If obtaining the ''actual'' expansion state of an item is important,
         * use {@link Code.Widgets.SourceList.is_item_expanded} instead.
         *
         * @see Code.Widgets.SourceList.ExpandableItem.collapsible
         * @see Code.Widgets.SourceList.is_item_expanded
         * @since 0.2
         */
        private bool _expanded = false;
        public bool expanded {
            get { return _expanded || !collapsible; } // if not collapsible, always return true
            set {
                if (value != _expanded) {
                    _expanded = value;
                    toggled ();
                }
            }
        }

        /**
         * Number of children contained by the item.
         *
         * @since 0.2
         */
        public uint n_children {
            get { return children_list.size; }
        }

        /**
         * The item's children.
         *
         * This returns a newly-created list containing the children.
         * It's safe to iterate it while removing items with
         * {@link Code.Widgets.SourceList.ExpandableItem.remove}
         *
         * @since 0.2
         */
        public Gee.Collection<Item> children {
            owned get {
                // Create a copy of the children so that it's safe to iterate it
                // (e.g. by using foreach) while removing items.
                var children_list_copy = new Gee.ArrayList<Item> ();
                children_list_copy.add_all (children_list);
                return children_list_copy;
            }
        }

        private Gee.Collection<Item> children_list = new Gee.ArrayList<Item> ();

        /**
         * Creates a new {@link Code.Widgets.SourceList.ExpandableItem}
         *
         * @param name Title of the item.
         * @return (transfer full) A new {@link Code.Widgets.SourceList.ExpandableItem}.
         * @since 0.2
         */
        public ExpandableItem (string name = "") {
            base (name);
        }

        construct {
            editable = false;
        }

        /**
         * Checks whether the item contains the specified child.
         *
         * This method only considers the item's immediate children.
         *
         * @param item Item to search.
         * @return Whether the item was found or not.
         * @since 0.2
         */
        public bool contains (Item item) {
            return item in children_list;
        }

        /**
         * Adds an item.
         *
         * {@link Code.Widgets.SourceList.ExpandableItem.child_added} is fired after the item is added.
         *
         * While adding a child item, //the item it's being added to will set itself as the parent//.
         * Please note that items are required to have their //parent// property set to //null// before
         * being added, so make sure the item is removed from its previous parent before attempting
         * to add it to another item. For instance:
         * {{{
         * if (item.parent != null)
         *     item.parent.remove (item); // this will set item's parent to null
         * new_parent.add (item);
         * }}}
         *
         * @param item The item to add. Its parent __must__ be //null//.
         * @see Code.Widgets.SourceList.ExpandableItem.child_added
         * @see Code.Widgets.SourceList.ExpandableItem.remove
         * @since 0.2
         */
        public void add (Item item) requires (item.parent == null) {
            item.parent = this;
            children_list.add (item);
            child_added (item);
        }

        /**
         * Removes an item.
         *
         * The {@link Code.Widgets.SourceList.ExpandableItem.child_removed} signal is fired
         * //after removing the item//. Finally (i.e. after all the handlers have been invoked),
         * the item's {@link Code.Widgets.SourceList.Item.parent} property is set to //null//.
         * This has the advantage of letting signal handlers know the parent from which //item//
         * is being removed.
         *
         * @param item The item to remove. This will fail if item has a different parent.
         * @see Code.Widgets.SourceList.ExpandableItem.child_removed
         * @see Code.Widgets.SourceList.ExpandableItem.clear
         * @since 0.2
         */
        public void remove (Item item) requires (item.parent == this) {
            children_list.remove (item);
            child_removed (item);
            item.parent = null;
        }

        /**
         * Removes all the items contained by the item. It works similarly to
         * {@link Code.Widgets.SourceList.ExpandableItem.remove}.
         *
         * @see Code.Widgets.SourceList.ExpandableItem.remove
         * @see Code.Widgets.SourceList.ExpandableItem.child_removed
         * @since 0.2
         */
        public void clear () {
            foreach (var item in children)
                remove (item);
        }

        /**
         * Expands the item and/or its children.
         *
         * @param inclusive Whether to also expand this item (true), or only its children (false).
         * @param recursive Whether to recursively expand all the children (true), or only
         * immediate children (false).
         * @see Code.Widgets.SourceList.ExpandableItem.expanded
         * @since 0.2
         */
        public void expand_all (bool inclusive = true, bool recursive = true) {
            set_expansion (this, inclusive, recursive, true);
        }

        /**
         * Collapses the item and/or its children.
         *
         * @param inclusive Whether to also collapse this item (true), or only its children (false).
         * @param recursive Whether to recursively collapse all the children (true), or only
         * immediate children (false).
         * @see Code.Widgets.SourceList.ExpandableItem.expanded
         * @since 0.2
         */
        public void collapse_all (bool inclusive = true, bool recursive = true) {
            set_expansion (this, inclusive, recursive, false);
        }

        private static void set_expansion (ExpandableItem item, bool inclusive, bool recursive, bool expanded) {
            if (inclusive)
                item.expanded = expanded;

            foreach (var child_item in item.children) {
                var child_expandable_item = child_item as ExpandableItem;
                if (child_expandable_item != null) {
                    if (recursive)
                        set_expansion (child_expandable_item, true, true, expanded);
                    else
                        child_expandable_item.expanded = expanded;
                }
            }
        }

        /**
         * Recursively expands the item along with its parent(s).
         *
         * @see Code.Widgets.SourceList.ExpandableItem.expanded
         * @since 0.2
         */
        public void expand_with_parents () {
            // Update parent items first due to GtkTreeView's working internals:
            // Expanding children before their parents would not always work, because
            // they could be obscured behind a collapsed row by the time the treeview
            // tries to expand them, obviously failing.
            if (parent != null)
                parent.expand_with_parents ();
            expanded = true;
        }

        /**
         * Recursively collapses the item along with its parent(s).
         *
         * @see Code.Widgets.SourceList.ExpandableItem.expanded
         * @since 0.2
         */
        public void collapse_with_parents () {
            if (parent != null)
                parent.collapse_with_parents ();
            expanded = false;
        }
    }




    /**
     * One visible line of the list: an item and its depth (0 for categories, which are
     * the expandable children of the root item).
     */
    private class Row : Object {
        public Item item { get; construct; }
        public int depth { get; construct; }

        public bool is_category {
            get { return depth == 0 && item is ExpandableItem; }
        }

        public Row (Item item, int depth) {
            Object (item: item, depth: depth);
        }
    }

    /**
     * The widget that displays a {@link Row}. It follows the properties of its item while bound.
     */
    private class RowWidget : Gtk.Box {
        private const int INDENTATION = 12;
        private const int EXPANDER_SIZE = 16;

        private unowned SourceList list;
        private Row? row = null;

        private Gtk.Box indent;
        private Gtk.Image primary_expander;
        private Gtk.Image icon;
        private Gtk.Stack text_stack;
        private Gtk.Label label;
        private Gtk.Entry entry;
        private Gtk.Label badge;
        private Gtk.Button action_button;
        private Gtk.Image action_image;
        private Gtk.Image secondary_expander;
        private bool is_editing = false;

        public Item? bound_item {
            get { return row != null ? row.item : null; }
        }

        public bool editing {
            get { return is_editing; }
        }

        public RowWidget (SourceList list) {
            this.list = list;
        }

        construct {
            orientation = Gtk.Orientation.HORIZONTAL;
            spacing = 4;

            indent = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);

            primary_expander = new Gtk.Image () {
                pixel_size = EXPANDER_SIZE,
                width_request = EXPANDER_SIZE
            };

            icon = new Gtk.Image ();

            label = new Gtk.Label ("") {
                xalign = 0,
                hexpand = true,
                halign = Gtk.Align.FILL
            };

            entry = new Gtk.Entry () {
                hexpand = true
            };

            text_stack = new Gtk.Stack () {
                hexpand = true,
                hhomogeneous = false,
                vhomogeneous = false,
                transition_type = Gtk.StackTransitionType.NONE
            };
            text_stack.add_named (label, "label");
            text_stack.add_named (entry, "entry");
            text_stack.visible_child = label;

            badge = new Gtk.Label ("") {
                valign = Gtk.Align.CENTER,
                visible = false
            };
            badge.add_css_class ("badge");

            action_image = new Gtk.Image ();
            action_button = new Gtk.Button () {
                child = action_image,
                has_frame = false,
                valign = Gtk.Align.CENTER,
                visible = false
            };
            action_button.add_css_class ("flat");
            action_button.clicked.connect (() => {
                if (row != null) {
                    row.item.action_activated ();
                }
            });

            secondary_expander = new Gtk.Image () {
                pixel_size = EXPANDER_SIZE,
                visible = false
            };

            append (indent);
            append (primary_expander);
            append (icon);
            append (text_stack);
            append (badge);
            append (action_button);
            append (secondary_expander);

            var click = new Gtk.GestureClick () {
                button = 0,
                propagation_phase = Gtk.PropagationPhase.CAPTURE
            };
            click.pressed.connect (on_pressed);
            add_controller (click);

            entry.activate.connect (() => finish_editing (true));

            var focus = new Gtk.EventControllerFocus ();
            focus.leave.connect (() => finish_editing (true));
            entry.add_controller (focus);

            var key = new Gtk.EventControllerKey ();
            key.key_pressed.connect ((keyval) => {
                if (keyval == Gdk.Key.Escape) {
                    finish_editing (false);
                    return true;
                }

                return false;
            });
            entry.add_controller (key);
        }

        public void bind (Row new_row) {
            row = new_row;
            var item = row.item;
            item.notify.connect (on_item_changed);

            var expandable = item as ExpandableItem;
            if (expandable != null) {
                expandable.toggled.connect (refresh);
                expandable.child_added.connect (on_children_changed);
                expandable.child_removed.connect (on_children_changed);
            }

            list.register_widget (item, this);
            refresh ();
        }

        public void unbind () {
            if (row == null) {
                return;
            }

            if (is_editing) {
                finish_editing (false);
            }

            var item = row.item;
            item.notify.disconnect (on_item_changed);

            var expandable = item as ExpandableItem;
            if (expandable != null) {
                expandable.toggled.disconnect (refresh);
                expandable.child_added.disconnect (on_children_changed);
                expandable.child_removed.disconnect (on_children_changed);
            }

            list.unregister_widget (item, this);
            row = null;
        }

        private void on_item_changed (ParamSpec pspec) {
            refresh ();
        }

        private void on_children_changed (Item item) {
            refresh ();
        }

        public void set_ellipsize (Pango.EllipsizeMode mode) {
            label.ellipsize = mode;
        }

        public void refresh () {
            if (row == null) {
                return;
            }

            var item = row.item;
            var expandable = item as ExpandableItem;
            bool category = row.is_category;

            indent.width_request = category ? 0 : int.max (row.depth - 1, 0) * INDENTATION;

            string expander_icon = expandable != null && expandable.expanded
                ? "pan-down-symbolic"
                : "pan-end-symbolic";

            bool can_expand = expandable != null && expandable.collapsible && expandable.n_children > 0;
            primary_expander.visible = !category;
            primary_expander.icon_name = expander_icon;
            primary_expander.opacity = can_expand ? 1.0 : 0.0;

            secondary_expander.visible = category && expandable.collapsible;
            secondary_expander.icon_name = expander_icon;

            icon.visible = !category && item.icon != null;
            icon.gicon = item.icon;

            if (item.markup != null) {
                label.use_markup = true;
                label.label = item.markup;
            } else {
                label.use_markup = false;
                label.label = item.name;
            }

            label.ellipsize = list.ellipsize_mode;
            if (category) {
                label.add_css_class ("heading");
                label.add_css_class ("category-name");
            } else {
                label.remove_css_class ("heading");
                label.remove_css_class ("category-name");
            }

            bool show_badge = !category && item.badge != null && item.badge.strip () != "";
            badge.visible = show_badge;
            badge.label = show_badge ? item.badge : "";

            action_button.visible = !category && item.activatable != null;
            action_image.gicon = item.activatable;
            action_button.tooltip_markup = item.activatable_tooltip != "" ? item.activatable_tooltip : null;

            if (item.tooltip == null) {
                tooltip_text = item.name != "" ? item.name : null;
            } else if (item.tooltip != "") {
                tooltip_markup = item.tooltip;
            } else {
                tooltip_text = null;
            }
        }

        public void begin_editing () {
            if (row == null || is_editing) {
                return;
            }

            is_editing = true;
            entry.text = row.item.name;
            text_stack.visible_child = entry;
            entry.grab_focus ();
            entry.select_region (0, -1);
        }

        public void finish_editing (bool commit) {
            if (!is_editing || row == null) {
                return;
            }

            is_editing = false;
            var item = row.item;
            var text = entry.text;
            text_stack.visible_child = label;
            list.editing_finished (item);

            if (commit && item.editable) {
                item.edited (text);
            }
        }

        private bool is_over (Gtk.Widget? target, double x, double y) {
            var picked = pick (x, y, Gtk.PickFlags.DEFAULT);
            return picked != null && target != null && (picked == target || picked.is_ancestor (target));
        }

        private void on_pressed (Gtk.GestureClick gesture, int n_press, double x, double y) {
            if (row == null || is_editing) {
                return;
            }

            var item = row.item;
            var expandable = item as ExpandableItem;
            uint button = gesture.get_current_button ();

            if (button == Gdk.BUTTON_SECONDARY) {
                list.select_by_user (item);
                list.popup_context_menu (item, this, x, y);
                gesture.set_state (Gtk.EventSequenceState.CLAIMED);
                return;
            }

            if (button != Gdk.BUTTON_PRIMARY) {
                return;
            }

            // The action button deals with its own clicks
            if (is_over (action_button, x, y)) {
                return;
            }

            list.stop_editing ();

            if (expandable != null) {
                bool unselectable = row.is_category || !item.selectable;
                bool on_expander = !row.is_category && is_over (primary_expander, x, y)
                    && primary_expander.opacity > 0;

                if (n_press == 1 && (unselectable || on_expander)) {
                    if (expandable.collapsible) {
                        expandable.expanded = !expandable.expanded;
                    }

                    gesture.set_state (Gtk.EventSequenceState.CLAIMED);
                    return;
                }
            }

            if (n_press == 2 && !row.is_category && item.editable && item.selectable && is_over (label, x, y)) {
                // Start editing after the native handlers have finished
                Idle.add (() => {
                    if (list.has_item (item)) {
                        list.start_editing_item (item);
                    }

                    return Source.REMOVE;
                });
            }
        }
    }

    // Styling shared by every source list (the badge, mostly)
    private const string DEFAULT_STYLESHEET = """
        .source-list .category-name {
            font-weight: bold;
        }

        .source-list .badge {
            border-radius: 10px;
            padding: 1px 6px;
            font-size: smaller;
            font-weight: bold;
            background: alpha(currentColor, 0.15);
        }
    """;

    private static bool stylesheet_added = false;

    public virtual signal void item_selected (Item? item) { }

    public delegate bool VisibleFunc (Item item);

    private ExpandableItem _root;
    public new ExpandableItem root {
        get { return _root; }
        set {
            if (_root != null) {
                detach_children (_root);
            }

            _root = value;
            _selected = null;
            attach_children (_root);
            mark_dirty ();
        }
    }

    private Item? _selected = null;
    public Item? selected {
        get { return _selected; }
        set {
            if (value != null && value.parent != null) {
                value.parent.expand_with_parents ();
            }

            flush ();
            apply_selection (value, true);
        }
    }

    private Pango.EllipsizeMode _ellipsize_mode = Pango.EllipsizeMode.END;
    public Pango.EllipsizeMode ellipsize_mode {
        get { return _ellipsize_mode; }
        set {
            _ellipsize_mode = value;
            foreach (var widget in widgets.values) {
                widget.set_ellipsize (value);
            }
        }
    }

    public bool editing {
        get { return edited != null; }
    }

    public bool activate_on_single_click {
        set { list_view.single_click_activate = value; }
    }

    private GLib.ListStore store;
    private Gtk.SingleSelection selection;
    private Gtk.ListView list_view;
    private Gtk.ScrolledWindow scrolled_window;
    private Gee.HashMap<Item, RowWidget> widgets = new Gee.HashMap<Item, RowWidget> ();
    private Gee.HashSet<Item> known = new Gee.HashSet<Item> ();
    private unowned VisibleFunc? filter_func = null;
    private bool dirty = false;
    private uint idle_id = 0;
    private bool syncing_selection = false;
    private Item? edited = null;
    private Item? pending_edit = null;

    public SourceList (ExpandableItem root = new ExpandableItem ()) {
        this.root = root;
    }

    construct {
        if (!stylesheet_added) {
            var display = Gdk.Display.get_default ();
            if (display != null) {
                var provider = new Gtk.CssProvider ();
                provider.load_from_string (DEFAULT_STYLESHEET);
                Gtk.StyleContext.add_provider_for_display (
                    display,
                    provider,
                    Gtk.STYLE_PROVIDER_PRIORITY_FALLBACK
                );
                stylesheet_added = true;
            }
        }

        store = new GLib.ListStore (typeof (Row));
        selection = new Gtk.SingleSelection (store) {
            autoselect = false,
            can_unselect = true
        };
        selection.notify["selected"].connect (on_selection_changed);

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((obj) => {
            var list_item = (Gtk.ListItem) obj;
            list_item.child = new RowWidget (this);
        });
        factory.bind.connect ((obj) => {
            var list_item = (Gtk.ListItem) obj;
            ((RowWidget) list_item.child).bind ((Row) list_item.item);
        });
        factory.unbind.connect ((obj) => {
            var list_item = (Gtk.ListItem) obj;
            ((RowWidget) list_item.child).unbind ();
        });

        list_view = new Gtk.ListView (selection, factory) {
            hexpand = true,
            vexpand = true
        };
        list_view.add_css_class ("navigation-sidebar");
        list_view.add_css_class ("source-list");
        list_view.activate.connect (on_activate);

        var key_controller = new Gtk.EventControllerKey ();
        key_controller.key_pressed.connect (on_key_pressed);
        list_view.add_controller (key_controller);

        // Gtk.ScrolledWindow cannot be subclassed in GTK4
        orientation = Gtk.Orientation.VERTICAL;
        scrolled_window = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            vscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
            hexpand = true,
            vexpand = true,
            child = list_view
        };
        append (scrolled_window);
    }

    ~SourceList () {
        if (idle_id != 0) {
            Source.remove (idle_id);
            idle_id = 0;
        }
    }

    // Item monitoring

    private void attach_children (ExpandableItem item) {
        item.child_added.connect_after (on_child_added);
        item.child_removed.connect_after (on_child_removed);
        foreach (var child_item in item.children) {
            attach (child_item);
        }
    }

    private void detach_children (ExpandableItem item) {
        item.child_added.disconnect (on_child_added);
        item.child_removed.disconnect (on_child_removed);
        foreach (var child_item in item.children) {
            detach (child_item);
        }
    }

    private void attach (Item item) {
        if (item in known) {
            return;
        }

        known.add (item);
        item.notify.connect (on_item_notify);

        var expandable = item as ExpandableItem;
        if (expandable != null) {
            expandable.toggled.connect (mark_dirty);
            attach_children (expandable);
        }
    }

    private void detach (Item item) {
        if (!(item in known)) {
            return;
        }

        known.remove (item);
        item.notify.disconnect (on_item_notify);

        var expandable = item as ExpandableItem;
        if (expandable != null) {
            expandable.toggled.disconnect (mark_dirty);
            detach_children (expandable);
        }

        if (item == _selected) {
            _selected = null;
        }

        if (item == edited) {
            edited = null;
        }
    }

    private void on_child_added (Item item) {
        attach (item);
        mark_dirty ();
    }

    private void on_child_removed (Item item) {
        detach (item);
        mark_dirty ();
    }

    private void on_item_notify (ParamSpec pspec) {
        switch (pspec.name) {
            case "visible":
            case "collapsible":
            case "name":
                mark_dirty ();
                break;
            default:
                break;
        }
    }

    // Keeping the flat list of rows up to date

    private void mark_dirty () {
        dirty = true;
        if (idle_id == 0) {
            idle_id = Idle.add_full (Priority.HIGH_IDLE, () => {
                idle_id = 0;
                flush ();
                return Source.REMOVE;
            });
        }
    }

    private void flush () {
        if (!dirty) {
            return;
        }

        dirty = false;
        if (idle_id != 0) {
            Source.remove (idle_id);
            idle_id = 0;
        }

        var rows = new Gee.ArrayList<Row> ();
        flatten (_root, 0, rows);

        // Only replace the part that changed, so the widgets (and scroll position) of the rest stay
        uint old_n = store.get_n_items ();
        uint new_n = rows.size;
        uint prefix = 0;
        while (prefix < old_n && prefix < new_n) {
            var old_row = (Row) store.get_item (prefix);
            var new_row = rows[(int) prefix];
            if (old_row.item != new_row.item || old_row.depth != new_row.depth) {
                break;
            }

            prefix++;
        }

        uint suffix = 0;
        while (suffix < old_n - prefix && suffix < new_n - prefix) {
            var old_row = (Row) store.get_item (old_n - 1 - suffix);
            var new_row = rows[(int) (new_n - 1 - suffix)];
            if (old_row.item != new_row.item || old_row.depth != new_row.depth) {
                break;
            }

            suffix++;
        }

        Object[] additions = {};
        for (uint i = prefix; i < new_n - suffix; i++) {
            additions += rows[(int) i];
        }

        syncing_selection = true;
        store.splice (prefix, old_n - prefix - suffix, additions);
        syncing_selection = false;

        // The selected item keeps being the selected one while it is out of sight, e.g. in a collapsed
        // category, and is silently selected again when it comes back.
        sync_selection ();
    }

    private void flatten (ExpandableItem parent, int depth, Gee.List<Row> rows) {
        foreach (var child_item in visible_children (parent, depth)) {
            rows.add (new Row (child_item, depth));
            var expandable = child_item as ExpandableItem;
            if (expandable != null && expandable.expanded) {
                flatten (expandable, depth + 1, rows);
            }
        }
    }

    private Gee.List<Item> visible_children (ExpandableItem parent, int depth) {
        var result = new Gee.ArrayList<Item> ();
        foreach (var child_item in parent.children) {
            if (is_item_visible (child_item, depth)) {
                result.add (child_item);
            }
        }

        var sortable = parent as SourceListSortable;
        if (sortable != null) {
            result.sort ((a, b) => sortable.compare (a, b));
        }

        return result;
    }

    private bool is_item_visible (Item item, int depth) {
        bool item_visible = item.visible;

        // Empty categories are not displayed
        var expandable = item as ExpandableItem;
        if (item_visible && expandable != null && depth == 0) {
            uint n_visible_children = 0;
            foreach (var child_item in expandable.children) {
                if (child_item.visible) {
                    n_visible_children++;
                }
            }

            item_visible = n_visible_children > 0;
        }

        if (item_visible && filter_func != null) {
            item_visible = filter_func (item);
        }

        return item_visible;
    }

    private int depth_of (Item item) {
        int depth = 0;
        var ancestor = item.parent;
        while (ancestor != null && ancestor != _root) {
            depth++;
            ancestor = ancestor.parent;
        }

        return depth;
    }

    private int index_of (Item item) {
        uint n = store.get_n_items ();
        for (uint i = 0; i < n; i++) {
            if (((Row) store.get_item (i)).item == item) {
                return (int) i;
            }
        }

        return -1;
    }

    // Selection

    private void sync_selection () {
        int position = _selected != null ? index_of (_selected) : -1;
        syncing_selection = true;
        selection.selected = position >= 0 ? (uint) position : Gtk.INVALID_LIST_POSITION;
        syncing_selection = false;
    }

    private void on_selection_changed () {
        if (syncing_selection) {
            return;
        }

        uint position = selection.selected;
        if (position == Gtk.INVALID_LIST_POSITION) {
            return;
        }

        var row = (Row) store.get_item (position);
        if (row.is_category || !row.item.selectable) {
            // Not selectable: put the selection back where it was
            sync_selection ();
            return;
        }

        if (row.item != _selected) {
            _selected = row.item;
            item_selected (row.item);
        }
    }

    private void apply_selection (Item? item, bool scroll) {
        if (item == null) {
            syncing_selection = true;
            selection.selected = Gtk.INVALID_LIST_POSITION;
            syncing_selection = false;
            _selected = null;
            item_selected (null);
        } else if (item.selectable) {
            int position = index_of (item);
            if (position < 0) {
                return;
            }

            if (scroll) {
                list_view.scroll_to (position, Gtk.ListScrollFlags.NONE, null);
            }

            if (item != _selected) {
                _selected = item;
                sync_selection ();
                item_selected (item);
            } else {
                sync_selection ();
            }
        }
    }

    private void select_by_user (Item item) {
        if (item.selectable && !(item is ExpandableItem && depth_of (item) == 0)) {
            apply_selection (item, false);
        }
    }

    private void on_activate (uint position) {
        var row = store.get_item (position) as Row;
        if (row != null) {
            row.item.activated ();
        }
    }

    private bool on_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
        var modifiers = state & Gtk.accelerator_get_default_mod_mask ();
        var item = _selected;

        if (edited != null) {
            return false;
        }

        switch (keyval) {
            case Gdk.Key.F2:
                if (item != null && modifiers == 0 && item.editable) {
                    return start_editing_item (item);
                }

                break;
            case Gdk.Key.Menu:
            case Gdk.Key.F10:
                if (item != null && (keyval == Gdk.Key.Menu || modifiers == Gdk.ModifierType.SHIFT_MASK)) {
                    var widget = widgets[item];
                    if (widget != null) {
                        popup_context_menu (item, widget, widget.get_width () / 2.0, widget.get_height () / 2.0);
                        return true;
                    }
                }

                break;
            case Gdk.Key.Right:
            case Gdk.Key.Left:
                var expandable = item as ExpandableItem;
                if (expandable != null && modifiers == 0 && expandable.collapsible) {
                    bool expand = keyval == Gdk.Key.Right;
                    if (expandable.expanded != expand) {
                        expandable.expanded = expand;
                        return true;
                    }
                }

                break;
            default:
                break;
        }

        return false;
    }

    private void popup_context_menu (Item item, Gtk.Widget parent, double x, double y) {
        var menu_model = item.get_context_menu ();
        if (menu_model == null) {
            return;
        }

        var popover = new Gtk.PopoverMenu.from_model (menu_model) {
            has_arrow = false,
            halign = Gtk.Align.START
        };
        popover.set_parent (parent);
        popover.pointing_to = Gdk.Rectangle () { x = (int) x, y = (int) y, width = 1, height = 1 };
        popover.closed.connect (() => {
            Idle.add (() => {
                popover.unparent ();
                return Source.REMOVE;
            });
        });
        popover.popup ();
    }

    // Row widgets, to reach them for editing

    private void register_widget (Item item, RowWidget widget) {
        widgets[item] = widget;
        if (item == pending_edit) {
            pending_edit = null;
            Idle.add (() => {
                if (widgets[item] == widget && widget.bound_item == item) {
                    widget.begin_editing ();
                }

                return Source.REMOVE;
            });
        }
    }

    private void unregister_widget (Item item, RowWidget widget) {
        if (widgets.has_key (item) && widgets[item] == widget) {
            widgets.unset (item);
        }
    }

    private void editing_finished (Item item) {
        if (edited == item) {
            edited = null;
        }

        list_view.grab_focus ();
    }

    // Public API

    public bool has_item (Item item) {
        if (item == _root) {
            return false;
        }

        var ancestor = item.parent;
        while (ancestor != null) {
            if (ancestor == _root) {
                return true;
            }

            ancestor = ancestor.parent;
        }

        return false;
    }

    public void set_filter_func (VisibleFunc? visible_func, bool refilter) {
        filter_func = visible_func;
        if (refilter) {
            this.refilter ();
        }
    }

    public void refilter () {
        mark_dirty ();
        flush ();
    }

    public bool is_item_expanded (Item item) requires (has_item (item)) {
        flush ();
        var expandable = item as ExpandableItem;
        return expandable != null && expandable.expanded && index_of (item) >= 0;
    }

    public bool start_editing_item (Item item) requires (has_item (item)) requires (item.editable)
    requires (item.selectable) {
        flush ();
        if (edited == item) {
            return false;
        }

        if (index_of (item) < 0) {
            warning ("Could not edit \"%s\": item not displayed", item.name);
            return false;
        }

        stop_editing ();
        edited = item;
        var widget = widgets[item];
        if (widget != null) {
            widget.begin_editing ();
        } else {
            // Not on screen: bring it in, and edit once its widget exists
            pending_edit = item;
            list_view.scroll_to (index_of (item), Gtk.ListScrollFlags.NONE, null);
        }

        return true;
    }

    public void stop_editing () {
        if (edited == null) {
            return;
        }

        var widget = widgets[edited];
        pending_edit = null;
        if (widget != null) {
            widget.finish_editing (false);
        }

        edited = null;
    }

    public bool scroll_to_item (
        Item item,
        bool expand_parents = true,
        bool use_align = false,
        float row_align = 0
    ) requires (has_item (item)) {
        if (expand_parents && item.parent != null) {
            item.parent.expand_with_parents ();
        }

        flush ();
        int position = index_of (item);
        if (position < 0) {
            return false;
        }

        list_view.scroll_to (position, Gtk.ListScrollFlags.NONE, null);
        return true;
    }

    public Item? get_previous_item (Item reference) requires (has_item (reference)) {
        flush ();
        var siblings = visible_children (reference.parent, depth_of (reference));
        int index = siblings.index_of (reference);
        return index > 0 ? siblings[index - 1] : null;
    }

    public Item? get_next_item (Item reference) requires (has_item (reference)) {
        flush ();
        var siblings = visible_children (reference.parent, depth_of (reference));
        int index = siblings.index_of (reference);
        return index >= 0 && index < siblings.size - 1 ? siblings[index + 1] : null;
    }

    public new Item? get_first_child (ExpandableItem parent) {
        return get_nth_child (parent, 0);
    }

    public new Item? get_last_child (ExpandableItem parent) {
        return get_nth_child (parent, (int) get_n_visible_children (parent) - 1);
    }

    public uint get_n_visible_children (ExpandableItem parent) {
        flush ();
        return visible_children (parent, parent == _root ? 0 : depth_of (parent) + 1).size;
    }

    private Item? get_nth_child (ExpandableItem parent, int index) {
        if (index < 0) {
            return null;
        }

        flush ();
        var children = visible_children (parent, parent == _root ? 0 : depth_of (parent) + 1);
        return index < children.size ? children[index] : null;
    }

    /** The vertical adjustment of the scrolled list. */
    public Gtk.Adjustment vadjustment {
        get { return scrolled_window.vadjustment; }
    }

    public new void grab_focus () {
        list_view.grab_focus ();
    }
}
}
