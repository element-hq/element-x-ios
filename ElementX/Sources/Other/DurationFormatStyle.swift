//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Formats durations in the biggest unit that divides them exactly, e.g. "2 weeks", "8 hours" or "90 minutes".
struct DurationFormatStyle: FormatStyle {
    /// A unit a duration can be formatted in.
    enum Unit: CaseIterable, Codable, Hashable {
        // Ordered from the biggest to the smallest, which the formatting relies on.
        case year, week, day, hour, minute
    }
    
    /// The units to choose from. When none of them divides the duration exactly, it's rounded up in the smallest one.
    var units: [Unit] = Unit.allCases
    var locale: Locale = .autoupdatingCurrent
    
    /// Durations can come from the server unvalidated, so keep them within 1 second and 1000 years before converting to `Int`.
    private static let maximumDuration: Duration = .seconds(1000 * 365 * 24 * 60 * 60)
    
    /// A Gregorian calendar in GMT, which has no DST, so every day is exactly 24 hours.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    
    private static let start = Date(timeIntervalSinceReferenceDate: 0)
    
    func format(_ duration: Duration) -> String {
        let seconds = Self.wholeSeconds(duration)
        let units = Unit.allCases.filter(units.contains)
        
        let unit = units.first { seconds >= $0.seconds && seconds.isMultiple(of: $0.seconds) } ?? units.last ?? .minute
        // Rounding up is a no-op when the unit divides the duration exactly.
        let count = (seconds + unit.seconds - 1) / unit.seconds
        
        // Format a range exactly `count` units long, allowing only that unit so that e.g. 14 days never becomes "2 weeks".
        // The range is only a way to pass the count: Date.ComponentsFormatStyle has no API that takes one directly.
        let end: Date
        if unit == .year {
            // Years vary in length, so let the calendar add them.
            guard let date = Self.calendar.date(byAdding: .year, value: count, to: Self.start) else { return "" }
            end = date
        } else {
            // Weeks and smaller have a fixed length in GMT.
            end = Self.start.addingTimeInterval(TimeInterval(count * unit.seconds))
        }
        
        let style = Date.ComponentsFormatStyle(style: .wide, locale: locale, calendar: Self.calendar, fields: [unit.field])
        return style.format(Self.start..<end)
    }
    
    func locale(_ locale: Locale) -> Self {
        var copy = self
        copy.locale = locale
        return copy
    }
    
    // MARK: - Private
    
    private static func wholeSeconds(_ duration: Duration) -> Int {
        let (seconds, attoseconds) = min(max(duration, .seconds(1)), maximumDuration).components
        return Int(seconds) + (attoseconds > 0 ? 1 : 0)
    }
}

extension FormatStyle where Self == DurationFormatStyle {
    /// Formats a duration in the biggest unit that divides it exactly.
    static var duration: Self {
        .init()
    }
    
    /// Formats a duration in the biggest of the given units that divides it exactly,
    /// rounding up in the smallest one when none of them does.
    static func duration(units: [DurationFormatStyle.Unit]) -> Self {
        .init(units: units)
    }
}

private extension DurationFormatStyle.Unit {
    var seconds: Int {
        switch self {
        case .year: 365 * 24 * 60 * 60
        case .week: 7 * 24 * 60 * 60
        case .day: 24 * 60 * 60
        case .hour: 60 * 60
        case .minute: 60
        }
    }
    
    var field: Date.ComponentsFormatStyle.Field {
        switch self {
        case .year: .year
        case .week: .week
        case .day: .day
        case .hour: .hour
        case .minute: .minute
        }
    }
}
