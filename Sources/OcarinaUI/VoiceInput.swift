import AVFoundation
import Foundation
import Observation
import Speech

/// Speaking instead of typing. The words are recognised on this Mac, in the
/// accent that has understood this person best, and then misheard ones are put
/// right before anything reaches the terminal.
@MainActor
@Observable
public final class VoiceInput {
    public enum Phase: Equatable {
        case idle, listening, finishing
        case problem(String)
    }

    public internal(set) var phase: Phase = .idle
    public internal(set) var words = ""
    /// How loud it is, 0 to 1.
    public internal(set) var level = 0.0

    @ObservationIgnored private var memory: AccentMemory
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var transcript = Transcript()
    @ObservationIgnored private var isSettled = false
    @ObservationIgnored private var context: [String] = []
    /// Results that arrive for a take that has been abandoned are dropped.
    @ObservationIgnored private var take = 0

    public init(defaults: UserDefaults = .standard) {
        memory = AccentMemory(defaults: defaults)
    }

    public var isBusy: Bool { phase == .listening || phase == .finishing }

    // MARK: - Listening

    /// `context` is what is likely to be said here: project, tab and file names.
    public func start(context: [String]) async {
        guard !isBusy else { return }
        take += 1
        let current = take
        self.context = context
        words = ""
        transcript = Transcript()
        isSettled = false
        phase = .listening

        guard await Self.mayRecognise() else {
            return fail("Allow Speech Recognition for Ocarina in System Settings, Privacy & Security.")
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            return fail("Allow the Microphone for Ocarina in System Settings, Privacy & Security.")
        }
        guard take == current, phase == .listening else { return }
        guard let recognizer = Accents.recognizer(memory.preferred) ?? Accents.available().lazy
            .compactMap(Accents.recognizer).first
        else {
            return fail("Turn on Dictation in System Settings, Keyboard, so speech can be recognised on this Mac.")
        }

        let request = Self.request(context: context)
        let recording = Recording(request: request)
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return fail("No microphone found.") }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(into: recording))
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            return fail("The microphone could not be started.")
        }
        self.engine = engine
        self.recording = recording
        self.recognizer = recognizer
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler { [weak self] heard, isOver in
            self?.receive(heard, isOver: isOver, take: current)
        })
        Task { [weak self] in
            while let self, self.take == current, self.phase == .listening {
                self.level = recording.level
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    private func receive(_ heard: Heard?, isOver: Bool, take: Int) {
        guard take == self.take else { return }
        if let heard {
            transcript.absorb(heard)
            words = transcript.text
        }
        if isOver { isSettled = true }
    }

    public func cancel() {
        take += 1
        task?.cancel()
        stopListening()
        words = ""
        phase = .idle
    }

    private func fail(_ message: String) {
        stopListening()
        phase = .problem(message)
    }

    private func stopListening() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        task = nil
        recognizer = nil
        recording = nil
        level = 0
    }

    /// Stops listening and returns what was said, corrected. Nil when nothing
    /// was, or when it was cancelled meanwhile.
    public func finish() async -> String? {
        guard phase == .listening else { return nil }
        guard let recording else { cancel(); return nil }
        let current = take
        phase = .finishing
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        recording.finish()
        // The last word or two arrive after the sound has stopped.
        for _ in 0..<30 where !isSettled { try? await Task.sleep(for: .milliseconds(50)) }
        guard take == current else { return nil }

        var said = transcript.heard
        let used = recognizer?.locale.identifier
        if memory.isLearning, let used {
            let best = await compare(said, heardIn: used, buffers: recording.buffers)
            guard take == current else { return nil }
            said = best
            words = best.text
        }
        let raw = said.text.trimmingCharacters(in: .whitespacesAndNewlines)
        stopListening()
        guard !raw.isEmpty else { phase = .problem("Didn’t catch that. Try again."); return nil }
        let fixed = await SpeechCorrector.correct(raw, context: context)
        guard take == current else { return nil }
        words = fixed
        phase = .idle
        return fixed
    }

    /// Plays the same recording to the other accents and keeps the one that was
    /// surest of what it heard.
    private func compare(_ said: Heard, heardIn used: String, buffers: [AVAudioPCMBuffer]) async -> Heard {
        var all = [used: said]
        let sound = Sound(buffers: buffers)
        let others = Accents.available().filter { $0 != used }.prefix(3)
        await withTaskGroup(of: (String, Heard?).self) { group in
            for accent in others {
                let context = context
                group.addTask { (accent, await Accents.recognise(sound, in: accent, context: context)) }
            }
            for await (accent, heard) in group { all[accent] = heard }
        }
        guard let best = memory.record(all.mapValues(\.confidence)) else { return said }
        return all[best] ?? said
    }

    // MARK: - Off the main actor

    private nonisolated static func mayRecognise() async -> Bool {
        await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }

    nonisolated static func request(context: [String]) -> SFSpeechAudioBufferRecognitionRequest {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = context
        return request
    }

    private nonisolated static func tap(into recording: Recording) -> AVAudioNodeTapBlock {
        { buffer, _ in recording.take(buffer) }
    }

    private nonisolated static func handler(
        _ receive: @escaping @MainActor @Sendable (Heard?, Bool) -> Void
    ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let heard = result.map(Heard.init)
            let isOver = error != nil || result?.isFinal == true
            Task { @MainActor in receive(heard, isOver) }
        }
    }
}

/// What a recogniser made of some speech.
struct Heard: Sendable, Equatable {
    var text: String
    var confidence: Double
    /// The end of an utterance: the next result starts over rather than adding.
    var endsUtterance = false
}

extension Heard {
    init(_ result: SFSpeechRecognitionResult) {
        let best = result.bestTranscription
        // Zero until a result settles, so those say nothing either way.
        let sure = best.segments.map { Double($0.confidence) }.filter { $0 > 0 }
        self.init(
            text: best.formattedString,
            confidence: sure.isEmpty ? 0 : sure.reduce(0, +) / Double(sure.count),
            endsUtterance: result.speechRecognitionMetadata != nil
        )
    }
}

/// Results put end to end. After a pause the recogniser starts a new utterance
/// and forgets the last one, which would lose everything said before it.
struct Transcript {
    private var settled: [Heard] = []
    private var current = Heard(text: "", confidence: 0)

    mutating func absorb(_ heard: Heard) {
        // The closing result can repeat what the last utterance already said.
        if let last = settled.last, heard.text == last.text, current.text.isEmpty { return }
        if heard.text.isEmpty { return }
        current = heard
        if heard.endsUtterance {
            settled.append(heard)
            current = Heard(text: "", confidence: 0)
        }
    }

    var text: String {
        (settled + [current]).map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
    }

    var heard: Heard {
        let scored = (settled + [current]).filter { $0.confidence > 0 }
        return Heard(
            text: text,
            confidence: scored.isEmpty ? 0 : scored.map(\.confidence).reduce(0, +) / Double(scored.count)
        )
    }
}

/// The microphone's side, which runs on the audio thread.
private final class Recording: @unchecked Sendable {
    private let lock = NSLock()
    private let request: SFSpeechAudioBufferRecognitionRequest
    private var kept: [AVAudioPCMBuffer] = []
    private var keptFrames = 0
    private var loudness = 0.0

    init(request: SFSpeechAudioBufferRecognitionRequest) { self.request = request }

    func take(_ buffer: AVAudioPCMBuffer) {
        request.append(buffer)
        var sum: Float = 0
        if let samples = buffer.floatChannelData?[0] {
            for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        }
        let decibels = 10 * log10(Double(sum) / Double(max(buffer.frameLength, 1)) + 1e-9)
        lock.withLock {
            loudness = min(max((decibels + 55) / 45, 0), 1)
            // Half a minute is plenty to tell an accent by.
            if keptFrames < Int(buffer.format.sampleRate * 30) {
                kept.append(buffer)
                keptFrames += Int(buffer.frameLength)
            }
        }
    }

    func finish() { request.endAudio() }
    var level: Double { lock.withLock { loudness } }
    var buffers: [AVAudioPCMBuffer] { lock.withLock { kept } }
}

/// Finished audio, only read from here on.
struct Sound: @unchecked Sendable { let buffers: [AVAudioPCMBuffer] }

enum Accents {
    /// The Englishes this Mac can recognise by itself, this region's first.
    static func available() -> [String] {
        let region = Locale.current.region?.identifier ?? "US"
        let likely = ["en-\(region)", "en-IN", "en-US", "en-GB", "en-AU", "en-ZA", "en-SG", "en-IE"]
        var seen = Set<String>()
        return likely.filter { seen.insert($0).inserted && recognizer($0) != nil }
    }

    static func recognizer(_ accent: String?) -> SFSpeechRecognizer? {
        guard let accent, let found = SFSpeechRecognizer(locale: Locale(identifier: accent)),
              found.supportsOnDeviceRecognition, found.isAvailable
        else { return nil }
        return found
    }

    static func recognise(_ sound: Sound, in accent: String, context: [String]) async -> Heard? {
        guard let recognizer = recognizer(accent) else { return nil }
        let request = VoiceInput.request(context: context)
        let result = Once()
        let task = recognizer.recognitionTask(with: request, resultHandler: result.handler)
        sound.buffers.forEach(request.append)
        request.endAudio()
        for _ in 0..<60 where !result.isOver { try? await Task.sleep(for: .milliseconds(50)) }
        task.cancel()
        return withExtendedLifetime(recognizer) { result.heard }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var transcript = Transcript()
        private var over = false

        var handler: @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
            { [self] result, error in
                let heard = result.map(Heard.init)
                lock.withLock {
                    if let heard { transcript.absorb(heard) }
                    if error != nil || result?.isFinal == true { over = true }
                }
            }
        }
        var isOver: Bool { lock.withLock { over } }
        var heard: Heard? { lock.withLock { transcript.text.isEmpty ? nil : transcript.heard } }
    }
}

/// Which accent has understood this person best, learnt from the first few
/// things they say and then left alone.
struct AccentMemory {
    private static let key = "ocarina.voice.accents"
    /// Comparing costs a second or two, so it stops once one accent has won
    /// this many times.
    static let enough = 4

    private let defaults: UserDefaults
    private(set) var wins: [String: Int]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        wins = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
    }

    var preferred: String? { wins.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key }
    var isLearning: Bool { (wins.values.max() ?? 0) < Self.enough }

    /// Takes how sure each accent was, and returns the surest.
    mutating func record(_ confidence: [String: Double]) -> String? {
        guard let best = confidence.filter({ $0.value > 0 }).max(by: { $0.value < $1.value }) else { return nil }
        wins[best.key, default: 0] += 1
        defaults.set(wins, forKey: Self.key)
        return best.key
    }
}
