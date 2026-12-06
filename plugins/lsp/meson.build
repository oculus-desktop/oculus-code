module_name = 'lsp'

module_files = [
    'plugin.vala',
    'RpcClient.vala',
    'Servers.vala',
    'Session.vala',
    'Text.vala',
    'Edits.vala',
    'LspOutline.vala'
]

module_deps = [
    codecore_dep,
    dependency('json-glib-1.0'),
    dependency('gee-0.8'),
    meson.get_compiler('vala').find_library('posix')
]

shared_module(
    module_name,
    module_files,
    dependencies: module_deps,
    c_args: ['-DG_LOG_DOMAIN="io.elementary.code.plugin.lsp"'],
    install: true,
    install_dir: pluginsdir / module_name,
)

install_data('lsp-servers.json', install_dir: pluginsdir / module_name)

custom_target(module_name + '.plugin_merge',
    input: module_name + '.plugin',
    output: module_name + '.plugin',
    command : [msgfmt,
               '--desktop',
               '--keyword=Description',
               '--keyword=Name',
               '-d' + meson.project_source_root () / 'po' / 'plugins',
               '--template=@INPUT@',
               '-o@OUTPUT@',
               ],
    install : true,
    install_dir: pluginsdir / module_name,
)
