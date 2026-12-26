/* usage: datetime-test page|weather */

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

delegate bool Condition ();

void wait_until (Condition condition) {
    var deadline = get_monotonic_time () + 10 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (2000);
        }
    }
}

void spin (uint milliseconds) {
    var deadline = get_monotonic_time () + milliseconds * TimeSpan.MILLISECOND;
    while (get_monotonic_time () < deadline) {
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (2000);
        }
    }
}

Gee.ArrayList<Gtk.Widget> find_all (Gtk.Widget root, Type type) {
    var found = new Gee.ArrayList<Gtk.Widget> ();
    if (root.get_type ().is_a (type)) {
        found.add (root);
    }

    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        found.add_all (find_all (child, type));
    }

    return found;
}

Gtk.CheckButton check_labelled (Gtk.Widget root, string label) {
    foreach (var widget in find_all (root, typeof (Gtk.CheckButton))) {
        var check = (Gtk.CheckButton) widget;
        if (check.label == label) {
            return check;
        }
    }

    error ("no check button %s", label);
}

bool shows_label (Gtk.Widget root, string text) {
    foreach (var widget in find_all (root, typeof (Gtk.Label))) {
        if (((Gtk.Label) widget).label == text && widget.visible) {
            return true;
        }
    }

    return false;
}

/* Calls made to the fakes since the last look, waiting for the expected one */
void expect_call (string prefix) {
    string[] seen = {};
    wait_until (() => {
        foreach (unowned string call in FakeTimedate.taken ()) {
            seen += call;
        }

        foreach (unowned string call in seen) {
            if (call.has_prefix (prefix)) {
                return true;
            }
        }

        return false;
    });
}

Gtk.Window show (Gtk.Widget child) {
    var window = new Gtk.Window () { child = child, default_width = 900, default_height = 900 };
    window.present ();
    spin (300);
    return window;
}

/* The plug the cases ask, fresh for each, with the fakes and settings as they start out */
DateTime.Plug? plug;

void plug_up (void* fixture) {
    FakeTimedate.can_ntp = true;
    FakeTimedate.ntp = true;
    FakeTimedate.synchronized = false;
    FakeTimedate.zone = "Europe/London";
    FakeTimedate.taken ();
    FakeUser.format = "12h";
    foreach (unowned var id in new string[] {
        "io.elementary.desktop.wingpanel.datetime", "org.gnome.desktop.interface", "org.gnome.desktop.datetime"
    }) {
        reset_all (new Settings (id));
    }

    plug = new DateTime.Plug ();
}

void plug_down (void* fixture) {
    /* GLib also calls this for a case that a filtered run leaves out, which was never set up */
    if (plug == null) {
        return;
    }

    destroy_windows ();
    plug = null;
}

void reset_all (Settings settings) {
    foreach (unowned var key in settings.settings_schema.list_keys ()) {
        settings.reset (key);
    }
}

void destroy_windows () {
    var toplevels = Gtk.Window.get_toplevels ();
    Gtk.Window[] open = {};
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        open += (Gtk.Window) toplevels.get_item (i);
    }

    foreach (unowned var window in open) {
        window.destroy ();
    }
}

bool weather_is_up = false;

void weather_up (void* fixture) {
    reset_all (new Settings (DateTime.WeatherBox.SCHEMA));
    weather_is_up = true;
}

void weather_down (void* fixture) {
    if (!weather_is_up) {
        return;
    }

    weather_is_up = false;
    destroy_windows ();
}

void test_page () {
    var page = plug.get_widget ();
    assert_true (page == plug.get_widget ());
    show (page);
    var panel_clock = new Settings ("io.elementary.desktop.wingpanel.datetime");

    // The person's own format comes from AccountsService
    var meridiem = check_labelled (page, "AM/PM");
    wait_until (() => meridiem.active);
    check_labelled (page, "24-hour").active = true;
    expect_call ("TimeFormat 24h");
    assert_cmpstr (panel_clock.get_string ("clock-format"), CompareOperator.EQ, "24h");
    assert_cmpstr (new Settings ("org.gnome.desktop.interface").get_string ("clock-format"),
                   CompareOperator.EQ, "24h");
    meridiem.active = true;
    expect_call ("TimeFormat 12h");
    assert_cmpstr (panel_clock.get_string ("clock-format"), CompareOperator.EQ, "12h");

    check_labelled (page, "Seconds").active = true;
    assert_true (panel_clock.get_boolean ("clock-show-seconds"));
    check_labelled (page, "Date").active = false;
    assert_false (check_labelled (page, "Day of the week").sensitive);

    // Network time, as timedated reports it
    var automatic = check_labelled (page, "Set automatically");
    assert_true (automatic.active);
    assert_true (shows_label (page, "Waiting for network time synchronization…"));
    FakeTimedate.synchronized = true;
    FakeTimedate.announce ();
    wait_until (() => shows_label (page, "Clock is synchronized with network time"));

    var pickers = find_all (page, typeof (Granite.TimePicker));
    var time_picker = (Granite.TimePicker) pickers[0];
    assert_false (time_picker.parent.sensitive);

    FakeTimedate.taken ();
    FakeTimedate.ntp = false;
    FakeTimedate.announce ();
    wait_until (() => !automatic.active);
    // Following timedated is not asking it to change
    spin (200);
    assert_cmpuint (FakeTimedate.taken ().length, CompareOperator.EQ, 0);
    assert_true (time_picker.parent.sensitive);

    automatic.active = true;
    expect_call ("SetNTP true");

    // Picking a time an hour on sets the clock to about then
    FakeTimedate.taken ();
    var later = new GLib.DateTime.now_local ().add_hours (1);
    time_picker.time = later;
    time_picker.time_changed ();
    string[] calls = {};
    wait_until (() => (calls = FakeTimedate.taken ()).length > 0);
    var parts = calls[0].split (" ");
    assert_cmpstr (parts[0], CompareOperator.EQ, "SetTime");
    var seconds = int64.parse (parts[1]) / 1000000;
    var off = seconds - later.to_unix ();
    // Unless the hour wrapped past midnight
    if (later.get_day_of_year () == new GLib.DateTime.now_local ().get_day_of_year ()) {
        assert_true (off.abs () <= 90);
    }

    var date_picker = (Granite.DatePicker) find_all (page, typeof (Granite.DatePicker))[0];
    date_picker.date = new GLib.DateTime.now_local ().add_days (-2);
    expect_call ("SetTime");

    // Time zones
    var dropdown = (Gtk.DropDown) find_all (find_all (page, typeof (DateTime.TimeZoneGrid))[0],
                                            typeof (Gtk.DropDown))[0];
    assert_cmpstr (((ICal.Timezone) dropdown.selected_item).get_display_name (), CompareOperator.EQ,
                   "Europe/London");
    var model = dropdown.model;
    for (uint i = 0; i < model.get_n_items (); i++) {
        if (((ICal.Timezone) model.get_item (i)).get_display_name () == "Asia/Kolkata") {
            dropdown.selected = i;
        }
    }

    expect_call ("SetTimezone Asia/Kolkata");

    // The list shows each zone with its offset
    dropdown.activate ();
    var popover = (Gtk.Popover) find_all (dropdown, typeof (Gtk.Popover))[0];
    popover.popup ();
    ((Gtk.SearchEntry) find_all (popover, typeof (Gtk.SearchEntry))[0]).text = "Kolkata";
    wait_until (() => {
        foreach (var widget in find_all (popover, typeof (Gtk.Label))) {
            if (((Gtk.Label) widget).label == "Asia, Kolkata (UTC +5:30)") {
                return true;
            }
        }

        return false;
    });
    popover.popdown ();

    // Following the location turns the manual picker off
    var zone_grid = (Gtk.Widget) find_all (page, typeof (DateTime.TimeZoneGrid))[0];
    var symbol = (DateTime.Symbol) find_all (page, typeof (DateTime.Symbol))[0];
    new Settings ("org.gnome.desktop.datetime").set_boolean ("automatic-timezone", true);
    wait_until (() => !zone_grid.sensitive);
    assert_true (symbol.has_css_class ("accent"));

    // Without a time service there is nothing to switch on
    FakeTimedate.can_ntp = false;
    FakeTimedate.announce ();
    wait_until (() => !automatic.sensitive);
}

void test_search () {
    Gee.TreeMap<string, string>? results = null;
    plug.search.begin ("", (obj, res) => results = plug.search.end (res));
    wait_until (() => results != null);
    assert_true (results.has_key ("Date & Time → Time Zone"));
    assert_true (results.has_key ("Date & Time → Weather"));
}

void test_parser () {
    assert_cmpstr (DateTime.Parser.format_city ("America/Argentina/Buenos_Aires"), CompareOperator.EQ,
                   "America, Argentina, Buenos Aires");
    if (!FileUtils.test ("/usr/share/zoneinfo/zone.tab", FileTest.EXISTS)) {
        Test.skip ("no zone.tab");
        return;
    }

    var europe = DateTime.Parser.get_default ().get_timezones_from_continent ("Europe");
    assert_cmpstr (europe["London"], CompareOperator.EQ, "Europe/London");
    europe.foreach ((city, zone) => assert_true (zone.has_prefix ("Europe/")));
    assert_cmpstr (DateTime.Parser.get_default ().get_locations ().lookup ("+513030-0000731"),
                   CompareOperator.EQ, "Europe/London");
}

void test_weather () {
    var settings = new Settings (DateTime.WeatherBox.SCHEMA);
    var box = new DateTime.WeatherBox ();
    var window = show (box);
    var switches = find_all (box, typeof (Gtk.Switch));
    var place = (Gtk.DropDown) find_all (box, typeof (Gtk.DropDown))[0];
    assert_false (place.parent.sensitive);
    ((Gtk.Switch) switches[0]).active = true;
    assert_true (settings.get_boolean ("enabled"));
    assert_true (place.parent.sensitive);
    ((Gtk.Switch) switches[1]).active = true;
    assert_true (settings.get_boolean ("alert-notifications"));

    wait_until (() => place.model.get_n_items () > 1000);
    var labels = new Gtk.PropertyExpression (place.model.get_item_type (), null, "label");
    uint town = 0;
    for (uint i = 0; i < place.model.get_n_items () && town == 0; i++) {
        var value = Value (typeof (string));
        labels.evaluate (place.model.get_item (i), ref value);
        if (value.get_string ().has_prefix ("Boulder, Colorado, ")) {
            town = i;
        }
    }

    assert_cmpuint (town, CompareOperator.GT, 0);
    place.selected = town;
    Variant? stored;
    settings.get ("location", "mv", out stored);
    assert_nonnull (stored);
    var world = GWeather.Location.get_world ();
    var location = world.deserialize (stored);
    assert_cmpstr (location.get_name (), CompareOperator.EQ, "Boulder");
    window.destroy ();

    // The chosen town is selected again next time
    var again = new DateTime.WeatherBox ();
    show (again);
    var reopened = (Gtk.DropDown) find_all (again, typeof (Gtk.DropDown))[0];
    wait_until (() => reopened.selected == town);

    // Automatic stores no place
    reopened.selected = 0;
    settings.get ("location", "mv", out stored);
    assert_null (stored);
}

int main (string[] args) {
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }

    var area = args.length > 1 ? args[1] : "page";
    var display = Environment.get_variable ("DISPLAY"); // up () unsets it
    var bus = new TestDBus (TestDBusFlags.NONE);
    bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }

    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (!Gtk.init_check ()) {
        bus.stop ();
        return 77;
    }

    start_fake_services ();
    Adw.init ();

    if (area == "page") {
        var suite = new TestSuite ("plug");
        suite.add (new TestCase ("page", plug_up, (fixture) => test_page (), plug_down));
        suite.add (new TestCase ("search", plug_up, (fixture) => test_search (), plug_down));
        TestSuite.get_root ().add_suite ((owned) suite);
        Test.add_func ("/datetime/parser", test_parser);
    } else {
        var suite = new TestSuite ("datetime");
        suite.add (new TestCase ("weather", weather_up, (fixture) => test_weather (), weather_down));
        TestSuite.get_root ().add_suite ((owned) suite);
    }

    var result = Test.run ();
    Process.exit (result); // disposing of the TestDBus would wait half a minute
}
