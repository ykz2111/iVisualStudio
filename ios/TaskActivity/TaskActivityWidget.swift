import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TaskActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TaskLiveActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Label("Remote task", systemImage: context.state.status.symbol)
                    .font(.headline)
                Spacer()
                TaskActivityStatus(context: context)
                    .font(.subheadline)
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Remote task", systemImage: context.state.status.symbol)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TaskActivityStatus(context: context)
                }
            } compactLeading: {
                statusIcon(context.state.status)
            } compactTrailing: {
                if context.state.status == .running {
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.caption2)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 42)
                } else {
                    statusIcon(context.state.status)
                }
            } minimal: {
                statusIcon(context.state.status)
            }
        }
    }

    private func statusIcon(_ status: TaskLiveActivityAttributes.Status) -> some View {
        Image(systemName: status.symbol)
            .accessibilityLabel(Text(status.title))
    }
}

private struct TaskActivityStatus: View {
    let context: ActivityViewContext<TaskLiveActivityAttributes>

    var body: some View {
        if context.state.status == .running {
            Text(context.attributes.startedAt, style: .timer)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        } else {
            Text(context.state.status.title)
        }
    }
}

private extension TaskLiveActivityAttributes.Status {
    var title: LocalizedStringKey {
        switch self {
        case .running: "Running"
        case .succeeded: "Completed"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }

    var symbol: String {
        switch self {
        case .running: "terminal"
        case .succeeded: "checkmark.circle"
        case .failed: "exclamationmark.circle"
        case .cancelled: "xmark.circle"
        }
    }
}
