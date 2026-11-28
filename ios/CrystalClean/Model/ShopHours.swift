import Foundation

struct ShopHours: Codable, Equatable {
    var timezone: String
    var weekly: [ShopDayHours]
    var closures: [ShopClosure]

    init(timezone: String, weekly: [ShopDayHours], closures: [ShopClosure] = []) {
        self.timezone = timezone
        self.weekly = weekly
        self.closures = closures
    }
}

struct ShopDayHours: Codable, Equatable {
    var day: String
    var open: String?
    var close: String?
    var closed: Bool?
}

struct ShopClosure: Codable, Equatable {
    var date: String
    var name: String
}

struct ShopHoursLine: Equatable, Identifiable {
    var id: String { name }
    var name: String
    var hours: String
}

struct ShopHoursSnapshot: Equatable {
    var isOpen: Bool
    var badge: String
    var closureNotice: String?
    var lines: [ShopHoursLine]
}

enum ShopHoursLogic {
    private static let dayKeys = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    private static let displayOrder = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    private static let fullNames = [
        "mon": "Monday", "tue": "Tuesday", "wed": "Wednesday", "thu": "Thursday",
        "fri": "Friday", "sat": "Saturday", "sun": "Sunday",
    ]
    private static let shortNames = [
        "mon": "Mon", "tue": "Tue", "wed": "Wed", "thu": "Thu",
        "fri": "Fri", "sat": "Sat", "sun": "Sun",
    ]

    static func snapshot(_ hours: ShopHours, at instant: Date) -> ShopHoursSnapshot {
        let timeZone = TimeZone(identifier: hours.timezone) ?? TimeZone(identifier: "America/New_York")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let weekday = calendar.component(.weekday, from: instant)
        let minutes = calendar.component(.hour, from: instant) * 60 + calendar.component(.minute, from: instant)
        let todayKey = dateKey(instant, calendar: calendar)
        let closedToday = isClosedDay(key: todayKey, weekday: weekday, hours: hours)
        let span = daySpan(weekday: weekday, hours: hours)
        let isOpen = !closedToday && span.map { minutes >= $0.open && minutes < $0.close } ?? false
        let badge: String
        if isOpen, let span = span {
            badge = "Open now · closes \(clockLabel(span.close))"
        } else if let next = nextOpening(after: instant, minutes: minutes, calendar: calendar, hours: hours) {
            badge = "Closed · opens \(next)"
        } else {
            badge = "Closed"
        }
        return ShopHoursSnapshot(
            isOpen: isOpen,
            badge: badge,
            closureNotice: upcomingClosureNotice(onOrAfter: todayKey, timeZone: timeZone, hours: hours),
            lines: weeklyLines(hours)
        )
    }

    private static func weeklyLines(_ hours: ShopHours) -> [ShopHoursLine] {
        displayOrder.map { key in
            let name = fullNames[key] ?? key
            guard let entry = entry(for: key, hours: hours), entry.closed != true,
                  let open = minutes(entry.open), let close = minutes(entry.close) else {
                return ShopHoursLine(name: name, hours: "Closed")
            }
            return ShopHoursLine(name: name, hours: "\(clockLabel(open)) – \(clockLabel(close, forceMinutes: true))")
        }
    }

    private static func upcomingClosureNotice(onOrAfter todayKey: String, timeZone: TimeZone, hours: ShopHours) -> String? {
        guard let closure = hours.closures
            .filter({ $0.date >= todayKey })
            .sorted(by: { $0.date < $1.date })
            .first,
              let date = date(from: closure.date, timeZone: timeZone) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "E, MMM d"
        let when = formatter.string(from: date)
        let name = closure.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Closed \(when)" }
        return "Closed \(when) for \(name)"
    }

    private static func nextOpening(after instant: Date, minutes now: Int, calendar: Calendar, hours: ShopHours) -> String? {
        let start = calendar.startOfDay(for: instant)
        for offset in 0..<14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            let key = dateKey(day, calendar: calendar)
            if isClosure(key, hours: hours) { continue }
            guard let span = daySpan(weekday: weekday, hours: hours) else { continue }
            if offset == 0 && now >= span.open { continue }
            let time = clockLabel(span.open)
            if offset == 0 { return time }
            let dayKey = dayKeys[weekday - 1]
            return "\(shortNames[dayKey] ?? dayKey) \(time)"
        }
        return nil
    }

    private static func isClosedDay(key: String, weekday: Int, hours: ShopHours) -> Bool {
        isClosure(key, hours: hours) || daySpan(weekday: weekday, hours: hours) == nil
    }

    private static func isClosure(_ key: String, hours: ShopHours) -> Bool {
        hours.closures.contains { $0.date == key }
    }

    private struct Span {
        var open: Int
        var close: Int
    }

    private static func daySpan(weekday: Int, hours: ShopHours) -> Span? {
        guard weekday >= 1, weekday <= 7 else { return nil }
        return daySpan(key: dayKeys[weekday - 1], hours: hours)
    }

    private static func daySpan(key: String, hours: ShopHours) -> Span? {
        guard let entry = entry(for: key, hours: hours), entry.closed != true,
              let open = minutes(entry.open), let close = minutes(entry.close), open < close else { return nil }
        return Span(open: open, close: close)
    }

    private static func entry(for key: String, hours: ShopHours) -> ShopDayHours? {
        hours.weekly.first { $0.day.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }
    }

    private static func minutes(_ value: String?) -> Int? {
        guard let value else { return nil }
        let parts = value.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    private static func clockLabel(_ minutes: Int, forceMinutes: Bool = false) -> String {
        let hour24 = minutes / 60
        let minute = minutes % 60
        let period = hour24 >= 12 ? "PM" : "AM"
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        if minute == 0 && !forceMinutes { return "\(hour12) \(period)" }
        return String(format: "%d:%02d %@", hour12, minute, period)
    }

    private static func dateKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func date(from key: String, timeZone: TimeZone) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: key)
    }
}
