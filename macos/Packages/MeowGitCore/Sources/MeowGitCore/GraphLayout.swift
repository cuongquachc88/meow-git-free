import Foundation

public struct GraphRow: Sendable, Identifiable {
    public struct ParentLane: Sendable { public let lane: Int; public let parentId: String }
    public let commit: CommitInfo
    public let lane: Int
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
            let lane = pending.firstIndex(where: { $0 == commit.id }) ?? firstFree()
            ensure(lane)
            pending[lane] = nil

            var parents: [GraphRow.ParentLane] = []
            for (i, pid) in commit.parentIds.enumerated() {
                let pLane = i == 0 ? lane : firstFree()
                ensure(pLane)
                pending[pLane] = pid
                parents.append(.init(lane: pLane, parentId: pid))
            }
            return GraphRow(commit: commit, lane: lane, parentLanes: parents)
        }
    }

    public static func laneCount(_ rows: [GraphRow]) -> Int {
        let maxLane = rows.flatMap { [$0.lane] + $0.parentLanes.map(\.lane) }.max() ?? 0
        return maxLane + 1
    }
}
