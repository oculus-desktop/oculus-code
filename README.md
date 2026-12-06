> **Oculus Desktop fork.** This is `oculus-desktop/oculus-code`, a downstream fork of [elementary Code](https://github.com/elementary/code)
> (upstream release 8.4.0, GTK3). It is versioned with the platform (`27.0-<N>` tags), built as the `com.oculusdesktop.code`
> Flatpak by [flatpak-remote](https://github.com/oculus-desktop/flatpak-remote), and adds developer integration (host git and
> terminal, LSP, project tasks). Changes are never sent to elementary. See the Oculus `docs` repository (ADR 0010).

# Code
[![Translation status](https://l10n.elementary.io/widgets/code/-/svg-badge.svg)](https://l10n.elementary.io/projects/code/?utm_source=widget)

![Screenshot](data/screenshot.png?raw=true)

## Building, Testing, and Installation

You'll need the following dependencies:
* meson
* libeditorconfig-dev
* libgail-3-dev
* libgee-0.8-dev
* libgit2-glib-1.0-dev
* libgtksourceview-4-dev
* libgtkspell3-3-dev
* libgranite-dev >= 6.0.0
* libhandy-1-dev >= 0.90.0
* libpeas-2-dev
* libsoup-3.0-dev
* libvala-0.48-dev (or higher)
* libvte-2.91-dev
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
