import XCTest

final class AgentSetupTests: XCTestCase {
    func testConfigurationParsesAndNamesTheServerInsideTheApp() throws {
        let text = try AgentSetup.mcpConfiguration(app: URL(fileURLWithPath: "/Applications/Bob's \"Apps\"/Vedivox.app"))
        let parsed = try JSONDecoder().decode([String: [String: [String: String]]].self, from: Data(text.utf8))
        XCTAssertEqual(parsed, [
            "mcpServers": ["vedivox": ["command": "/Applications/Bob's \"Apps\"/Vedivox.app/Contents/Helpers/vedivox-mcp"]],
        ])
    }
}
