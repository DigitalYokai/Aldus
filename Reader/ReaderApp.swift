import SwiftUI
import CoreText
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@main struct ReaderApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct ContentView: View {
    @State private var engine = ReadingEngine()
    @State private var text = ""
    @State private var showingReader = false
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var compactPhoneLayout: Bool { UIDevice.current.userInterfaceIdiom == .phone && horizontalSizeClass == .compact }
    #endif
    private let sample = "It is a truth universally acknowledged, that a single man in possession of a good fortune, must be in want of a wife.\n\nHowever little known the feelings or views of such a man may be on his first entering a neighbourhood, this truth is so well fixed in the minds of the surrounding families, that he is considered the rightful property of some one or other of their daughters."
    var body: some View {
        Group {
            if showingReader {
                ReaderView(engine: engine) { engine.pause(); showingReader = false }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Reader").font(.system(size: 38, weight: .regular, design: .serif))
                    Text("A quieter way to read.").foregroundStyle(.secondary)
                    TextEditor(text: $text).font(.system(.body, design: .serif))
                        .padding(8).overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                    HStack {
                        Button("Use a sample") { text = sample }
                        Spacer()
                        Button("Start reading") { engine.load(text); showingReader = true }
                            .disabled(Tokenizer.tokenize(text).isEmpty).buttonStyle(.borderedProminent)
                    }
                    Text("Sample from Pride and Prejudice by Jane Austen, public domain.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                #if os(iOS)
                .padding(compactPhoneLayout ? 20 : 32)
                .frame(maxWidth: 720, maxHeight: compactPhoneLayout ? .infinity : 760)
                #else
                .padding(32).frame(maxWidth: 720, maxHeight: 760)
                #endif
            }
        }
        .frame(minWidth: 320, minHeight: 420)
        .onChange(of: scenePhase) { _, phase in if phase != .active { engine.pause() } }
    }
}

struct ReaderView: View {
    let engine: ReadingEngine
    let exit: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: exit) { Label("Exit", systemImage: "chevron.left") }
                Spacer()
                Text("\(engine.tokens.isEmpty ? 0 : engine.index + 1) / \(engine.tokens.count)")
                    .monospacedDigit().foregroundStyle(.secondary)
            }.padding()
            ProgressView(value: engine.progress).tint(.secondary).padding(.horizontal)
            Spacer()
            if let token = engine.current { FocusWord(word: token.text) }
            Spacer()
            HStack {
                Text("Speed").foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(engine.wpm) }, set: { engine.setWPM(Int($0 / 10) * 10) }), in: 100...1000, step: 10)
                Text("\(engine.wpm) WPM").monospacedDigit().frame(width: 90, alignment: .trailing)
            }.padding(.horizontal, 24)
            #if os(iOS)
            ThumbControl(engine: engine).frame(height: 86).padding()
            #else
            HStack(spacing: 30) {
                Button("Rewind") { engine.rewind() }
                Button("Read") { engine.forward() }
                Button("Pause") { engine.pause() }
                Button("Fast forward") { engine.forward(fast: true) }
            }.buttonStyle(.bordered).padding()
            Text("Hold Space to read · ← rewind · → fast forward · ↑ / ↓ speed · Esc pause")
                .font(.caption).foregroundStyle(.secondary).padding(.bottom)
            KeyCapture(engine: engine).frame(width: 0, height: 0)
            #endif
        }
        .onDisappear { engine.pause() }
    }
}

struct FocusWord: View {
    let word: String
    var body: some View {
        GeometryReader { geometry in
            let index = ORP.index(in: word) ?? word.startIndex
            let after = word.index(after: index)
            let left = String(word[..<index])
            let focus = String(word[index..<after])
            let right = String(word[after...])
            let font = CTFontCreateWithName("Georgia" as CFString, 48, nil)
            let measure: (String) -> CGFloat = { value in
                let attributed = NSAttributedString(string: value, attributes: [.init(kCTFontAttributeName as String): font])
                return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil))
            }
            let leftWidth = measure(left), focusWidth = measure(focus), rightWidth = measure(right)
            let required = 2 * max(leftWidth, rightWidth) + focusWidth
            let scale = min(1, geometry.size.width / max(required, 1))
            HStack(spacing: 0) {
                Text(left).fixedSize()
                Text(focus).foregroundStyle(.red).fixedSize()
                Text(right).fixedSize()
            }
            .font(.custom("Georgia", size: 48))
            .fixedSize()
            .scaleEffect(scale)
            .position(x: geometry.size.width / 2 + (rightWidth - leftWidth) * scale / 2,
                      y: geometry.size.height / 2)
            Rectangle().fill(.secondary.opacity(0.35)).frame(width: 1, height: 14)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2 - 42)
            Rectangle().fill(.secondary.opacity(0.35)).frame(width: 1, height: 14)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2 + 42)
        }.frame(height: 120).padding(.horizontal, 16).accessibilityElement(children: .ignore).accessibilityLabel(word)
    }
}

#if os(iOS)
struct ThumbControl: View {
    let engine: ReadingEngine
    @State private var zones = TouchZones()
    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                Text("REWIND").font(.caption.weight(.medium))
                    .frame(width: geo.size.width / 3).frame(maxHeight: .infinity)
                    .background(zones.current == 0 ? Color.primary.opacity(0.12) : Color.clear)
                Text("HOLD TO READ").font(.caption.weight(.medium))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(zones.current == 1 ? Color.primary.opacity(0.12) : Color.clear)
            }.background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            .overlay(TouchSurface { location in
                guard let location else { zones.reset(); engine.pause(); return }
                guard let next = zones.move(x: Double(location.x), width: Double(geo.size.width)) else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                if next == 0 { engine.rewind() } else { engine.forward() }
            })
        }.onDisappear { zones.reset(); engine.pause() }
    }
}
struct TouchSurface: UIViewRepresentable {
    let update: (CGPoint?) -> Void
    func makeUIView(context: Context) -> TouchView { let view = TouchView(); view.update = update; return view }
    func updateUIView(_ view: TouchView, context: Context) { view.update = update }
    final class TouchView: UIView {
        var update: (CGPoint?) -> Void = { _ in }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { if let touch = touches.first { update(touch.location(in: self)) } }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { if let touch = touches.first { update(touch.location(in: self)) } }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { update(nil) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { update(nil) }
    }
}

#else
struct KeyCapture: NSViewRepresentable {
    let engine: ReadingEngine
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(view: view)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { context.coordinator.view = view }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.remove() }
    func makeCoordinator() -> Coordinator { Coordinator(engine: engine) }
    @MainActor final class Coordinator {
        let engine: ReadingEngine
        weak var view: NSView?
        var monitor: Any?
        var observers: [NSObjectProtocol] = []
        var keys = HeldKeys()
        init(engine: ReadingEngine) { self.engine = engine }
        func install(view: NSView) {
            self.view = view
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                guard let self, event.window === self.view?.window else { return event }
                let key = event.keyCode
                guard [49, 123, 124, 125, 126, 53].contains(key) else { return event }
                if event.type == .keyDown {
                    guard !event.isARepeat else { return nil }
                    switch key {
                    case 125: self.engine.setWPM(self.engine.wpm - 10)
                    case 126: self.engine.setWPM(self.engine.wpm + 10)
                    case 53: self.keys.reset(); self.engine.pause()
                    default: self.keys.press(key); self.apply()
                    }
                } else if [49, 123, 124].contains(key) { self.keys.release(key); self.apply() }
                return nil
            }
            for name in [NSWindow.didResignKeyNotification, NSApplication.didResignActiveNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if name == NSWindow.didResignKeyNotification, let window = note.object as? NSWindow, window !== self.view?.window { return }
                        self.keys.reset(); self.engine.pause()
                    }
                })
            }
        }
        func apply() {
            switch keys.active { case 49: engine.forward(); case 123: engine.rewind(); case 124: engine.forward(fast: true); default: engine.pause() }
        }
        func remove() { if let monitor { NSEvent.removeMonitor(monitor) }; observers.forEach { NotificationCenter.default.removeObserver($0) }; engine.pause() }
    }
}
#endif

#Preview("Editor") {
    ContentView()
}

#Preview("Reader") {
    let engine = ReadingEngine()
    engine.load("A quiet moment for reading.")
    return ReaderView(engine: engine, exit: {})
}
