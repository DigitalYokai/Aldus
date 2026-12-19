import Foundation
import Observation

struct ReadingToken: Equatable {
    let text: String
    var paragraphEnd: Bool = false
}

enum Tokenizer {
    static func tokenize(_ text: String) -> [ReadingToken] {
        var tokens: [ReadingToken] = []
        var word = ""
        var newlines = 0
        func flush() {
            if !word.isEmpty { tokens.append(ReadingToken(text: word)); word = "" }
        }
        for character in text {
            if character.isWhitespace {
                flush()
                if character.isNewline { newlines += 1 }
                if newlines >= 2, !tokens.isEmpty { tokens[tokens.count - 1].paragraphEnd = true }
            } else {
                newlines = 0
                word.append(character)
            }
        }
        flush()
        return tokens
    }
}

enum ORP {
    static func index(in word: String) -> String.Index? {
        let characters = Array(word.indices)
        guard !characters.isEmpty else { return nil }
        func isContent(_ character: Character) -> Bool {
            character.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
        }
        guard let first = characters.firstIndex(where: { isContent(word[$0]) }),
              let last = characters.lastIndex(where: { isContent(word[$0]) }) else { return characters[0] }
        let length = last - first + 1
        let offset: Int = length == 1 ? 0 : length <= 5 ? 1 : length <= 9 ? 2 : length <= 13 ? 3 : 4
        return characters[first + offset]
    }
}

struct TimingConfiguration {
    var short = 0.8
    var normal = 1.0
    var long = 1.5
    var clause = 1.7
    var sentence = 2.5
    var paragraph = 3.5
    var rewindWPM = 600
    var fastForwardWPM = 1000
    func multiplier(for token: ReadingToken) -> Double {
        if token.paragraphEnd { return paragraph }
        let trimmed = token.text.trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{201D}\u{2019})]}"))
        if let last = trimmed.last, ".!?\u{2026}".contains(last) { return sentence }
        if let last = trimmed.last, ",:;".contains(last) { return clause }
        let length = token.text.filter { $0.isLetter || $0.isNumber }.count
        return length <= 3 ? short : length >= 10 ? long : normal
    }
    func interval(for token: ReadingToken, wpm: Int) -> Duration {
        .seconds(60.0 / Double(max(1, wpm)) * multiplier(for: token))
    }
}

protocol ReadingClock {
    func now() -> Duration
    func sleep(until deadline: Duration) async throws
}
struct ContinuousReadingClock: ReadingClock {
    private let clock = ContinuousClock()
    private let origin = ContinuousClock.now
    func now() -> Duration { origin.duration(to: clock.now) }
    func sleep(until deadline: Duration) async throws {
        try await clock.sleep(until: origin.advanced(by: deadline))
    }
}

@MainActor @Observable final class ReadingEngine {
    enum State: Equatable { case paused, reading, rewinding, completed }
    private(set) var tokens: [ReadingToken] = []
    private(set) var index = 0
    private(set) var state: State = .paused
    private(set) var wpm = 300
    var configuration: TimingConfiguration
    private let clock: any ReadingClock
    private var task: Task<Void, Never>?
    private var generation = 0
    private var activeWPM: Int?
    init(clock: any ReadingClock = ContinuousReadingClock(), configuration: TimingConfiguration = .init()) {
        self.clock = clock; self.configuration = configuration
    }
    var current: ReadingToken? { tokens.indices.contains(index) ? tokens[index] : nil }
    var progress: Double { tokens.isEmpty ? 0 : Double(index + 1) / Double(tokens.count) }
    func load(_ text: String) { cancel(); tokens = Tokenizer.tokenize(text); index = 0; state = .paused }
    func setWPM(_ value: Int) {
        wpm = min(1000, max(100, value))
        if state == .reading && activeWPM == nil { start(direction: .reading, speed: nil) }
    }
    func forward(fast: Bool = false) {
        guard !tokens.isEmpty else { return }
        if state == .completed { index = 0 }
        start(direction: .reading, speed: fast ? configuration.fastForwardWPM : nil)
    }
    func rewind() { guard !tokens.isEmpty else { return }; start(direction: .rewinding, speed: configuration.rewindWPM) }
    func pause() { cancel(); if state != .completed { state = .paused } }
    private func cancel() { generation += 1; task?.cancel(); task = nil; activeWPM = nil }
    private func start(direction: State, speed: Int?) {
        cancel(); state = direction; activeWPM = speed
        let run = generation
        task = Task { [weak self] in
            guard let self else { return }
            var deadline = self.clock.now()
            while !Task.isCancelled, self.generation == run, let token = self.current {
                let interval: Duration
                if direction == .rewinding {
                    interval = .seconds(60.0 / Double(max(1, speed ?? self.configuration.rewindWPM)))
                } else {
                    interval = self.configuration.interval(for: token, wpm: speed ?? self.wpm)
                }
                deadline += interval
                do { try await self.clock.sleep(until: deadline) } catch { return }
                guard !Task.isCancelled, self.generation == run else { return }
                if direction == .reading {
                    if self.index + 1 >= self.tokens.count { self.state = .completed; self.task = nil; return }
                    self.index += 1
                } else {
                    if self.index == 0 { self.state = .paused; self.task = nil; return }
                    self.index -= 1
                }
                // Do not replay a backlog of missed words after suspension.
                let now = self.clock.now()
                if now - deadline >= interval { deadline = now }
            }
        }
    }
}

/// Stateful input decisions are shared by the platform controls and deterministic tests.
struct TouchZones {
    private(set) var current: Int?
    var hysteresis: Double = 10
    mutating func move(x: Double, width: Double) -> Int? {
        guard width > 0 else { return nil }
        let point = min(max(x, 0), width.nextDown)
        let third = width / 3
        var next = min(2, Int(point / third))
        if let current, next != current {
            if next > current && point < Double(current + 1) * third + hysteresis { next = current }
            if next < current && point > Double(current) * third - hysteresis { next = current }
        }
        guard next != current else { return nil }
        current = next
        return next
    }
    mutating func reset() { current = nil }
}

struct HeldKeys {
    private(set) var keys: [UInt16] = []
    var active: UInt16? { keys.last }
    mutating func press(_ key: UInt16, repeat isRepeat: Bool = false) {
        guard !isRepeat, [49, 123, 124].contains(key) else { return }
        keys.removeAll { $0 == key }; keys.append(key)
    }
    mutating func release(_ key: UInt16) { keys.removeAll { $0 == key } }
    mutating func reset() { keys.removeAll() }
}
