# The page's own sources against stand-ins for timedated and AccountsService on a private bus
test_schemas = custom_target(
    'gschemas.compiled',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', meson.current_source_dir()],
    build_by_default: false,
)

datetime_test = executable(
    'datetime-test',
    'DateTimeTest.vala',
    'FakeServices.vala',
    plug_files,
    gresource,
    config_file,
    dependencies: plug_deps,
    build_by_default: false,
    install: false,
)

foreach area : ['page', 'weather']
    test(area, datetime_test,
        args: [area],
        depends: test_schemas,
        env: [
            'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
            'GSETTINGS_BACKEND=memory',
            'TZ=UTC',
        ],
    )
endforeach
