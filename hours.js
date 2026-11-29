/* Open/closed state for shop.schedule. The page keeps its static weekly text if this does not run. */
(function (root) {
    var DAY_KEYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
    var SHORT = { sun: "Sun", mon: "Mon", tue: "Tue", wed: "Wed", thu: "Thu", fri: "Fri", sat: "Sat" };

    function minutes(value) {
        if (!value) return null;
        var parts = String(value).split(":");
        if (parts.length !== 2) return null;
        var hour = Number(parts[0]);
        var minute = Number(parts[1]);
        if (!isFinite(hour) || !isFinite(minute) || hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
        return hour * 60 + minute;
    }

    function entry(hours, key) {
        var weekly = hours.weekly || [];
        for (var i = 0; i < weekly.length; i++) {
            if (String(weekly[i].day || "").trim().toLowerCase() === key) return weekly[i];
        }
        return null;
    }

    function span(hours, key) {
        var item = entry(hours, key);
        if (!item || item.closed === true) return null;
        var open = minutes(item.open);
        var close = minutes(item.close);
        if (open == null || close == null || open >= close) return null;
        return { open: open, close: close };
    }

    function parts(date, timeZone) {
        var map = {};
        new Intl.DateTimeFormat("en-US", {
            timeZone: timeZone,
            hourCycle: "h23",
            weekday: "short",
            year: "numeric",
            month: "2-digit",
            day: "2-digit",
            hour: "2-digit",
            minute: "2-digit"
        }).formatToParts(date).forEach(function (part) {
            map[part.type] = part.value;
        });
        var hour = Number(map.hour);
        if (hour === 24) hour = 0;
        return {
            weekday: map.weekday,
            minutes: hour * 60 + Number(map.minute),
            key: map.year + "-" + map.month + "-" + map.day
        };
    }

    function dayKey(weekday) {
        var names = { Sun: "sun", Mon: "mon", Tue: "tue", Wed: "wed", Thu: "thu", Fri: "fri", Sat: "sat" };
        return names[weekday] || "sun";
    }

    function clock(total, forceMinutes) {
        var hour24 = Math.floor(total / 60);
        var minute = total % 60;
        var period = hour24 >= 12 ? "PM" : "AM";
        var hour12 = hour24 % 12 || 12;
        if (minute === 0 && !forceMinutes) return hour12 + " " + period;
        return hour12 + ":" + (minute < 10 ? "0" : "") + minute + " " + period;
    }

    function isClosure(hours, key) {
        return (hours.closures || []).some(function (item) { return item.date === key; });
    }

    function addDays(key, count, timeZone) {
        var next = new Date(key + "T12:00:00Z");
        next = new Date(next.getTime() + count * 86400000);
        return parts(next, timeZone).key;
    }

    function nextOpening(hours, timeZone, todayKey, nowMinutes) {
        for (var offset = 0; offset < 14; offset++) {
            var key = addDays(todayKey, offset, timeZone);
            if (isClosure(hours, key)) continue;
            var weekday = parts(new Date(key + "T16:00:00Z"), timeZone).weekday;
            var openSpan = span(hours, dayKey(weekday));
            if (!openSpan) continue;
            if (offset === 0 && nowMinutes >= openSpan.open) continue;
            var time = clock(openSpan.open, false);
            if (offset === 0) return time;
            return SHORT[dayKey(weekday)] + " " + time;
        }
        return null;
    }

    function notice(hours, todayKey, timeZone) {
        var upcoming = (hours.closures || []).filter(function (item) {
            return item.date >= todayKey;
        }).sort(function (a, b) { return a.date < b.date ? -1 : 1; })[0];
        if (!upcoming) return null;
        var when = new Intl.DateTimeFormat("en-US", {
            timeZone: timeZone,
            weekday: "short",
            month: "short",
            day: "numeric"
        }).format(new Date(upcoming.date + "T16:00:00Z"));
        var name = String(upcoming.name || "").trim();
        return name ? "Closed " + when + " for " + name : "Closed " + when;
    }

    function status(hours, date) {
        var timeZone = hours.timezone || "America/New_York";
        var now = parts(date || new Date(), timeZone);
        var key = dayKey(now.weekday);
        var closedToday = isClosure(hours, now.key) || !span(hours, key);
        var today = span(hours, key);
        var isOpen = !closedToday && !!today && now.minutes >= today.open && now.minutes < today.close;
        var badge = "Closed";
        if (isOpen) badge = "Open now · closes " + clock(today.close, false);
        else {
            var next = nextOpening(hours, timeZone, now.key, now.minutes);
            if (next) badge = "Closed · opens " + next;
        }
        return { isOpen: isOpen, badge: badge, closureNotice: notice(hours, now.key, timeZone) };
    }

    root.CrystalShopHours = { status: status };
})(typeof globalThis !== "undefined" ? globalThis : this);
