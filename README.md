<p align="center"><img src="docs/images/icon.webp" width="96" alt=""></p>
<h1 align="center">Nounce</h1>
<p align="center">An iPhone app for practicing English pronunciation:<br>hear a word, record yourself, and see how closely you match.</p>

<p align="center">
  <img src="docs/images/home.webp" width="31%" alt="Home screen with three practice words and a list of commonly misread words">
  <img src="docs/images/score.webp" width="31%" alt="The word cache with a score of 92% and the melody of both voices">
  <img src="docs/images/random-words.webp" width="31%" alt="The first of ten random words in a practice run">
</p>

## Features

- **Any word or sentence:** type your own, or pick from a list of commonly misread words.
- **Both voices side by side:** see the melody and loudness of your voice next to the reference, and play one after the other.
- **Match score:** an estimate from 0 to 100% of how close you are to several voices. [How it works](docs/development.md#the-score)
- **Random words:** a run of ten words with your scores at the end.
- **Natural voices, if you like:** Amazon Polly's generative voices with your own key. Without one, the iPhone's voice is used.
- **Pronunciation symbols:** from Merriam-Webster's dictionaries, with your own free key.
- **Private:** recordings stay on the iPhone, and keys stay in the Keychain. Only the text you practice is sent to the
  services you add.

## Get started

You need an iPhone or simulator with iOS 26.

1. Open `Nounce.xcodeproj` in Xcode and [run it](docs/development.md#run-it-on-your-iphone).
2. Optional: [add keys](docs/keys.md) for Amazon's voices and the pronunciation symbols.

The score is a hint, not a verdict: it can miss a single wrong sound, and background noise can lower it.

## Development

SwiftUI and a separate Swift package for the audio analysis, without third-party dependencies.
[How it is built](docs/development.md)

## License

[MIT](LICENSE). The Merriam-Webster logo is not covered: it belongs to Merriam-Webster and is shown as their API requires.

---

Nounce is an independent project. It is not made, supported or approved by Amazon or Merriam-Webster, whose names belong
to their owners.
