import Foundation
import VoteFirst

/// Printed beside every screenshot, so a blank picture can be told from a picture of an empty board.
@MainActor
func reportModel(_ name: String) {
    guard let state = VoteFirst.diagnostics else {
        print("  \(name): not configured")
        return
    }
    print("  \(name): project=\(state.project ?? "nil") loading=\(state.isLoading) " +
          "failure=\(state.failure ?? "none") pending=\(state.pendingWrites)")
}
