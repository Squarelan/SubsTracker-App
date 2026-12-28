import Foundation

public enum FormCommitState: Equatable, Sendable {
    case clean
    case dirty
    case submitting
    case committed
    case committedWithWarning(String)
    case failed(String)
    case unknown(String)
}
