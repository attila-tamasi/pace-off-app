import XCTest

/// Reads the app's sources: no text a runner can see holds an em dash,
/// or a trademark that isn't ours. Comments and preview names may.
final class CopyStyleTests: XCTestCase {

    private static let emDash: Character = "\u{2014}"
    private static let folders = ["PaceOff", "PaceOffShared", "PaceOffWidget",
                                  "PaceOffWatch Watch App", "PaceOffWatchWidget"]

    func testNoEmDashInCopy() throws {
        let found = try lines { $0.contains(Self.emDash) }
        XCTAssertEqual(found, [], "Em dash in text a runner can see")
    }

    /// VDOT is another company's trademark: a runner reads "Pace Score".
    /// The code's own names (`vdot`, `VDOTCalculator`) may stay.
    func testNoVDOTOrDanielsInCopy() throws {
        let found = try lines(where: Self.namesVDOT)
        XCTAssertEqual(found, [], "VDOT or Daniels in text a runner can see")
    }

    /// Another running app is called Pace Off: this one is Runlark. Only the
    /// code's own names (`PaceOff`, `paceoff.`) keep the old one.
    func testNoOldAppNameInCopy() throws {
        let found = try lines { $0.contains("Pace Off") }
        XCTAssertEqual(found, [], "The app's old name in text a runner can see")
    }

    func testOnlyVDOTInTextCounts() {
        XCTAssertTrue(Self.namesVDOT("LabeledContent(\"VDOT\", value: text)"))
        XCTAssertTrue(Self.namesVDOT("Text(\"Paces by Daniels' method\")"))
        XCTAssertTrue(Self.namesVDOT("Text(\"\\(note). VDOT \\(vdot).\")"))
        XCTAssertFalse(Self.namesVDOT("Text(\"Pace Score \\(plan.vdot)\")"))
        XCTAssertFalse(Self.namesVDOT("let calculator = VDOTCalculator()"))
        XCTAssertFalse(Self.namesVDOT("log.info(\"VDOT moved\")"))
    }

    /// Whether a string literal on the line says VDOT or Daniels. Log lines
    /// aren't copy, and neither is code, in an interpolation or outside.
    private static func namesVDOT(_ line: String) -> Bool {
        if line.contains("log.") { return false }
        let plain = line.replacingOccurrences(of: #"\\\([^()]*\)"#, with: "", options: .regularExpression)
        return plain.range(of: #""[^"]*(VDOT|Daniels)[^"]*""#, options: .regularExpression) != nil
    }

    /// "folder/file:line" of every line of copy that `matches`.
    private func lines(where matches: (String) -> Bool) throws -> [String] {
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
                where matches(Self.copy(in: line)) {
                    found.append("\(folder)/\(file.lastPathComponent):\(index + 1)")
                }
            }
        }
        try XCTSkipIf(scanned == 0, "The sources aren't readable from here (a real device).")
        return found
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
