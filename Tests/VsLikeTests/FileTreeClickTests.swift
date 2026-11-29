import Foundation
import Testing
@testable import VsLike

@Suite("Solution explorer clicks")
struct FileTreeClickTests {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func secondClickOnTheSameNodeWithinTheIntervalIsADoubleClick() {
        let previous = FileTreeClick(nodeID: "a", time: start)
        #expect(previous.isRepeated(by: FileTreeClick(nodeID: "a", time: start.addingTimeInterval(0.2)), interval: 0.5))
    }

    @Test func laterClickOrOtherNodeIsANewClick() {
        let previous = FileTreeClick(nodeID: "a", time: start)
        #expect(!previous.isRepeated(by: FileTreeClick(nodeID: "a", time: start.addingTimeInterval(0.8)), interval: 0.5))
        #expect(!previous.isRepeated(by: FileTreeClick(nodeID: "b", time: start.addingTimeInterval(0.1)), interval: 0.5))
    }
}
