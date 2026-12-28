import XCTest

final class AgentSetupTests: XCTestCase {
    func testConfigurationParsesAndNamesTheServerInsideTheApp() throws {
        let text = try AgentSetup.mcpConfiguration(app: URL(fileURLWithPath: "/Applications/Bob's \"Apps\"/Vedivox.app"))
        let parsed = try JSONDecoder().decode([String: [String: [String: String]]].self, from: Data(text.utf8))
        XCTAssertEqual(parsed, [
            "mcpServers": ["vedivox": ["command": "/Applications/Bob's \"Apps\"/Vedivox.app/Contents/Helpers/vedivox-mcp"]],
        ])
    }

    func testPlainPathIsNotQuoted() {
        XCTAssertEqual(AgentSetup.command(app: URL(fileURLWithPath: "/Applications/Vedivox.app")),
                       "/Applications/Vedivox.app/Contents/Helpers/vedivox")
    }

    /// The shell itself says whether a space and a quote break the command.
    func testCommandRunsFromAPathWithASpaceAndAQuote() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Bob's Apps/Vedivox.app")
        let helpers = app.appendingPathComponent("Contents/Helpers")
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        let command = helpers.appendingPathComponent("vedivox")
        try Data("#!/bin/sh\necho \"got $1\"\n".utf8).write(to: command)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: command.path)

        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", AgentSetup.command(app: app) + " list"]
        let output = Pipe()
        shell.standardOutput = output
        try shell.run()
        shell.waitUntilExit()
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "got list\n")
    }
}
