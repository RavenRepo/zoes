import Domain
import Foundation
import Wire

/// How automations read, as the desktop's `automations/logic.rs` words them.
enum AutomationText {
    private static let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private static let daysPlural = ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"]

    enum Mark: Hashable {
        case seal
        case status(Status)
    }

    /// "Weekdays at 09:00", "Fridays at 17:00", "Every 2 hours".
    static func when(_ s: Schedule) -> String {
        switch s {
        case .days(let list, let time):
            return "\(daysText(list)) at \(time)"
        case .interval(let m):
            if m > 0 && m % 1440 == 0 { return every(m / 1440, "day") }
            if m > 0 && m % 60 == 0 { return every(m / 60, "hour") }
            return every(m, "minute")
        case .webhook:
            return "On a webhook"
        }
    }

    /// "Weekdays at 09:00 · next 09:00"; just the schedule while paused.
    static func trigger(_ a: Automation, now: Int, timeZone: TimeZone = .current) -> String {
        guard a.enabled, let next = a.nextRunAt, next > 0 else { return when(a.schedule) }
        return "\(when(a.schedule)) · next \(TimeText.when(ms: next, now: now, timeZone: timeZone))"
    }

    static func last(_ r: Run, now: Int) -> String {
        let ended = { (word: String) in "\(word) · \(ago(r.startedAt, now: now))" }
        switch r.status {
        case .waiting: return "Needs you"
        case .running, .pending: return "Running"
        case .succeeded: return ended("Succeeded")
        case .failed: return ended("Failed")
        case .skipped: return ended("Skipped")
        case .cancelled: return ended("Stopped")
        default: return ""
        }
    }

    static func mark(_ r: Run) -> Mark? {
        switch r.status {
        case .waiting: .status(.needsYou)
        case .running, .pending: .status(.working)
        case .succeeded: .seal
        case .failed: .status(.failed)
        default: nil
        }
    }

    static func ago(_ ms: Int, now: Int) -> String {
        let minutes = max(0, (now - ms) / 60_000)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        return days == 1 ? "yesterday" : "\(days)d ago"
    }

    private static func daysText(_ list: [Int]) -> String {
        var sorted: [Int] = []
        for d in list.sorted(by: { ($0 + 6) % 7 < ($1 + 6) % 7 }) where sorted.last != d { sorted.append(d) }
        switch sorted {
        case [1, 2, 3, 4, 5, 6, 0]: return "Every day"
        case [1, 2, 3, 4, 5]: return "Weekdays"
        case [6, 0]: return "Weekends"
        default:
            if sorted.count == 1, days.indices.contains(sorted[0]) { return daysPlural[sorted[0]] }
            return sorted.filter(days.indices.contains).map { days[$0] }.joined(separator: ", ")
        }
    }

    private static func every(_ n: Int, _ unit: String) -> String {
        n == 1 ? "Every \(unit)" : "Every \(n) \(unit)s"
    }
}
