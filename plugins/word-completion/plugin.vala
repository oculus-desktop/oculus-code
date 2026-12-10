/*
 * Copyright (c) 2011 Lucas Baudin <xapantu@gmail.com>
 * Copyright (c) 2014-2025 elementary, Inc. (https://elementary.io)
 *
 * This is a free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation; either version 2 of the
 * License, or (at your option) any later version.
 *
 * This is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * General Public License for more details.
 *
 * You should have received a copy of the GNU General Public
 * License along with this program; see the file COPYING.  If not,
 * write to the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301 USA.
 *
 */

public class Scratch.Plugins.Completion : Peas.ExtensionBase, Scratch.Services.ActivatablePlugin {
    public Object object { owned get; set construct; }

    // GtkSourceView 5 has no way to list a completion's providers, so the one added to each view is kept here
    private Gee.HashMap<GtkSource.View, GtkSource.CompletionWords> providers =
        new Gee.HashMap<GtkSource.View, GtkSource.CompletionWords> ();
    public GtkSource.View? current_view {get; private set;}
    public Scratch.Services.Document current_document {get; private set;}

    private Scratch.Services.Interface plugins;

    public void activate () {
        plugins = (Scratch.Services.Interface) object;
        plugins.hook_document.connect (on_new_source_view);
    }

    public void deactivate () {
        plugins.hook_document.disconnect (on_new_source_view);
        foreach (var view in providers.keys.to_array ()) {
            cleanup (view);
        }
    }

    public void update_state () {

    }

    public void on_new_source_view (Scratch.Services.Document doc) {
        if (current_view != null) {
            if (current_view == doc.source_view) {
                return;
            }

            cleanup (current_view);
        }

        current_document = doc;
        current_view = doc.source_view;

        var comp_provider = new GtkSource.CompletionWords (provider_name_from_document (doc));
        comp_provider.register (current_view.buffer);
        current_view.completion.add_provider (comp_provider);
        current_view.completion.show_icons = true;
        providers[current_view] = comp_provider;
    }

    private string provider_name_from_document (Scratch.Services.Document doc) {
        return _("%s - Word Completion").printf (doc.get_basename ());
    }

    private void cleanup (GtkSource.View view) {
        GtkSource.CompletionWords provider;
        if (providers.unset (view, out provider)) {
            /* Only remove the provider added by this plug in */
            debug ("removing provider %s", provider.get_title ());
            provider.unregister (view.buffer);
            view.completion.remove_provider (provider);
        }
    }
}

[ModuleInit]
public void peas_register_types (GLib.TypeModule module) {
    var objmodule = module as Peas.ObjectModule;
    objmodule.register_extension_type (typeof (Scratch.Services.ActivatablePlugin),
                                       typeof (Scratch.Plugins.Completion));
}
