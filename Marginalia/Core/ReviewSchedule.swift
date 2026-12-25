import Foundation

/// Decides when a saved passage should come back. Intervals widen each time it still feels
/// familiar and reset when the reader asks to see it sooner.
enum ReviewSchedule {
    enum Response: String, CaseIterable, Sendable { case soon, later }

    static let intervals = [1, 4, 10, 24, 60, 150]

    static func next(after response: Response, stage: Int, now: Date, calendar: Calendar = .current) -> (stage: Int, due: Date) {
        let newStage = response == .soon ? 0 : min(stage + 1, intervals.count - 1)
        let due = calendar.date(byAdding: .day, value: intervals[newStage], to: calendar.startOfDay(for: now)) ?? now
        return (newStage, due)
    }

    /// First review is due the day after the passage was saved.
    static func initialDue(created: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: created)) ?? created
    }
}
