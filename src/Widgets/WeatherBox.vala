/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/**
 * Settings for the weather indicator in the panel.
 */
public class DateTime.WeatherBox : Gtk.Box {
    public const string SCHEMA = "com.oculusdesktop.panel.weather";

    // A city from libgweather, or a US town from the Census list, which has only coordinates
    private class Place : Object {
        public string label { get; set; }
        public string name;
        public double latitude;
        public double longitude;
        public GWeather.Location? location;
    }

    private const string CENSUS_PLACES = "/com/oculusdesktop/settings/datetime/us-places.tsv";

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

            var location = place.location;
            // Towns become locations only once picked; there are tens of thousands of them
            if (location == null && place.name != null) {
                location = new GWeather.Location.detached (place.name, null, place.latitude, place.longitude);
            }

            settings.set_value ("location", new Variant.maybe (
                VariantType.VARIANT,
                location == null ? null : new Variant.variant (location.serialize ())
            ));
        });
    }

    private void fill_places () {
        var cities = new GLib.List<Place> ();
        var towns = new GenericSet<string> (str_hash, str_equal);
        load_towns (ref cities, towns);

        var world = GWeather.Location.get_world ();
        if (world != null) {
            collect (world, towns, ref cities);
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

    private static void load_towns (ref GLib.List<Place> cities, GenericSet<string> towns) {
        try {
            var bytes = resources_lookup_data (CENSUS_PLACES, ResourceLookupFlags.NONE);
            var builder = new StringBuilder ();
            builder.append_len ((string) bytes.get_data (), (ssize_t) bytes.get_size ());

            var country = _("United States");
            foreach (unowned var line in builder.str.split ("\n")) {
                var fields = line.split ("\t");
                if (fields.length != 4) {
                    continue;
                }

                towns.add ("%s\t%s".printf (fields[0], fields[1]));
                cities.prepend (new Place () {
                    label = "%s, %s, %s".printf (fields[0], fields[1], country),
                    name = fields[0],
                    latitude = double.parse (fields[2]),
                    longitude = double.parse (fields[3])
                });
            }
        } catch (Error e) {
            warning ("Could not read the list of towns: %s", e.message);
        }
    }

    // libgweather's cities are kept for everywhere the town list does not have them
    private static void collect (GWeather.Location location, GenericSet<string> towns, ref GLib.List<Place> cities) {
        if (location.get_level () == GWeather.LocationLevel.CITY) {
            string? state = null;
            string? country = null;
            for (var parent = location.get_parent (); parent != null; parent = parent.get_parent ()) {
                var level = parent.get_level ();
                if (level == GWeather.LocationLevel.ADM1) {
                    state = parent.get_name ();
                } else if (level == GWeather.LocationLevel.COUNTRY) {
                    country = parent.get_name ();
                }
            }

            var name = location.get_name ();
            var code = location.get_country ();
            if (code == "US" && state != null && towns.contains ("%s\t%s".printf (name, state))) {
                return;
            }

            string[] parts = { name };
            if (state != null) {
                parts += state;
            }
            if (country != null) {
                parts += country;
            }

            double latitude, longitude;
            location.get_coords (out latitude, out longitude);
            cities.prepend (new Place () {
                label = string.joinv (", ", parts),
                name = name,
                latitude = latitude,
                longitude = longitude,
                location = location
            });
            return;
        }

        GWeather.Location? child = null;
        while ((child = location.next_child (child)) != null) {
            collect (child, towns, ref cities);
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

        // A libgweather city chosen before may now be listed as its Census town, at slightly
        // different coordinates: take the closest entry of the same name
        double latitude, longitude;
        location.get_coords (out latitude, out longitude);
        uint best = 0;
        var best_distance = 0.3;
        for (uint i = 1; i < places.get_n_items (); i++) {
            var place = (Place) places.get_item (i);
            if (place.name != location.get_name ()) {
                continue;
            }

            var distance = Math.fabs (place.latitude - latitude) + Math.fabs (place.longitude - longitude);
            if (distance < best_distance) {
                best = i;
                best_distance = distance;
            }
        }

        if (best != 0) {
            place_dropdown.selected = best;
        }
    }
}
