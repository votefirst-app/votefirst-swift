#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// One page at a time with the last request winning, so a late answer for an abandoned query is dropped.
@MainActor
final class FeaturePager: ObservableObject {
    @Published private(set) var items: [Feature] = []
    @Published private(set) var total = 0
    @Published private(set) var isLoading = false
    /// Only while another page is on its way, so a refresh does not also grow a spinner at the foot of the list.
    @Published private(set) var isPaging = false
    @Published private(set) var failure: VoteFirstError?
    @Published private(set) var hasMore = false

    private let client: VoteFirstClient
    private var query = FeatureQuery()
    private var run = 0
    private var task: Task<Void, Never>?

    init(client: VoteFirstClient) {
        self.client = client
    }

    var isEmpty: Bool { items.isEmpty && !isLoading && failure == nil }

    /// Puts away a message about a page that failed while rows were already on screen.
    func clearFailure() { failure = nil }

    /// Waits for the request in flight, so a pull to refresh ends on the rows rather than on the asking.
    func settle() async { await task?.value }

    func reload(_ query: FeatureQuery) {
        self.query = query.page(1)
        task?.cancel()
        run += 1
        let ticket = run
        task = Task { await fetch(ticket: ticket, replacing: true) }
    }

    func loadMore() {
        guard hasMore, !isLoading else { return }
        // Set here rather than inside fetch, which does not run until the next
        // turn: two taps of Show more in the same turn both passed this guard,
        // and with an unchanged ticket both answers were appended. The two
        // sibling pagers already took their own ticket; this one did not.
        isLoading = true
        isPaging = true
        query = query.page(query.page + 1)
        run += 1
        let ticket = run
        task = Task { await fetch(ticket: ticket, replacing: false) }
    }

    func loadMoreIfNeeded(after feature: Feature) {
        guard let last = items.last, last.id == feature.id else { return }
        loadMore()
    }

    /// True when nothing after this row will be drawn, so a list whose tail the reader has hidden still reaches the end.
    func isLastVisible(_ feature: Feature, hidden: (Feature) -> Bool) -> Bool {
        guard let last = items.last(where: { !hidden($0) }) else { return false }
        return last.id == feature.id
    }

    /// An appended page repeats a row when the list shifted between requests, and two rows with one id is what SwiftUI will not draw.
    private func merged(_ arriving: [Feature]) -> [Feature] {
        var seen = Set(items.map(\.id))
        return items + arriving.filter { seen.insert($0.id).inserted }
    }

    private func fetch(ticket: Int, replacing: Bool) async {
        isLoading = true
        isPaging = !replacing
        if replacing { failure = nil }
        do {
            let page = try await client.features(query)
            guard ticket == run else { return }
            items = replacing ? page.items : merged(page.items)
            total = page.meta.total
            hasMore = page.hasMore
            failure = nil
        } catch is CancellationError {
            return
        } catch let error as VoteFirstError {
            guard ticket == run else { return }
            stepBack(replacing)
            failure = error
        } catch {
            guard ticket == run else { return }
            stepBack(replacing)
            failure = VoteFirstError.shown(error) ?? failure
        }
        if ticket == run {
            isLoading = false
            isPaging = false
        }
    }

    /// The page number is raised before the request, so a page that failed was skipped for ever rather than asked for again.
    private func stepBack(_ replacing: Bool) {
        if !replacing { query = query.page(max(query.page - 1, 1)) }
    }
}
#endif
