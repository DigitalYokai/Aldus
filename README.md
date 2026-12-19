# Reader

Reader is an offline, native SwiftUI reading app for macOS 14 or later and iOS 17 or later. Open `Reader.xcodeproj`, select the shared **Reader** scheme and a Mac or simulator, then run. No packages or network access are required.

Paste or edit text, or choose the public-domain sample, then start reading. Adjust the nominal speed with the slider. On iOS, touch the bottom control and slide between rewind on the left and read across the rest of the control; lifting or cancelling pauses. On macOS, hold Space to read, Left to rewind, or Right to fast-forward; the most recently pressed direction wins. Up and Down adjust speed, and Escape pauses. Mouse buttons are also available.

Run tests in Xcode with Product → Test, or with `xcodebuild -project Reader.xcodeproj -scheme Reader -destination 'platform=macOS' test`. Timing settings are defined in `TimingConfiguration` in `Reader/ReadingEngine.swift`. Forward reading (including fast-forward) uses a base interval of 60 / WPM seconds. Tokens with up to 3 letters or digits use a 0.8 multiplier, 4–9 use 1.0, and 10 or more use 1.5. A trailing comma, colon or semicolon uses 1.7; a sentence-ending period, question mark, exclamation mark or ellipsis uses 2.5; and a paragraph end uses 3.5. Paragraph takes precedence over sentence, sentence over clause, and clause over length. Closing quotes and brackets are ignored when detecting punctuation.

Rewind uses a fixed interval of 60 / `rewindWPM` seconds for every token, regardless of its length, punctuation or paragraph boundary. The configured default is 600 WPM; fast-forward defaults to 1000 nominal WPM and retains the adaptive multipliers.
