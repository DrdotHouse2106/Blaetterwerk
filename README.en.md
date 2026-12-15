# Blätterwerk

Native iPhone app (SwiftUI) for your own [Kavita](https://www.kavitareader.com) server. Reads webtoons, manga, comics, magazines, PDFs and EPUB books, syncs reading progress and works offline.

[Deutsche Version](README.md) (main documentation, including the TestFlight setup and troubleshooting)

## Features

- Sign in with username/password or a personal auth key. Multiple accounts and servers are supported.
- Home: continue reading, recently added, random picks, a row per library. Library grid with search, sort and filter.
- Readers chosen by content and switchable per library or series: webtoon (vertical, gapless), manga (right to left), comic (left to right, double pages, zoom), PDF (PDFKit, outline) and EPUB (font, size, line spacing, light/sepia/dark).
- Two-way progress sync with Kavita. Offline downloads with storage usage and optional auto-delete; progress made offline is uploaded later.
- Private libraries behind Face ID, hidden from home, search and offline list.
- Support development: optional in-app thank-you (one-time or monthly), unlocks nothing. See DATENSCHUTZ.md (privacy, German).
- Tested against Kavita 0.9.1.4. Only the public Kavita API is used.

## Build

`brew install xcodegen && xcodegen generate`, then open `Blaetterwerk.xcodeproj`. CI builds and tests every push on `main`. Tags `v*` and manual runs upload to TestFlight. This needs the secrets `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8`.

## License

MIT, see [LICENSE](LICENSE).
