# Reader

Reader is an offline, native SwiftUI reading app for macOS 14 or later and iOS 17 or later. Open `Reader.xcodeproj`, select the shared **Reader** scheme and a Mac or simulator, then run. No packages or network access are required.

Paste or edit text, or choose the public-domain sample, then start reading. Adjust the nominal speed with the slider. On iOS, touch the bottom control and slide between rewind, read and pause; lifting or cancelling pauses. On macOS, hold Space to read, Left to rewind, or Right to fast-forward; the most recently pressed direction wins. Up and Down adjust speed, and Escape pauses. Mouse buttons are also available.

Run tests in Xcode with Product → Test, or with `xcodebuild -project Reader.xcodeproj -scheme Reader -destination 'platform=macOS' test`. Timing multipliers and fixed rewind/fast-forward rates are defined in `TimingConfiguration` in `Reader/ReadingEngine.swift`; paragraph pauses take precedence over sentence, clause and length pauses, and sentence pauses take precedence over clause and length pauses.
