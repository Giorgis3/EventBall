import Foundation
import SwiftUI
import UIKit
import EventBallCore

/// Builds the export files for a match:
/// - JSON: the complete raw match (re-readable; the backup / Android format)
/// - CSV: one row per tap (including undone/deleted ones), for Python or Excel
enum MatchExport {

    /// Writes both files to a temporary folder and returns their URLs.
    /// For an unreadable match: only the raw stored data (`…-raw.json`), unchanged.
    static func writeFiles(for match: Match) throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("EventBallExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let base = fileBaseName(for: match)
        // A match this version can't read: hand over the stored data exactly as it is.
        guard match.isReadable else {
            let rawURL = folder.appendingPathComponent("\(base)-raw.json")
            try match.logData.write(to: rawURL, options: .atomic)
            return [rawURL]
        }
        let jsonURL = folder.appendingPathComponent("\(base).json")
        let csvURL = folder.appendingPathComponent("\(base)-events.csv")
        try json(for: match).write(to: jsonURL, options: .atomic)
        try Data(csv(for: match).utf8).write(to: csvURL, options: .atomic)
        return [jsonURL, csvURL]
    }

    // MARK: JSON

    /// Wrapper written to the JSON file: match details plus the raw engine log.
    private struct ExportedMatch: Encodable {
        let format = "eventball-match"
        let exportedAt: Date
        let matchDate: String
        let home: String
        let away: String
        let myTeam: String
        let halfLengthMinutes: Int
        /// In `log`, teams are stored as "us" (home, left) and "them" (away, right).
        let teamMapping = ["us": "home", "them": "away"]
        let log: MatchLog
    }

    static func json(for match: Match) throws -> Data {
        let export = ExportedMatch(
            exportedAt: .now,
            matchDate: dayString(match.createdAt),
            home: match.homeName,
            away: match.awayName,
            myTeam: match.myTeamIsHome ? "home" : "away",
            halfLengthMinutes: match.halfLengthMinutes,
            log: match.log
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(isoString(date))
        }
        return try encoder.encode(export)
    }

    // MARK: CSV

    static let csvColumns = [
        "match_id", "event_id", "match_date", "home", "away", "period", "time_s", "match_clock",
        "recorded_at", "type", "team", "team_name", "detail", "active",
        "undone_at", "deleted_at", "edited_at",
        "original_time_s", "original_type", "original_team", "original_detail",
    ]

    static func csv(for match: Match) -> String {
        let log = match.log
        var lines = [csvColumns.joined(separator: ",")]
        for event in log.events {   // all taps, in the order they were recorded
            let row: [String] = [
                event.matchId.uuidString,
                event.id.uuidString,
                dayString(match.createdAt),
                match.homeName,
                match.awayName,
                String(event.period),
                seconds(event.time),
                matchClock(event.time, half: event.period, halfLengthMinutes: match.halfLengthMinutes),
                event.recordedAt.map(isoString) ?? "",
                event.type.rawValue,
                side(event.team),
                event.team.map(match.name(of:)) ?? "",
                event.detail?.rawValue ?? "",
                event.isActive ? "1" : "0",
                event.undoneAt.map(isoString) ?? "",
                event.deletedAt.map(isoString) ?? "",
                event.editedAt.map(isoString) ?? "",
                event.original.map { seconds($0.time) } ?? "",
                event.original?.type.rawValue ?? "",
                event.original.map { side($0.team) } ?? "",
                event.original?.detail?.rawValue ?? "",
            ]
            lines.append(row.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Helpers

    /// "home" / "away" / "" (engine `.us` = home, `.them` = away).
    private static func side(_ team: Team?) -> String {
        switch team {
        case .us: return "home"
        case .them: return "away"
        case nil: return ""
        }
    }

    /// Match clock like the live screen: "23:41", 2nd half from "45:00", stoppage time "45+2".
    static func matchClock(_ time: TimeInterval, half: Int, halfLengthMinutes: Int) -> String {
        let length = TimeInterval(halfLengthMinutes * 60)
        if half <= 2, length > 0, time >= length {
            return "\(halfLengthMinutes * half)+\(Int((time - length) / 60) + 1)"
        }
        return clockText(TimeInterval(max(half - 1, 0)) * length + time)
    }

    private static func seconds(_ value: TimeInterval) -> String {
        String(format: "%.3f", value)
    }

    nonisolated private static func escape(_ field: String) -> String {
        if field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    nonisolated private static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    /// "2026-10-11" in the phone's time zone.
    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// "A.O. Kalamakiou" → "AO_Kalamakiou"
    /// ASCII-only file name part: Greek → Latin, accents removed, spaces → "_". Falls back to "Team".
    private static func safeName(_ name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        let plain = latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
        let kept = plain.unicodeScalars.filter {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == " ")
        }
        let result = String(String.UnicodeScalarView(kept))
            .split(separator: " ")
            .joined(separator: "_")
        return result.isEmpty ? "Team" : result
    }

    static func fileBaseName(for match: Match) -> String {
        "\(safeName(match.homeName))-\(safeName(match.awayName))-\(dayString(match.createdAt))"
    }
}

/// The iPhone share sheet (AirDrop, Save to Files, Mail, WhatsApp, …).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
