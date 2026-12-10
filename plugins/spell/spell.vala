/*
 * Copyright (C) 2011-2015 Mario Guerriero <mefrio.g@gmail.com>
 * Copyright (C) 2016-2025 elementary, Inc. (https://elementary.io)


 * This program is free software: you can redistribute it and/or modify it under the
 * terms of the GNU Lesser General Public License version 3, as published by
 * the Free Software Foundation.
 *
 * This program is distributed in the hope that it will be useful, but
 * WITHOUT ANY WARRANTY; without even the implied warranties of
 * MERCHANTABILITY, SATISFACTORY QUALITY, or FITNESS FOR A PARTICULAR
 * PURPOSE.  See the GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program.  If not, see <http://www.gnu.org/licenses/>
 */

public class Scratch.Plugins.Spell: Peas.ExtensionBase, Scratch.Services.ActivatablePlugin {

    Scratch.Services.Interface plugins;

    private GLib.Settings settings;

    private string lang_dict;

    // One adapter per source view, which are the objects libspelling checks a buffer with
    private Gee.HashMap<Scratch.Widgets.SourceView, Spelling.TextBufferAdapter> adapters =
        new Gee.HashMap<Scratch.Widgets.SourceView, Spelling.TextBufferAdapter> ();
    private Spelling.Checker? checker = null;
    private bool no_dictionaries_reported = false;

    public Object object {owned get; set construct;}

    public void update_state () {
    }

    public void activate () {
        Spelling.init ();
        settings = new GLib.Settings ("io.elementary.code.plugins.spell");

        // Restore the last dictionary used.
        lang_dict = settings.get_string ("language");

        settings.changed.connect (settings_changed);

        plugins = (Scratch.Services.Interface) object;
        plugins.hook_document.connect (on_hook_document);
    }

    private Spelling.Checker? get_checker () {
        if (checker != null) {
            return checker;
        }

        var provider = Spelling.Provider.get_default ();
        if (provider == null) {
            return null;
        }

        var languages = provider.list_languages ();
        if (languages.get_n_items () == 0) {
            if (!no_dictionaries_reported) {
                no_dictionaries_reported = true;
                var dialog = new Granite.MessageDialog (
                    _("No Suitable Dictionaries Were Found"),
                    _("Please install at least one [aspell] dictionary."),
                    new ThemedIcon ("dialog-warning"),
                    Gtk.ButtonsType.CLOSE
                );
                dialog.response.connect (() => {
                    dialog.destroy ();
                });
                // The following code does not depend on the dialog response
                //so we can just show the dialog
                dialog.present ();
            }

            return null;
        }

        // Fall back to the provider's default if the saved dictionary is not installed
        if (!provider.supports_language (lang_dict)) {
            lang_dict = provider.get_default_code () ?? ((Spelling.Language) languages.get_item (0)).code;
        }

        checker = new Spelling.Checker (provider, lang_dict);
        return checker;
    }

    private void on_hook_document (Scratch.Services.Document d) {
        var view = d.source_view;
        if (adapters.has_key (view)) {
            return;
        }

        var spell_checker = get_checker ();
        if (spell_checker == null) {
            return;
        }

        var adapter = new Spelling.TextBufferAdapter ((GtkSource.Buffer) view.buffer, spell_checker);
        adapter.language = lang_dict;
        view.insert_action_group ("spelling", adapter);
        view.extra_menu = adapter.get_menu_model ();
        adapters[view] = adapter;

        // Detect changes of dictionary in the adapter
        adapter.notify["language"].connect (() => {
            lang_dict = adapter.language;
        });

        // Only check prose: no spell checking when we are editing a code file
        update_enabled (view);
        view.notify["language"].connect (() => update_enabled (view));
        d.doc_closed.connect (() => {
            view.insert_action_group ("spelling", null);
            adapters.unset (view);
        });
    }

    private void update_enabled (Scratch.Widgets.SourceView view) {
        var adapter = adapters[view];
        if (adapter != null) {
            var lang = ((GtkSource.Buffer) view.buffer).language;
            adapter.enabled = (lang == null || lang.id == "markdown");
        }
    }

    public void settings_changed () {
        var language = settings.get_string ("language");
        if (language == lang_dict) {
            return;
        }

        lang_dict = language;
        foreach (var adapter in adapters.values) {
            adapter.language = lang_dict;
        }
    }

    public void save_settings () {
        // Save the last dictionary used.
        settings.set_string ("language", lang_dict);
    }

    public void deactivate () {
        save_settings ();
        plugins.hook_document.disconnect (on_hook_document);
        settings.changed.disconnect (settings_changed);
        foreach (var entry in adapters.entries) {
            entry.key.insert_action_group ("spelling", null);
            entry.value.enabled = false;
        }

        adapters.clear ();
    }

}

[ModuleInit]
public void peas_register_types (GLib.TypeModule module) {
    var objmodule = module as Peas.ObjectModule;
    objmodule.register_extension_type (
        typeof (Scratch.Services.ActivatablePlugin),
        typeof (Scratch.Plugins.Spell)
    );
}
