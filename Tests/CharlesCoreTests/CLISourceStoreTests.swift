import XCTest
@testable import CharlesCore

final class CLISourceStoreTests: XCTestCase {
    func testCRUDAndEnabledFilter() throws {
        let store = try Store.inMemory()

        var git = CLISource(label: "git", command: "git log --oneline")
        try store.addCLISource(&git)
        XCTAssertNotNil(git.id)

        var disabled = CLISource(label: "off", command: "echo hi", enabled: false)
        try store.addCLISource(&disabled)

        XCTAssertEqual(try store.cliSources().count, 2)
        XCTAssertEqual(try store.enabledCLISources().map { $0.label }, ["git"])

        // Toggle the first off, the second on.
        try store.setCLISourceEnabled(id: git.id!, enabled: false)
        try store.setCLISourceEnabled(id: disabled.id!, enabled: true)
        XCTAssertEqual(try store.enabledCLISources().map { $0.label }, ["off"])

        // Update command text.
        var edited = git
        edited.command = "git status"
        try store.updateCLISource(edited)
        let reloaded = try store.cliSources().first { $0.id == git.id }
        XCTAssertEqual(reloaded?.command, "git status")

        // Delete.
        try store.deleteCLISource(id: git.id!)
        XCTAssertEqual(try store.cliSources().count, 1)
    }
}
