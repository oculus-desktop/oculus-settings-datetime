plug_files = files(
    'MainView.vala',
    'Plug.vala',
    'Parser.vala',
    'DateTime1.vala',
    'CurrentTimeManager.vala',
    'PantheonAccountsServicePlugin.vala',
    'Widgets/Symbol.vala',
    'Widgets/TimeZoneGrid.vala',
    'Widgets/WeatherBox.vala'
)

switchboard_dep = dependency('orbylissettings')
switchboard_plugsdir = switchboard_dep.get_pkgconfig_variable('plugsdir', define_variable: ['libdir', libdir])

plug_deps = [
    dependency('glib-2.0'),
    dependency('gio-2.0'),
    dependency('gobject-2.0'),
    dependency('granite-9'),
    dependency('gweather4'),
    dependency('gtk4', version: '>=4.20'),
    dependency('libadwaita-1', version: '>=1.4.0'),
    dependency('libical-glib'),
    meson.get_compiler('vala').find_library('posix'),
    switchboard_dep,
    meson.get_compiler('c').find_library('m', required : false)
]

shared_module(
    meson.project_name(),
    plug_files,
    gresource,
    config_file,
    dependencies: plug_deps,
    install: true,
    install_dir : join_paths(switchboard_plugsdir, 'system')
)
