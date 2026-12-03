import XCTest

final class ForkUpdateServiceTests: XCTestCase {
    @MainActor
    func testLaunchAndManualCheckLeaveUpdatesDisabled() async {
        let service = SparkleUpdateService()
        service.automaticallyChecksForUpdates = true
        service.automaticallyDownloadsUpdates = true
        service.start()
        service.checkForUpdates()

        XCTAssertFalse(service.canCheckForUpdates)
        XCTAssertFalse(service.automaticallyChecksForUpdates)
        XCTAssertFalse(service.automaticallyDownloadsUpdates)
        XCTAssertNil(service.pendingUpdateVersion)
        XCTAssertFalse(service.isPendingUpdateReadyToInstall)
    }
}
