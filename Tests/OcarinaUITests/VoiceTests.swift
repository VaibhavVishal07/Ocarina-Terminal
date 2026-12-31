import Foundation
import Testing
@testable import OcarinaUI

@Suite("Speaking")
struct VoiceTests {
    @Test("A pause does not lose what was said before it")
    func pauses() {
        var said = Transcript()
        said.absorb(Heard(text: "Fix the", confidence: 0))
        said.absorb(Heard(text: "Fix the header", confidence: 0.8, endsUtterance: true))
        said.absorb(Heard(text: "then", confidence: 0))
        said.absorb(Heard(text: "then run the tests", confidence: 0.6, endsUtterance: true))
        said.absorb(Heard(text: "then run the tests", confidence: 0.6, endsUtterance: true))
        #expect(said.text == "Fix the header then run the tests")
        #expect(abs(said.heard.confidence - 0.7) < 0.001)
    }

    @Test("The accent that understands best is learnt, then kept")
    func accents() {
        let defaults = UserDefaults(suiteName: "ocarina-voice-\(UUID().uuidString)")!
        var memory = AccentMemory(defaults: defaults)
        #expect(memory.preferred == nil && memory.isLearning)
        #expect(memory.record(["en-US": 0.6, "en-IN": 0.9]) == "en-IN")
        #expect(memory.record(["en-US": 0, "en-IN": 0]) == nil)
        #expect(memory.record(["en-US": 0.8, "en-IN": 0.5]) == "en-US")
        for _ in 1..<AccentMemory.enough { _ = memory.record(["en-US": 0.6, "en-IN": 0.9]) }
        #expect(!memory.isLearning)
        #expect(AccentMemory(defaults: defaults).preferred == "en-IN")
    }

    @Test("A correction is taken, an answer is not")
    func corrections() {
        let heard = "open clawed code and fix the read me"
        #expect(SpeechCorrector.accepted("Open Claude Code and fix the README.", for: heard) == "Open Claude Code and fix the README.")
        #expect(SpeechCorrector.accepted("Sure! I can help you with that. First, tell me which file you would like me to open and what is wrong with it.", for: heard) == nil)
        #expect(SpeechCorrector.accepted("I cannot do that for you right now", for: heard) == nil)
        #expect(SpeechCorrector.accepted("", for: heard) == nil)
    }
}
