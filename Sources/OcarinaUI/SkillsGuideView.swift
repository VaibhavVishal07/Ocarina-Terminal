import SwiftUI

/// What a skill is and how to use one, inside the skills browser.
struct SkillsGuideView: View {
    @Environment(\.theme) private var theme
    /// The agent in front of you, whose way of naming a skill is shown.
    let home: SkillHome?
    /// Searches the catalogue, which takes you back to the browser.
    let search: (String) -> Void

    struct Example: Identifiable {
        let skill: String
        let ask: String
        let result: String
        var id: String { skill }
    }

    /// Names out of the bundled catalogue; a test holds them to it.
    static let examples = [
        Example(
            skill: "pdf",
            ask: "“Pull the tables out of invoice.pdf into a spreadsheet.”",
            result: "The agent follows a tested way to read the file instead of working one out."
        ),
        Example(
            skill: "frontend-design",
            ask: "“Redesign the pricing page.”",
            result: "It settles on a visual direction before it writes any code."
        ),
        Example(
            skill: "systematic-debugging",
            ask: "“The login test fails about half the time.”",
            result: "It finds the cause before it proposes a fix."
        ),
    ]

    private var naming: String {
        switch home?.agent {
        case "Claude Code": "To choose one yourself, type / and its name, like /pdf."
        case "Codex": "To choose one yourself, type $ and its name, like $pdf."
        case .some: "To choose one yourself, name it: “use the pdf skill”."
        case nil: "To choose one yourself, name it: “use the pdf skill”. In Claude Code you can also type /pdf."
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                section(
                    "What a skill is",
                    "A folder of written instructions for one kind of job, such as reading PDFs or reviewing code. Your agent sees each skill’s name and description, and opens the full instructions only when a job matches."
                )
                section(
                    "Find and add one",
                    "Describe the job in the search field and press Add. If no agent is running, the skill waits and installs when one starts. An agent that is already open picks it up the next time it starts."
                )
                section(
                    "Use it in a chat",
                    "Ask for the work as you normally would, and the agent uses the skill when it fits. \(naming)"
                )
                section(
                    "When it’s worth adding",
                    "Add one for work you repeat, or work with a right way to do it. Skip it for a quick question. Skills are instructions your agent will follow, so check who wrote one first."
                )

                VStack(alignment: .leading, spacing: 10) {
                    heading("Examples")
                    ForEach(Self.examples) { example in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(example.ask).foregroundStyle(theme.chrome.textPrimary.color)
                                Text("With \(example.skill): \(example.result)")
                                    .foregroundStyle(theme.chrome.textSecondary.color)
                            }
                            .font(theme.uiFont(12))
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button("Find It") { search(example.skill) }
                                .controlSize(.small)
                                .accessibilityLabel("Find \(example.skill)")
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .frame(maxHeight: .infinity)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(theme.uiFont(13, weight: .semibold))
            .foregroundStyle(theme.chrome.textPrimary.color)
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            heading(title)
            Text(text)
                .font(theme.uiFont(12))
                .foregroundStyle(theme.chrome.textSecondary.color)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
