import ActivityKit
import Foundation

struct TaskLiveActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let status: Status
    }

    enum Status: String, Codable, Hashable {
        case running
        case succeeded
        case failed
        case cancelled
    }

    let startedAt: Date
}
