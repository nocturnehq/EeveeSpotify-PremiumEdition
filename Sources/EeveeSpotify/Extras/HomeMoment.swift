import Foundation

// Time-of-day wording for the Eevee Home greeting. Foundation only, so it is unit-tested on macOS.
struct HomeMoment: Equatable {
    enum Kind: Equatable { case morning, afternoon, evening, night }
    let kind: Kind

    init(hour: Int) {
        switch hour {
        case 5..<12: kind = .morning
        case 12..<17: kind = .afternoon
        case 17..<22: kind = .evening
        default: kind = .night
        }
    }

    var greeting: String {
        switch kind {
        case .morning: return "Good morning"
        case .afternoon: return "Good afternoon"
        case .evening: return "Good evening"
        case .night: return "Good night"
        }
    }

    var symbol: String {
        switch kind {
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .evening: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }

    // "Monday 15 December · 1 h 12 min today · 4-day streak"; each part only once it means something.
    static func subline(date: String, listened seconds: Double, streak: Int = 0) -> String {
        var parts = [date]
        if let time = duration(seconds) { parts.append("\(time) today") }
        if streak >= 3 { parts.append("\(streak)-day streak") }
        return parts.joined(separator: " · ")
    }

    // Days in a row with at least a minute of music, counting back from today (last element).
    // Today not played yet doesn't break the streak until the day is over.
    static func streak(_ lastDays: [Double]) -> Int {
        var days = lastDays
        if let today = days.last, today < 60 { days.removeLast() }
        var count = 0
        for seconds in days.reversed() {
            guard seconds >= 60 else { break }
            count += 1
        }
        return count
    }

    // "Just now", "12 min ago", "3 h ago", "Yesterday", "4 days ago" for Jump back in.
    static func ago(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 120 { return "Just now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if calendar.isDate(date, inSameDayAs: now) { return "\(Int(seconds / 3600)) h ago" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return days <= 1 ? "Yesterday" : "\(days) days ago"
    }

    static func duration(_ seconds: Double) -> String? {
        let minutes = Int(seconds / 60)
        guard minutes >= 1 else { return nil }
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }
}
