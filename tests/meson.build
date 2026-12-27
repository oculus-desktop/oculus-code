# Built only for `meson test`
src = meson.project_source_root()

test_env = environment()
test_env.set('GSETTINGS_BACKEND', 'memory')
test_env.set('GSETTINGS_SCHEMA_DIR', meson.current_build_dir())
test_env.set('LANG_SPECS_DIR', src / 'data' / 'language-specs')
test_env.set('STYLES_DIR', src / 'data' / 'styles')
test_env.prepend('PATH', meson.current_source_dir() / 'lsp')

test_schemas = custom_target('test-schemas',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', src / 'data'],
    build_by_default: false
)

json_dep = dependency('json-glib-1.0')

test('completion-policy', executable('completion-policy-test',
    'completion-policy-test.vala', src / 'src' / 'Services' / 'CompletionPolicy.vala',
    dependencies: [gio_unix_dep, git_dep],
    build_by_default: false
), env: test_env)

test('git-ignore', executable('git-ignore-test',
    'git-ignore-test.vala', src / 'src' / 'Services' / 'CompletionPolicy.vala',
    dependencies: [glib_dep, gio_unix_dep, git_dep],
    build_by_default: false
), env: test_env)

test('languages', executable('languages-test',
    'languages-test.vala',
    dependencies: [gtk_dep, gtksourceview_dep],
    build_by_default: false
), env: test_env)

test('tasks', executable('tasks-test',
    'tasks-test.vala', src / 'plugins' / 'tasks' / 'Providers.vala', src / 'plugins' / 'tasks' / 'Parsers.vala',
    dependencies: [gio_unix_dep, json_dep, gee_dep],
    build_by_default: false
), env: test_env)

test('lsp-client', executable('rpc-test',
    'lsp' / 'rpc-test.vala',
    src / 'plugins' / 'lsp' / 'RpcClient.vala',
    src / 'plugins' / 'lsp' / 'Servers.vala',
    src / 'plugins' / 'lsp' / 'Session.vala',
    src / 'plugins' / 'lsp' / 'Text.vala',
    src / 'src' / 'Services' / 'HostExec.vala',
    dependencies: [gtk_dep, gtksourceview_dep, json_dep, gee_dep, posix_dep, gio_unix_dep],
    c_args: ['-DGETTEXT_PACKAGE="test"'],
    build_by_default: false
), env: test_env)

test('color-scheme', executable('color-scheme-test',
    'color-scheme-test.vala',
    dependencies: [codecore_dep, meson.get_compiler('c').find_library('m')],
    build_by_default: false
), env: test_env)

test('window', executable('window-test',
    'window-test.vala',
    dependencies: codecore_dep,
    build_by_default: false
), env: test_env, depends: test_schemas, timeout: 120)

if get_option('plugins')
    plugins_env = environment()
    plugins_env.set('GSETTINGS_BACKEND', 'memory')
    plugins_env.set('GSETTINGS_SCHEMA_DIR', meson.current_build_dir())
    plugins_env.set('TEST_PLUGINS', meson.project_build_root() / 'plugins')
    plugins_env.prepend('PATH', meson.current_source_dir() / 'lsp')

    test('plugins', executable('plugins-test',
        'plugins-test.vala', 'testlib.vala',
        dependencies: [codecore_dep, dependency('libspelling-1')],
        build_by_default: false
    ), env: plugins_env, depends: test_schemas, timeout: 400,
    # Windows on one display take the keyboard from each other
    is_parallel: false)
endif

project_env = environment()
project_env.set('GSETTINGS_BACKEND', 'memory')
project_env.set('GSETTINGS_SCHEMA_DIR', meson.current_build_dir())

test('project', executable('project-test',
    'project-test.vala', 'testlib.vala',
    dependencies: codecore_dep,
    build_by_default: false
), env: project_env, depends: test_schemas, timeout: 400, is_parallel: false)
