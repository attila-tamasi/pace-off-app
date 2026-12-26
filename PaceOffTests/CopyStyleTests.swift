import XCTest

/// Reads the app's sources: no text a runner can see holds an em dash.
/// Comments and preview names may.
final class CopyStyleTests: XCTestCase {

    private static let emDash: Character = "\u{2014}"
    private static let folders = ["PaceOff", "PaceOffShared", "PaceOffWidget",
                                  "PaceOffWatch Watch App", "PaceOffWatchWidget"]

    func testNoEmDashInCopy() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        var scanned = 0
        var found: [String] = []
        for folder in Self.folders {
            let url = root.appendingPathComponent(folder)
            guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files where ["swift", "xcstrings", "plist"].contains(file.pathExtension) {
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                scanned += 1
                for (index, line) in text.components(separatedBy: "\n").enumerated()
                where Self.copy(in: line).contains(Self.emDash) {
                    found.append("\(folder)/\(file.lastPathComponent):\(index + 1)")
                }
            }
        }
        try XCTSkipIf(scanned == 0, "The sources aren't readable from here (a real device).")
        XCTAssertEqual(found, [], "Em dash in text a runner can see")
    }

    func testCommentsAndPreviewNamesDoNotCount() {
        XCTAssertEqual(Self.copy(in: "    /// A \u{2014} b"), "")
        XCTAssertEqual(Self.copy(in: "#Preview(\"A \u{2014} b\") {"), "")
        XCTAssertEqual(Self.copy(in: "case easy // A \u{2014} b"), "case easy ")
        XCTAssertTrue(Self.copy(in: "Text(\"A \u{2014} b\")").contains(Self.emDash))
    }

    func testASavedPlansNotesLoseTheirEmDash() {
        let workout = Workout(kind: .long, distanceMeters: 12_000,
                              paceMinSecPerKm: 325, paceMaxSecPerKm: 345,
                              notes: "Conversational pace \u{2014} building endurance, not chasing speed.")
        XCTAssertEqual(workout.notes(in: .metric), "Conversational pace: building endurance, not chasing speed.")
    }

    /// The line without its comment; empty for a comment or a preview's name.
    private static func copy(in line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("//") || trimmed.hasPrefix("#Preview") { return "" }
        guard let comment = line.range(of: " // ") else { return line }
        return String(line[..<comment.lowerBound]) + " "
    }
}
