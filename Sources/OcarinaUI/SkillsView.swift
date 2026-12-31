import SwiftUI

/// The skills browser: a search field, and what the search turned up.
///
/// Empty, it offers a few example searches written the way you would say them.
/// "Installed" is a list with no query, so it is reached from the footer. "How
/// skills work" is the guide, from the header.
struct SkillsView: View {
    @Environment(\.theme) private var theme

    /// Where an install would go, and what to call it. Nil on a plain shell —
    /// which is a state this view is built for rather than one it refuses to
    /// open in.
    let home: SkillHome?
    let shelf: SkillShelf
    /// Starts Claude, for the line that offers to.
    let startClaude: () -> Void
    /// Puts a question in front of the agent in the front tab, for the one
    /// screen the catalogue cannot answer. It types and does not press Return.
    let askAgent: (String) -> Void
    let close: () -> Void

    @State private var skills: [Skill] = SkillCatalog.load()
    @State private var query = ""
    @State private var showingShelf = false
    @State var showingGuide = false
    @State private var hovered: String?
    @FocusState private var isFocused: Bool

    private static let width: CGFloat = 620
    private static let askingHeight: CGFloat = 310
    private static let listHeight: CGFloat = 560
    private static let gutter: CGFloat = 24

    /// The sentences under the field.
    ///
    /// Not pills and not category names. A pill teaches you that this box takes
    /// nouns; these teach you that it takes the sentence you would have said out
    /// loud, which is the whole difference the field is for.
    private static let examples = [
        "make my UI look less generic",
        "review a pull request properly",
        "work with spreadsheets and CSVs",
        "write commit messages I'd actually read",
    ]

    private var asked: String { query.trimmingCharacters(in: .whitespaces) }
    private var isAsking: Bool { asked.isEmpty && !showingShelf && !showingGuide }

    private var matches: [SkillCatalog.Match] {
        if showingShelf {
            let mine = skills.filter { shelf.installed.contains($0.name) }
            let pool = shelf.queued + mine.filter { !shelf.queued.contains($0) }
            return SkillCatalog.search(pool, for: asked)
        }
        return SkillCatalog.search(skills, for: asked)
    }

    var body: some View {
        VStack(spacing: 0) {
            head
            if showingGuide {
                SkillsGuideView(home: home) { name in
                    showingGuide = false
                    query = name
                }
            } else if !isAsking {
                list
            } else {
                Spacer(minLength: 0)
            }
            footer
        }
        .frame(width: Self.width, height: isAsking ? Self.askingHeight : Self.listHeight)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        // Tinted, because there is a terminal full of text behind it.
        .glass(cornerRadius: 18, tint: theme.chrome.panelTop.color.opacity(0.72))
        .onAppear {
            shelf.refresh()
            isFocused = true
        }
        // Typing is always a search of the whole catalogue. Leaving somebody
        // typing into their own shelf of four is the sort of dead end that
        // reads as the field being broken.
        .onChange(of: query) { _, text in
            if !text.isEmpty, showingShelf { showingShelf = false }
        }
    }

    // MARK: - The question

    private var head: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(showingGuide ? "How skills work" : showingShelf ? "Installed skills" : "Skills")
                    .font(theme.uiFont(15, weight: .semibold))
                    .foregroundStyle(theme.chrome.textPrimary.color)
                Spacer(minLength: 12)
                Button(showingGuide ? "Back to Skills" : "How Skills Work") {
                    showingGuide.toggle()
                    showingShelf = false
                }
                .buttonStyle(.link)
                .font(theme.uiFont(11.5))
                .padding(.top, 2)
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(theme.uiFont(11, weight: .semibold))
                        .foregroundStyle(theme.chrome.textTertiary.color)
                        .frame(width: 22, height: 22)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.bottom, 14)

            if !showingGuide { field }

            if isAsking {
                examples
                    .padding(.top, 22)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Self.gutter)
        .padding(.top, 18)
        .padding(.bottom, isAsking || showingGuide ? 0 : 16)
    }

    var field: some View {
        HStack(spacing: 12) {
            TextField(
                "",
                text: $query,
                prompt: Text("Describe what you need help with")
                    .foregroundStyle(theme.chrome.textTertiary.color)
            )
            .textFieldStyle(.plain)
            .font(theme.uiFont(13))
            .foregroundStyle(theme.chrome.textPrimary.color)
            .focused($isFocused)

            if !asked.isEmpty {
                // The tally, not a spinner. It moves on every keystroke, so it
                // is the thing that says the field is live — and it counts
                // rather than fades, because the number itself is the news.
                Text("\(matches.count)")
                    .font(theme.uiFont(12, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(theme.chrome.textTertiary.color)
                    .animation(.easeOut(duration: 0.18), value: matches.count)

                Button {
                    query = ""
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(theme.uiFont(13))
                        .foregroundStyle(theme.chrome.textTertiary.color)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background {
            RoundedRectangle(cornerRadius: 7)
                .fill(theme.chrome.rowHover.color.opacity(0.07))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(
                            isFocused
                                ? theme.chrome.accent.color.opacity(0.5)
                                : theme.chrome.border.color.opacity(0.16),
                            lineWidth: 1
                        )
                }
        }
        .animation(.easeOut(duration: 0.14), value: isFocused)
    }

    var examples: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Try searching for")
                .font(theme.uiFont(11))
                .foregroundStyle(theme.chrome.textTertiary.color)
            ForEach(Self.examples, id: \.self) { line in
                Button {
                    query = line
                    isFocused = true
                } label: {
                    Text(line)
                        .font(theme.uiFont(13))
                        .foregroundStyle(
                            hovered == line
                                ? theme.chrome.textPrimary.color
                                : theme.chrome.textSecondary.color
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hovered = line } else if hovered == line { hovered = nil }
                }
                .animation(.easeOut(duration: 0.1), value: hovered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - The answer

    @ViewBuilder
    private var list: some View {
        let rows = matches
        VStack(spacing: 0) {
            Rectangle().fill(theme.chrome.border.color.opacity(0.11)).frame(height: 1)
            if rows.isEmpty {
                nothing
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { match in
                            row(match)
                            Rectangle()
                                .fill(theme.chrome.border.color.opacity(0.08))
                                .frame(height: 1)
                                .padding(.horizontal, Self.gutter)
                        }
                        // What is on disk is not always what this app put
                        // there. A skill installed by hand, or by another
                        // machine's sync, is in the directory and is read by
                        // the agent, and a list that silently omitted it would
                        // be a list of what Ocarina remembers rather than of
                        // what the agent has.
                        if showingShelf, shelf.installed.count > rows.count {
                            Text("\(shelf.installed.count - rows.count) more in the folder that are not in this catalogue.")
                                .font(theme.uiFont(10.5))
                                .foregroundStyle(theme.chrome.textTertiary.color)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, Self.gutter)
                                .padding(.vertical, 16)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxHeight: .infinity)
    }

    /// One skill, at the width the modal now has.
    ///
    /// A row rather than a card, and the reason is the request: "with details".
    /// The card was 86pt in a two-up grid, which is why `Skill.headline` exists
    /// to cut the description at 48 characters — at full width the whole
    /// sentence fits, including the "use this when" half that a person choosing
    /// wants and the card never had room for.
    func row(_ match: SkillCatalog.Match) -> some View {
        let skill = match.skill
        let isHovered = hovered == skill.id

        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    // In the terminal's own face, because it is a folder name
                    // and the agent will call it exactly this.
                    Text(skill.name)
                        .font(.custom(BundledFonts.mono, fixedSize: 13).weight(.medium))
                        .foregroundStyle(theme.chrome.textPrimary.color)
                    Text(skill.author)
                        .font(theme.uiFont(11.5))
                        .foregroundStyle(theme.chrome.textSecondary.color)
                    chip(skill.category.label)
                    Spacer(minLength: 8)
                    Text(Self.compact(skill.installs))
                        .font(theme.uiFont(10.5))
                        .monospacedDigit()
                        .foregroundStyle(theme.chrome.textTertiary.color.opacity(0.8))
                }
                Text(highlighted(skill.description, hits: match.hits))
                    .font(theme.uiFont(12))
                    .foregroundStyle(theme.chrome.textSecondary.color)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            button(for: skill, isHovered: isHovered)
                .padding(.top, 2)
        }
        .padding(.horizontal, Self.gutter)
        .padding(.vertical, 16)
        .background(theme.chrome.rowHover.color.opacity(isHovered ? 0.05 : 0))
        .contentShape(.rect)
        .onHover { inside in
            if inside { hovered = skill.id } else if hovered == skill.id { hovered = nil }
        }
        .animation(.easeOut(duration: 0.1), value: isHovered)
        .help(skill.repo)
    }

    /// The description with the words that earned the match picked out.
    ///
    /// This is the row showing its working. A search for "UI design" answers
    /// with a skill whose description says *frontend* and *visual*, and without
    /// this the ranking looks like a mistake — with it, the near-word table in
    /// `SkillCatalog.search` is visible on the page and the field teaches you
    /// what it understands.
    ///
    /// Whole words only, matched the same way the search matched them, so the
    /// underline can never land inside another word.
    private func highlighted(_ text: String, hits: Set<String>) -> AttributedString {
        guard !hits.isEmpty else { return AttributedString(text) }
        var out = AttributedString()
        var word = ""
        var gap = ""

        func flush() {
            guard !word.isEmpty else { return }
            var piece = AttributedString(word)
            if hits.contains(word.lowercased()) {
                piece.foregroundColor = theme.chrome.textPrimary.color
                piece.underlineStyle = Text.LineStyle(
                    pattern: .solid, color: theme.chrome.accent.color.opacity(0.55)
                )
            }
            out.append(AttributedString(gap))
            gap = ""
            out.append(piece)
            word = ""
        }

        for character in text {
            if character.isLetter || character.isNumber {
                word.append(character)
            } else {
                flush()
                gap.append(character)
            }
        }
        flush()
        out.append(AttributedString(gap))
        return out
    }

    /// 864,315 as "864K".
    ///
    /// Written out rather than `.formatted(.number.notation(.compactName))`,
    /// which is localised: on an Indian-English machine that renders the same
    /// number as "8.6L" — the lakh — in a column of GitHub install counts that
    /// nobody, anywhere, reads in lakhs. The count is a rough sense of scale
    /// borrowed from one American website, so it is spelled the way that
    /// website spells it, in every region.
    private static func compact(_ count: Int) -> String {
        switch count {
        case 1_000_000...:
            let millions = (Double(count) / 100_000).rounded() / 10
            return millions == millions.rounded()
                ? "\(Int(millions))M"
                : "\(millions)M"
        case 1_000...:
            return "\(count / 1_000)K"
        default:
            return "\(count)"
        }
    }

    private func chip(_ label: String) -> some View {
        Text(label)
            .font(theme.uiFont(10.5))
            .foregroundStyle(theme.chrome.textTertiary.color)
    }

    /// The one screen a single field must get right, because it has no grid to
    /// fall back on.
    ///
    /// It says what it looked for and what came nearest, and then offers the
    /// only thing in the building that can actually answer: the agent one pane
    /// away. That is a button and not a search-as-you-type — it takes seconds
    /// and costs tokens, and no modal should wait on a model to draw its first
    /// row.
    private var nothing: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(showingShelf ? "Nothing installed yet." : "Nothing in the catalogue matches that.")
                .font(theme.uiFont(14, weight: .medium))
                .foregroundStyle(theme.chrome.textPrimary.color)

            if !showingShelf {
                if !nearest.isEmpty {
                    Text("The nearest are \(nearest.joined(separator: " and ")).")
                        .font(theme.uiFont(12))
                        .foregroundStyle(theme.chrome.textTertiary.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Ask the Agent in This Tab") {
                    askAgent("Which skill should I install for this, and why: \(asked)")
                    close()
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, Self.gutter)
        .padding(.top, 30)
    }

    /// The best each single word could do on its own, when the whole phrase
    /// found nothing. Named rather than counted: two names say more about why
    /// the search failed than "3 partial matches" does.
    private var nearest: [String] {
        let singles = asked.split(separator: " ").flatMap { word in
            SkillCatalog.search(skills, for: String(word)).prefix(1)
        }
        var seen: Set<String> = []
        return singles.sorted { $0.score > $1.score }
            .filter { seen.insert($0.skill.name).inserted }
            .prefix(2)
            .map(\.skill.name)
    }

    // MARK: - The floor

    /// Where an install is going, and the way back to your own shelf.
    ///
    /// Installed lives here because it is the one question on this screen with
    /// no query — you come to see what you have, and no phrase can match that.
    /// The sidebar's Skills row already carries the count, so this line is the
    /// second half of a sentence the sidebar started.
    var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(theme.chrome.border.color.opacity(0.11)).frame(height: 1)
            HStack(spacing: 14) {
                if shelf.total > 0 {
                    Button {
                        showingShelf.toggle()
                        showingGuide = false
                        if showingShelf { query = "" } else { isFocused = true }
                    } label: {
                        Text(showingShelf
                             ? "Back to searching"
                             : "Show \(shelf.total) installed")
                            .font(theme.uiFont(10.5, weight: .medium))
                            .foregroundStyle(theme.chrome.textSecondary.color)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }

                if let home {
                    Text("Installing for \(home.agent).")
                        .font(theme.uiFont(10.5))
                        .foregroundStyle(theme.chrome.textTertiary.color)
                    Spacer(minLength: 0)
                } else {
                    // Not a warning and not a disabled state. It is a fact
                    // about what will happen, and the thing it describes is
                    // fine.
                    Text("No agent is running. Skills you add install when one starts.")
                        .font(theme.uiFont(10.5))
                        .foregroundStyle(theme.chrome.textTertiary.color)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Button(action: startClaude) {
                        Text("Start Claude")
                            .font(theme.uiFont(10.5, weight: .semibold))
                            .foregroundStyle(theme.chrome.textSecondary.color)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Self.gutter)
            .padding(.vertical, 13)
            .background(theme.chrome.rowHover.color.opacity(0.045))
        }
    }

    // MARK: - Add, or what has become of Add

    /// Two treatments and not four: an outlined **Add**, which is the one thing
    /// on the row asking to be pressed, and a plain word for everything that
    /// has already happened. A state that is not a call to action should not be
    /// drawn like one.
    @ViewBuilder
    private func button(for skill: Skill, isHovered: Bool) -> some View {
        if shelf.installing == skill {
            ProgressView().controlSize(.small)
        } else if shelf.queued.contains(skill) {
            action("Waiting", asked: false) { shelf.cancel(skill) }
                .help("Waiting for an agent to start. Click to cancel.")
        } else if shelf.has(skill, in: home) {
            // The word becomes the way out under the pointer, rather than a
            // second control appearing beside the first.
            action(isHovered ? "Remove" : "Installed", asked: false) {
                shelf.remove(skill, from: home)
            }
        } else {
            action("Add", asked: true) {
                shelf.add(skill, into: home)
            }
        }
    }

    private func action(_ label: String, asked: Bool, press: @escaping () -> Void) -> some View {
        Button(action: press) {
            Text(label)
                .font(theme.uiFont(11, weight: asked ? .semibold : .medium))
                .foregroundStyle(asked ? theme.chrome.textSecondary.color
                                       : theme.chrome.textTertiary.color)
                .padding(.horizontal, asked ? 12 : 2)
                .frame(height: 24)
                .background {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(theme.chrome.rowHover.color.opacity(asked ? 0.10 : 0))
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The word swaps rather than crossfades: Add → Installed is a change of
        // fact, and a fade makes it look like it is still deciding.
        .contentTransition(.identity)
    }
}
