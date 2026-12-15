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

    // "Monday 15 December · 1 h 12 min today"; the listening part only once there is a minute of it.
    static func subline(date: String, listened seconds: Double) -> String {
        guard let time = duration(seconds) else { return date }
        return "\(date) · \(time) today"
    }

    static func duration(_ seconds: Double) -> String? {
        let minutes = Int(seconds / 60)
        guard minutes >= 1 else { return nil }
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }
}
