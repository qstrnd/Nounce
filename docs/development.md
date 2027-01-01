# Development

`Nounce.xcodeproj` is generated: edit `project.yml` and run `xcodegen`.

## Run it on your iPhone

App IDs belong to one Apple developer account, so use your own:

1. In `project.yml`, replace `local.nounce` with a prefix of your own, for example `com.example`.
2. Run `xcodegen` and open `Nounce.xcodeproj` in Xcode.
3. Under **Signing & Capabilities**, choose your team. Then choose your iPhone and click **Run**.

The simulator needs none of this.

## Contents

- `App/`: the SwiftUI app. Words and scores are in the user defaults, keys only in the Keychain. Recordings, reference
  voices and dictionary answers are files, so nothing is requested twice.
- `SpeechCore/`: Swift package with everything that needs no screen: pitch, loudness, alignment of two recordings, the
  score, and the requests to Amazon Polly and Merriam-Webster.

Run the package's tests on a Mac. They use its built-in voices:

```bash
swift test --package-path SpeechCore
```

## The score

Two people sound different even when both are right, so a comparison with a single voice says little. Instead, up to five
of the iPhone's English voices say the word, plus Amazon's if there is a key. How far these are from each other is the
yardstick for your recording:

1. Every 10 ms of sound becomes a few numbers that describe its timbre, but not its pitch or volume.
2. Two recordings are stretched so that the same sounds line up (dynamic time warping). Differences in the length of the
   speakers' vocal tracts are evened out.
3. The average distance to the three closest voices, divided by the yardstick, becomes a score from 0 to 100.

It was set with ten words, said correctly and misread, mostly by computer voices. Out of one correct and one misread
recording, the correct one got the higher score about 8 times in 10. It cannot tell which sound was wrong.
