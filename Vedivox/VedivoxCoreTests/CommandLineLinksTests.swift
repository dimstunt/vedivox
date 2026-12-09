import XCTest

/// What the app relinks in `~/.local/bin` at launch, and what it must leave alone.
final class CommandLineLinksTests: XCTestCase {
    private var bin: URL!
    private let helpers = URL(fileURLWithPath: "/Applications/Vedivox.app/Contents/Helpers")
    private let fm = FileManager.default

    override func setUpWithError() throws {
        bin = fm.temporaryDirectory.appendingPathComponent("CommandLineLinksTests-\(UUID().uuidString)")
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: bin)
    }

    private func write(_ name: String, _ text: String) throws {
        try Data(text.utf8).write(to: bin.appendingPathComponent(name))
    }

    private func link(_ name: String, to destination: String) throws {
        try fm.createSymbolicLink(atPath: bin.appendingPathComponent(name).path, withDestinationPath: destination)
    }

    private func destination(_ name: String) -> String? {
        try? fm.destinationOfSymbolicLink(atPath: bin.appendingPathComponent(name).path)
    }

    func testOldCopiesAndLinksIntoAnotherAppAreRelinked() throws {
        try write("vedivox", "binary … vedivox://meeting/ …")
        try link("vedivox-mcp", to: "/Users/someone/Applications/Vedivox.app/Contents/Helpers/vedivox-mcp")
        try write("vox", "binary … vox://meeting/ …") // rename:keep

        let relinked = CommandLineLinks.repair(binDirectory: bin, helpers: helpers)

        XCTAssertEqual(Set(relinked), ["vedivox", "vedivox-mcp", "vox"]) // rename:keep
        XCTAssertEqual(destination("vedivox"), helpers.appendingPathComponent("vedivox").path)
        XCTAssertEqual(destination("vedivox-mcp"), helpers.appendingPathComponent("vedivox-mcp").path)
        XCTAssertEqual(destination("vox"), "vedivox") // rename:keep
    }

    func testOtherProgramsLinksElsewhereAndMissingNamesStay() throws {
        try write("vedivox", "#!/bin/sh\necho someone else's tool\n")
        try link("vedivox-mcp", to: "/Users/someone/src/vedivox/VedivoxMCP/.build/release/vedivox-mcp")
        try link("vox", to: "vedivox") // rename:keep

        XCTAssertEqual(CommandLineLinks.repair(binDirectory: bin, helpers: helpers), [])
        XCTAssertNil(destination("vedivox"))
        XCTAssertEqual(destination("vedivox-mcp"), "/Users/someone/src/vedivox/VedivoxMCP/.build/release/vedivox-mcp")
        XCTAssertFalse(fm.fileExists(atPath: bin.appendingPathComponent("vox-mcp").path)) // rename:keep
    }

    func testCorrectLinksAreKept() throws {
        try link("vedivox", to: helpers.appendingPathComponent("vedivox").path)
        XCTAssertEqual(CommandLineLinks.repair(binDirectory: bin, helpers: helpers), [])
    }
}
