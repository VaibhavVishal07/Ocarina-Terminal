import OcarinaTerminalContext
import SwiftUI

/// What this chat has been asked to do: what is being worked on, then what is
/// finished, newest first.
struct TasksPanelView: View {
    @Environment(\.theme) private var theme
    let tasks: [AgentTask]

    private var working: [AgentTask] { tasks.filter { $0.state == .working } }
    private var finished: [AgentTask] { tasks.filter { $0.state == .finished } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Tasks")
                .font(theme.uiFont(13, weight: .semibold))
                .foregroundStyle(theme.chrome.textPrimary.color)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

            if tasks.isEmpty {
                Text("What you ask this agent to do is listed here.")
                    .font(theme.uiFont(12))
                    .foregroundStyle(theme.chrome.textSecondary.color)
                    .padding(.horizontal, 14)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 18) {
                        group("In progress", working)
                        group("Finished", finished)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func group(_ name: String, _ tasks: [AgentTask]) -> some View {
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(name)
                    .font(theme.uiFont(11, weight: .medium))
                    .foregroundStyle(theme.chrome.textTertiary.color)
                ForEach(tasks) { task in row(task) }
            }
        }
    }

    private func row(_ task: AgentTask) -> some View {
        let isWorking = task.state == .working
        return HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: isWorking ? "circle.dotted" : "checkmark.circle.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isWorking ? theme.chrome.accent.color : theme.chrome.textTertiary.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(theme.uiFont(12.5, weight: isWorking ? .medium : .regular))
                    .foregroundStyle(isWorking ? theme.chrome.textPrimary.color : theme.chrome.textSecondary.color)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ClockTime.stamp(task.askedAt))
                    .font(theme.uiFont(10.5))
                    .foregroundStyle(theme.chrome.textTertiary.color)
            }
        }
        .help(task.prompt)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isWorking ? "In progress" : "Finished")
    }
}
