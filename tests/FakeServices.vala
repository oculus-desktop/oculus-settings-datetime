/* Stand-ins for timedated, AccountsService and the desktop portal. They answer from their own thread because the
 * page calls them synchronously. */

[DBus (name = "org.freedesktop.timedate1")]
public class FakeTimedate : Object {
    private static Mutex mutex;
    private static string[] calls = {};
    public static bool can_ntp = true;
    public static bool ntp = true;
    public static bool synchronized = false;
    public static string zone = "Europe/London";
    public static unowned DBusConnection bus;

    public static void record (string call) {
        mutex.lock ();
        calls += call;
        mutex.unlock ();
    }

    public static string[] taken () {
        mutex.lock ();
        var result = calls;
        calls = {};
        mutex.unlock ();
        return result;
    }

    public string timezone { owned get { return zone; } }
    [DBus (name = "LocalRTC")]
    public bool local_rtc { get { return false; } }
    [DBus (name = "CanNTP")]
    public bool can_use_ntp { get { return can_ntp; } }
    [DBus (name = "NTP")]
    public bool uses_ntp { get { return ntp; } }
    [DBus (name = "NTPSynchronized")]
    public bool ntp_synchronized { get { return synchronized; } }

    public void set_time (int64 usec_utc, bool relative, bool user_interaction) throws DBusError, IOError {
        record ("SetTime %s %s".printf (usec_utc.to_string (), relative.to_string ()));
    }

    public void set_timezone (string timezone, bool user_interaction) throws DBusError, IOError {
        zone = timezone;
        record ("SetTimezone " + timezone);
    }

    [DBus (name = "SetNTP")]
    public void set_ntp (bool use_ntp, bool user_interaction) throws DBusError, IOError {
        ntp = use_ntp;
        record ("SetNTP " + use_ntp.to_string ());
    }

    /* As timedated does when something changes it */
    public static void announce () {
        var changed = new VariantBuilder (new VariantType ("a{sv}"));
        changed.add ("{sv}", "NTP", new Variant.boolean (ntp));
        changed.add ("{sv}", "CanNTP", new Variant.boolean (can_ntp));
        changed.add ("{sv}", "NTPSynchronized", new Variant.boolean (synchronized));
        try {
            bus.emit_signal (null, "/org/freedesktop/timedate1", "org.freedesktop.DBus.Properties",
                             "PropertiesChanged",
                             new Variant ("(sa{sv}as)", "org.freedesktop.timedate1", changed, null));
        } catch (Error e) {
            error (e.message);
        }
    }
}

[DBus (name = "org.freedesktop.Accounts")]
public class FakeAccounts : Object {
    public ObjectPath find_user_by_name (string username) throws DBusError, IOError {
        return new ObjectPath ("/org/freedesktop/Accounts/User1000");
    }
}

[DBus (name = "io.elementary.pantheon.AccountsService")]
public class FakeUser : Object {
    public static string format = "12h";
    public string time_format {
        owned get { return format; }
        set {
            format = value;
            FakeTimedate.record ("TimeFormat " + value);
        }
    }
}

[DBus (name = "org.freedesktop.portal.Settings")]
public class FakePortal : Object {
    public Variant read_one (string space, string key) throws DBusError, IOError {
        switch (key) {
            case "color-scheme":
                return new Variant.uint32 (0);
            case "clock-format":
                return new Variant.string ("24h");
            default:
                throw new IOError.NOT_FOUND ("no such setting");
        }
    }

    public Variant read (string space, string key) throws DBusError, IOError {
        return new Variant.variant (read_one (space, key));
    }
}

void start_fake_services () {
    var ready = new AsyncQueue<string> ();
    new Thread<void> ("services", () => {
        var context = new MainContext ();
        context.push_thread_default ();
        try {
            var connection = new DBusConnection.for_address_sync (
                Environment.get_variable ("DBUS_SESSION_BUS_ADDRESS"),
                DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
            FakeTimedate.bus = connection;
            connection.register_object ("/org/freedesktop/timedate1", new FakeTimedate ());
            connection.register_object ("/org/freedesktop/Accounts", new FakeAccounts ());
            connection.register_object ("/org/freedesktop/Accounts/User1000", new FakeUser ());
            connection.register_object ("/org/freedesktop/portal/desktop", new FakePortal ());
            string[] names = {
                "org.freedesktop.timedate1", "org.freedesktop.Accounts", "org.freedesktop.portal.Desktop"
            };
            foreach (unowned string name in names) {
                connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                      "RequestName", new Variant ("(su)", name, 0), null,
                                      DBusCallFlags.NONE, -1);
            }

            ready.push ("ready");
            new MainLoop (context).run ();
        } catch (Error e) {
            error (e.message);
        }
    });
    ready.pop ();
}
