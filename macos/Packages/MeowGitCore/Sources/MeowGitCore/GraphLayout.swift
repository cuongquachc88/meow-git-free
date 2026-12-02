import Foundation

public struct GraphRow: Sendable, Identifiable {
    public struct ParentLane: Sendable { public let lane: Int; public let parentId: String }
    public let commit: CommitInfo
    public let lane: Int
    /// A line arrives at this commit's dot from the row above (a child pointed here).
    public let hasIncoming: Bool
    /// Other lanes that also expected this commit; they curve into the dot from above.
    public let mergingLanes: [Int]
    /// Lanes that run straight through this row without touching the commit.
    public let passLanes: [Int]
    public let parentLanes: [ParentLane]
    public var id: String { commit.id }
}

public enum GraphLayout {
    /// Git-style lane assignment for a newest-first commit list.
    public static func build(_ commits: [CommitInfo]) -> [GraphRow] {
        var pending: [String?] = []
        func ensure(_ lane: Int) { while pending.count <= lane { pending.append(nil) } }
        func firstFree() -> Int { pending.firstIndex(where: { $0 == nil }) ?? pending.count }

        return commits.map { commit in
            let waiting = pending.indices.filter { pending[$0] == commit.id }
            let hasIncoming = !waiting.isEmpty
            let lane = waiting.first ?? firstFree()
            ensure(lane)
            let merging = Array(waiting.dropFirst())
            for l in waiting { pending[l] = nil }

            let pass = pending.indices.filter { pending[$0] != nil }

            var parents: [GraphRow.ParentLane] = []
            for (i, pid) in commit.parentIds.enumerated() {
                // A second child already waiting on this parent: share its lane instead of opening another.
                let existing = pending.firstIndex(where: { $0 == pid })
                let pLane = i == 0 ? (existing ?? lane) : (existing ?? firstFree())
                ensure(pLane)
                pending[pLane] = pid
                parents.append(.init(lane: pLane, parentId: pid))
            }
            return GraphRow(commit: commit, lane: lane, hasIncoming: hasIncoming,
                            mergingLanes: merging, passLanes: pass, parentLanes: parents)
        }
    }

    public static func laneCount(_ rows: [GraphRow]) -> Int {
        let maxLane = rows.flatMap { [$0.lane] + $0.parentLanes.map(\.lane) + $0.passLanes + $0.mergingLanes }.max() ?? 0
        return maxLane + 1
    }
}
