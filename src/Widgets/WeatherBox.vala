/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/**
 * Settings for the weather indicator in the panel.
 */
public class DateTime.WeatherBox : Gtk.Box {
    public const string SCHEMA = "com.oculusdesktop.panel.weather";

    private class Place : Object {
        public string label { get; set; }
        public GWeather.Location? location;
    }

    private GLib.Settings settings;
    private Gtk.DropDown place_dropdown;
    private GLib.ListStore places;
    private bool filling = true;

    construct {
        orientation = Gtk.Orientation.VERTICAL;
        spacing = 12;
        settings = new GLib.Settings (SCHEMA);

        var show_switch = new Gtk.Switch () {
            valign = Gtk.Align.CENTER
        };
        var show_label = new Granite.HeaderLabel (_("Weather")) {
            hexpand = true,
            mnemonic_widget = show_switch,
            secondary_text = _("Current conditions and forecast next to the clock")
        };

        var alerts_switch = new Gtk.Switch () {
            valign = Gtk.Align.CENTER
        };
        var alerts_label = new Granite.HeaderLabel (_("Severe Weather Notifications")) {
            hexpand = true,
            mnemonic_widget = alerts_switch,
            secondary_text = _("United States only. Not a substitute for a weather radio: nothing arrives while this computer is asleep, idle, logged out or offline.")
        };

        places = new GLib.ListStore (typeof (Place));
        place_dropdown = new Gtk.DropDown (places, new Gtk.PropertyExpression (typeof (Place), null, "label")) {
            enable_search = true,
            search_match_mode = Gtk.StringFilterMatchMode.SUBSTRING,
            hexpand = true
        };
        var place_label = new Gtk.Label (_("Location:")) {
            mnemonic_widget = place_dropdown
        };

        var show_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        show_box.append (show_label);
        show_box.append (show_switch);

        var alerts_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        alerts_box.append (alerts_label);
        alerts_box.append (alerts_switch);

        var place_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        place_box.append (place_label);
        place_box.append (place_dropdown);

        var note = new Gtk.Label (
            _("“Automatic” uses Location Services. Your location is sent to the US National Weather Service within the United States, and only the nearest city to the Norwegian Meteorological Institute and NOAA elsewhere. Radar pictures come from NOAA and USGS.")
        ) {
            wrap = true,
            xalign = 0
        };
        note.add_css_class (Granite.CssClass.DIM);
        note.add_css_class (Granite.CssClass.SMALL);

        append (show_box);
        append (alerts_box);
        append (place_box);
        append (note);

        settings.bind ("enabled", show_switch, "active", SettingsBindFlags.DEFAULT);
        settings.bind ("alert-notifications", alerts_switch, "active", SettingsBindFlags.DEFAULT);
        settings.bind ("enabled", alerts_box, "sensitive", SettingsBindFlags.GET);
        settings.bind ("enabled", place_box, "sensitive", SettingsBindFlags.GET);

        // Reading the whole city list takes a moment, so the page comes up first
        Idle.add (() => {
            fill_places ();
            return Source.REMOVE;
        });

        place_dropdown.notify["selected"].connect (() => {
            var place = (Place?) place_dropdown.selected_item;
            if (filling || place == null) {
                return;
            }

            settings.set_value ("location", new Variant.maybe (
                VariantType.VARIANT,
                place.location == null ? null : new Variant.variant (place.location.serialize ())
            ));
        });
    }

    private void fill_places () {
        var cities = new GLib.List<Place> ();
        var world = GWeather.Location.get_world ();
        if (world != null) {
            collect (world, ref cities);
        }

        cities.sort ((a, b) => a.label.collate (b.label));

        Object[] items = { new Place () { label = _("Automatic") } };
        foreach (unowned var city in cities) {
            items += city;
        }
        places.splice (0, 0, items);

        select_stored (world);
        filling = false;
    }

    private static void collect (GWeather.Location location, ref GLib.List<Place> cities) {
        if (location.get_level () == GWeather.LocationLevel.CITY) {
            string[] parts = { location.get_name () };
            for (var parent = location.get_parent (); parent != null; parent = parent.get_parent ()) {
                var level = parent.get_level ();
                if (level == GWeather.LocationLevel.ADM1 || level == GWeather.LocationLevel.COUNTRY) {
                    parts += parent.get_name ();
                }
            }

            cities.prepend (new Place () {
                label = string.joinv (", ", parts),
                location = location
            });
            return;
        }

        GWeather.Location? child = null;
        while ((child = location.next_child (child)) != null) {
            collect (child, ref cities);
        }
    }

    private void select_stored (GWeather.Location? world) {
        Variant? stored;
        settings.get ("location", "mv", out stored);
        if (stored == null || world == null) {
            return;
        }

        var location = world.deserialize (stored);
        if (location == null) {
            return;
        }

        for (uint i = 1; i < places.get_n_items (); i++) {
            var place = (Place) places.get_item (i);
            if (place.location.equal (location)) {
                place_dropdown.selected = i;
                return;
            }
        }
    }
}
