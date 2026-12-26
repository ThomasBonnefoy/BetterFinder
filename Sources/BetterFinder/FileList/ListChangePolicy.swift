import BetterFinderCore
import Foundation

/// Decides, for the details list and the icons alike, when the files slide to
/// their new places and when the page is simply drawn again.
@MainActor
struct ListChangePolicy {
    /// True while the list still shows the folder one just left.
    private(set) var isHoldingPage = false

    /// Ends the wait for a folder that is slow to read.
    private let timer = HoldTimer()
    /// The first content of a folder just opened does not slide in.
    private var awaitsContent = true
    private var showedSearch = false

    /// Whether to leave the list as it is for now: another folder was opened
    /// and is being read, which most often takes a few milliseconds. Calls
    /// `giveUp` if it takes longer.
    mutating func holdsPage(
        for state: FileTableView.State,
        folderChanged: Bool,
        isEmpty: Bool,
        giveUp: @escaping @MainActor () -> Void
    ) -> Bool {
        guard folderChanged, state.isLoading, state.keepsPageWhileLoading, !isEmpty, !timer.isOver else {
            timer.stop()
            isHoldingPage = false
            return false
        }
        isHoldingPage = true
        timer.start(giveUp)
        return true
    }

    /// Whether the items of `state` slide into place.
    mutating func slides(to state: FileTableView.State, folderChanged: Bool, handledRename: Int?) -> Bool {
        defer {
            awaitsContent = state.isLoading
            showedSearch = state.isSearching
        }
        // A new folder is named at once: its row must not be on the move.
        let startsRename = state.renameRequest.map { $0.id != handledRename } ?? false
        return !folderChanged && !awaitsContent && !state.isLoading
            && !state.isSearching && !showedSearch
            && !startsRename && !Motion.isReduced
    }
}

/// Runs once, `Motion.heldPage` after its start.
@MainActor
private final class HoldTimer {
    private var task: Task<Void, Never>?
    /// True when the time is up, until the next stop.
    private(set) var isOver = false

    func start(_ action: @escaping @MainActor () -> Void) {
        guard task == nil else { return }
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Motion.heldPage))
            guard !Task.isCancelled, let self else { return }
            self.isOver = true
            action()
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isOver = false
    }
}
