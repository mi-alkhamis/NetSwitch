import XCTest
@testable import NetSwitchCore

final class ProfileStorageRecoveryTests: XCTestCase {
    private func temporaryFile() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("profiles.json")
    }

    func testRecoveryPreservesExactBytesAndNewProfilesSurviveRelaunch() throws {
        let file = try temporaryFile()
        let corrupt = Data([0x7b, 0x00, 0xff, 0x0a])
        try corrupt.write(to: file)
        let (store, backup) = try ProfileStore.openRecovering(fileURL: file)
        let original = try XCTUnwrap(backup)
        XCTAssertEqual(try Data(contentsOf: original), corrupt)
        XCTAssertTrue(store.profiles.isEmpty)
        let profile = Profile(name: "New")
        try store.add(profile)
        let reopened = try ProfileStore.openRecovering(fileURL: file)
        XCTAssertNil(reopened.backup)
        XCTAssertEqual(reopened.store.profiles, [profile])
        XCTAssertEqual(try Data(contentsOf: original), corrupt)
    }

    func testBackupFailureLeavesBothFilesIntact() throws {
        let file = try temporaryFile()
        let backup = file.appendingPathExtension("backup")
        try Data("broken".utf8).write(to: file)
        try Data("previous".utf8).write(to: backup)
        XCTAssertThrowsError(try ProfileStore.openRecovering(fileURL: file, backupURL: backup))
        XCTAssertEqual(try Data(contentsOf: file), Data("broken".utf8))
        XCTAssertEqual(try Data(contentsOf: backup), Data("previous".utf8))
    }

    func testReadFailureDoesNotMoveDirectoryOrPersistTemporaryEdits() throws {
        let file = try temporaryFile()
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertThrowsError(try ProfileStore.openRecovering(fileURL: file))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        let temporary = ProfileStore.inMemory()
        try temporary.add(Profile(name: "Temporary"))
        XCTAssertFalse(temporary.isPersistent)
        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(try ProfileStore.openRecovering(fileURL: file).store.profiles.isEmpty)
    }

    func testFailedMutationsPreserveProfilesAndOrderOnRelaunch() throws {
        let file = try temporaryFile()
        let store = try ProfileStore(fileURL: file)
        let profiles = [Profile(name: "First"), Profile(name: "Second")]
        for profile in profiles { try store.add(profile) }
        let original = file.appendingPathExtension("original")
        try FileManager.default.moveItem(at: file, to: original)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        var draft = profiles[0]
        draft.name = "Draft"
        XCTAssertThrowsError(try store.update(draft))
        XCTAssertThrowsError(try store.delete(id: profiles[0].id))
        XCTAssertThrowsError(try store.add(Profile(name: "Another")))
        XCTAssertEqual(store.profiles, profiles)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: original, to: file)
        XCTAssertEqual(try ProfileStore(fileURL: file).profiles, profiles)
    }
}
