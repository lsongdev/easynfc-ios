<h1 align="center">
  <img src="./EasyNFC/Assets.xcassets/AppIcon.appiconset/icon.png" alt="EasyNFC Icon" width="200">
  <br>EasyNFC<br>
</h1>

<p align="center">
  <em>EasyNFC is an iOS Smart NFC Reader & Writer</em>
  <br />
  <a title="Available on TestFlight" href="https://testflight.apple.com/join/sFjgCgqt" >
    <img alt="Available on TestFlight" src="https://img.shields.io/badge/Available_on-TestFlight-blue?logo=apple&logoColor=white" />
  </a>
</p>

----

## Features

- Unified card library with separate application category and detected chip technology. NDEF records can be edited; other categories use read-only summary sections.
- In Debug builds, pass `--preview-cards` to show fictional NDEF, transit, payment and passport summaries without touching saved data. Optionally pass `--preview-detail ndef` (or `transit`, `payment`, `passport`) to open a sample detail. Real specialized-card data acquisition is not part of this UI preview.
- Standard NDEF drafts, reading and writing through [swift-nfc](https://github.com/lsongdev/swift-nfc).
- Card details expose NDEF editing only when supported. Other cards are information-only; protected card data is not collected by the general scanner.
- Existing saved JSON records are migrated to separate local UUIDs and scanned UIDs. Unknown NDEF record bytes are preserved.

Real NFC operations require an eligible iPhone and a supported tag.

## License

This project is licensed under the [GPLv3 license and specific limitations](https://github.com/lsongdev/.github/blob/main/LICENSE.md).