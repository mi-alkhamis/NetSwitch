import XCTest
import ServiceManagement
@testable import NetSwitchCore

@available(macOS 13, *)
final class LoginItemControllerTests: XCTestCase {
    @MainActor
    func testOpeningAndRefreshingNeverChangeLoginItems() async {
        var status = SMAppService.Status.notRegistered
        let controller = LoginItemController(readStatus: { status },
                                             register: { XCTFail("Unexpected registration") },
                                             unregister: { XCTFail("Unexpected removal") })
        XCTAssertEqual(controller.status, .notRegistered)
        for externalChange in [SMAppService.Status.enabled, .requiresApproval, .notRegistered, .notFound] {
            status = externalChange
            controller.refresh()
            XCTAssertEqual(controller.status, externalChange)
        }
        controller.setEnabled(true)
        XCTAssertEqual(controller.status, .notFound)
    }

    @MainActor
    func testEnableAndDisableAreIdempotent() async {
        var status = SMAppService.Status.notRegistered
        var adds = 0
        var removals = 0
        let controller = LoginItemController(readStatus: { status }, register: {
            adds += 1
            status = .enabled
        }, unregister: {
            removals += 1
            status = .notRegistered
        })
        controller.setEnabled(true)
        controller.setEnabled(true)
        XCTAssertEqual(controller.status, .enabled)
        XCTAssertEqual(adds, 1)
        controller.setEnabled(false)
        controller.setEnabled(false)
        XCTAssertEqual(controller.status, .notRegistered)
        XCTAssertEqual(removals, 1)
    }

    @MainActor
    func testPendingApprovalIsNotEnabledAndCanBeRemoved() async {
        var status = SMAppService.Status.notRegistered
        let controller = LoginItemController(readStatus: { status }, register: {
            XCTAssertEqual(status, .notRegistered)
            status = .requiresApproval
        }, unregister: { status = .notRegistered })
        controller.setEnabled(true)
        controller.setEnabled(true)
        XCTAssertEqual(controller.status, .requiresApproval)
        controller.setEnabled(false)
        XCTAssertEqual(controller.status, .notRegistered)
    }

    @MainActor
    func testFailuresReflectActualSystemState() async {
        var status = SMAppService.Status.notRegistered
        let controller = LoginItemController(readStatus: { status },
                                             register: { throw CocoaError(.fileWriteNoPermission) },
                                             unregister: { throw CocoaError(.fileWriteNoPermission) })
        controller.setEnabled(true)
        XCTAssertNotNil(controller.errorMessage)
        XCTAssertEqual(controller.status, .notRegistered)
        status = .enabled
        controller.refresh()
        XCTAssertNil(controller.errorMessage)
        controller.setEnabled(false)
        XCTAssertNotNil(controller.errorMessage)
        XCTAssertEqual(controller.status, .enabled)
    }
}
