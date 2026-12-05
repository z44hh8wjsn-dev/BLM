import XCTest

final class AgentSettingsTests: XCTestCase {
    func testFewerThanThreeModelsBlocksAgentMode() {
        XCTAssertNotNil(AgentSettings.requirement(installedCount: 2, hasLeader: true))
    }

    func testThreeModelsWithoutLeaderStillBlocks() {
        XCTAssertNotNil(AgentSettings.requirement(installedCount: 3, hasLeader: false))
    }

    func testThreeModelsWithLeaderIsReady() {
        XCTAssertNil(AgentSettings.requirement(installedCount: 3, hasLeader: true))
    }
}
