> **Maintained by Oculus Desktop.** `oculus-desktop/oculus-code` originated as [elementary Code](https://github.com/elementary/code)
> (release 8.4.0, GTK3) and has been heavily modified. It is versioned with the platform (`27.0-<N>` tags), built as the `com.oculusdesktop.code`
> Flatpak by [flatpak-remote](https://github.com/oculus-desktop/flatpak-remote), and adds developer integration (host git and
> terminal, LSP, project tasks). Changes are never sent to elementary. See the Oculus `docs` repository (ADR 0010).

# Code
[![Translation status](https://l10n.elementary.io/widgets/code/-/svg-badge.svg)](https://l10n.elementary.io/projects/code/?utm_source=widget)

![Screenshot](data/screenshot.png?raw=true)

## Building, Testing, and Installation

You'll need the following dependencies:
* meson
* libeditorconfig-dev
* libgee-0.8-dev
* libgit2-glib-1.0-dev
* libgtksourceview-5-dev
* libspelling-1-dev
* libgranite-9-dev >= 9.0.0
* libgtk-4-dev >= 4.10
* libadwaita-1-dev >= 1.5
* libpeas-2-dev
* libsoup-3.0-dev
* libvala-0.48-dev (or higher)
* libghostty-gtk-dev >= 0.1.0 (Oculus package)
* valac

Run `meson build` to configure the build environment. Change to the build directory and run `ninja test` to build

    meson build --prefix=/usr
    cd build
    ninja test

To install, use `ninja install`, then execute with `com.oculusdesktop.code`

    sudo ninja install
    com.oculusdesktop.code

## Developer integration

- **Language servers** (`plugins/lsp`): completion, diagnostics (with a Problems list in the toolbar), hover, and go to definition (F12 or Ctrl+click). Servers come from the project, the host PATH, or `mise` on first use.
- **Run Task** (`plugins/tasks`, Ctrl+Shift+T): detects .NET, Maven, Gradle, uv/pip, Bundler/Rails, Cargo, Go, mise, just, make, npm-family and dev containers, and runs the chosen task in the terminal pane on the host.
- Tests: `tests/lsp/run.sh`, `tests/tasks-run.sh`.
