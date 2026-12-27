# MyCar整備ノート

車・バイクの整備記録、次回整備の目安（走行距離・日付ベース）、整備費用を管理する iPhone アプリ。

- SwiftUI + SwiftData、iOS 17 以上
- データは iCloud（CloudKit のプライベートデータベース）で同期し、Apple ID ごとに分かれる
- iCloud Drive の「MyCar」フォルダに自動でバックアップを保存する
- 配布は Xcode Cloud から TestFlight

ビルド、テスト、配布の手順は [ios/README.md](ios/README.md) を参照。

以前の Web 版（Next.js + Turso、Vercel で公開）は廃止した。コードは Git の履歴（`188d3bd` 以前）に残っている。
