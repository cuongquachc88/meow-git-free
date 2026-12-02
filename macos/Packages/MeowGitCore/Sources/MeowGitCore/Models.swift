import Foundation

public struct RepoInfo: Hashable, Codable, Sendable {
    public let path: String
    public let name: String
    public let headBranch: String?
    public let isBare: Bool
    public let state: String


    public init(path: String, name: String, headBranch: String? = nil, isBare: Bool, state: String) {
        self.path = path
        self.name = name
        self.headBranch = headBranch
        self.isBare = isBare
        self.state = state
    }
}

public struct CommitInfo: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var shortId: String { String(id.prefix(8)) }
    public var message: String
    public var summary: String
    public var authorName: String
    public var authorEmail: String
    public var authorTime: Date
    public var committerName: String
    public var committerEmail: String
    public var committerTime: Date
    public var parentIds: [String]


    public init(id: String, message: String, summary: String, authorName: String, authorEmail: String, authorTime: Date, committerName: String, committerEmail: String, committerTime: Date, parentIds: [String]) {
        self.id = id
        self.message = message
        self.summary = summary
        self.authorName = authorName
        self.authorEmail = authorEmail
        self.authorTime = authorTime
        self.committerName = committerName
        self.committerEmail = committerEmail
        self.committerTime = committerTime
        self.parentIds = parentIds
    }
}

public struct BranchInfo: Hashable, Codable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case local, remote }
    public var name: String
    public var isHead: Bool
    public var kind: Kind
    public var upstream: String?
    public var tipId: String?
    public var ahead: Int?
    public var behind: Int?
    public var id: String { "\(kind.rawValue):\(name)" }


    public init(name: String, isHead: Bool, kind: Kind, upstream: String? = nil, tipId: String? = nil, ahead: Int? = nil, behind: Int? = nil) {
        self.name = name
        self.isHead = isHead
        self.kind = kind
        self.upstream = upstream
        self.tipId = tipId
        self.ahead = ahead
        self.behind = behind
    }
}

public enum ChangeKind: String, Codable, Sendable {
    case added, modified, deleted, renamed, copied, untracked, conflicted, typeChanged
}

/// One path in `git status`, with the index (staged) and work-tree (unstaged) side kept apart.
public struct FileStatus: Hashable, Codable, Sendable, Identifiable {
    public var path: String
    public var originalPath: String?
    public var staged: ChangeKind?
    public var unstaged: ChangeKind?
    public var id: String { path }


    public init(path: String, originalPath: String? = nil, staged: ChangeKind? = nil, unstaged: ChangeKind? = nil) {
        self.path = path
        self.originalPath = originalPath
        self.staged = staged
        self.unstaged = unstaged
    }
}

public struct DiffLine: Hashable, Codable, Sendable {
    public enum Origin: String, Codable, Sendable { case context = " ", addition = "+", deletion = "-" }
    public var origin: Origin
    public var content: String
    public var oldLineno: Int?
    public var newLineno: Int?


    public init(origin: Origin, content: String, oldLineno: Int? = nil, newLineno: Int? = nil) {
        self.origin = origin
        self.content = content
        self.oldLineno = oldLineno
        self.newLineno = newLineno
    }
}

public struct DiffHunk: Hashable, Codable, Sendable {
    public var header: String
    public var lines: [DiffLine]


    public init(header: String, lines: [DiffLine]) {
        self.header = header
        self.lines = lines
    }
}

public struct FileDiff: Hashable, Codable, Sendable, Identifiable {
    public var oldPath: String?
    public var newPath: String?
    public var hunks: [DiffHunk]
    public var isBinary: Bool
    public var id: String { newPath ?? oldPath ?? UUID().uuidString }


    public init(oldPath: String? = nil, newPath: String? = nil, hunks: [DiffHunk], isBinary: Bool) {
        self.oldPath = oldPath
        self.newPath = newPath
        self.hunks = hunks
        self.isBinary = isBinary
    }
}

public struct RemoteInfo: Hashable, Codable, Sendable, Identifiable {
    public var name: String
    public var url: String
    public var pushUrl: String?
    public var id: String { name }


    public init(name: String, url: String, pushUrl: String? = nil) {
        self.name = name
        self.url = url
        self.pushUrl = pushUrl
    }
}

public struct TagInfo: Hashable, Codable, Sendable, Identifiable {
    public var name: String
    public var targetId: String
    public var message: String?
    public var id: String { name }


    public init(name: String, targetId: String, message: String? = nil) {
        self.name = name
        self.targetId = targetId
        self.message = message
    }
}

public struct StashEntry: Hashable, Codable, Sendable, Identifiable {
    public var index: Int
    public var message: String
    public var id: String { "stash@{\(index)}" }


    public init(index: Int, message: String) {
        self.index = index
        self.message = message
    }
}
