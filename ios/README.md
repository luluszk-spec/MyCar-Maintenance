# MyCar iOS

SwiftUI + SwiftData + CloudKit（プライベートデータベース）。iOS 17 以上。

## ビルドとテスト

XcodeGen が必要。`.xcodeproj` はコミットせず、`project.yml` から生成する。

```bash
cd ios && xcodegen generate
```

```bash
xcodebuild -project MyCar.xcodeproj -scheme MyCar -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

Web 版の `src/lib/maintenance.ts` を変更したら、比較用データを作り直してテストする（リポジトリのルートで実行）。

```bash
TZ=UTC npx tsx ios/scripts/generate-parity-fixture.ts
```

デバッグビルドは環境変数 `MYCAR_DEMO_JSON=<エクスポートファイルのパス>` を付けて起動すると、メモリ上のデータだけで動く。
`MYCAR_BACKUP_DIR=<フォルダのパス>` を付けると、自動バックアップを iCloud Drive の代わりにそのフォルダへ保存する。

## TestFlight に配布する前に

TestFlight 版は CloudKit の Production 環境を使う。スキーマを配置しないと同期が失敗する。
モデルを変更したときも同じ手順を行う。Production に配置した型とフィールドは削除できない。

1. Xcode で iCloud にサインイン済みの実機を選び、Scheme の環境変数に `MYCAR_INIT_CLOUDKIT_SCHEMA=1` を付けて一度実行する
2. コンソールに `CloudKit schema initialized` と出たら、環境変数を外す
3. CloudKit Console で `iCloud.com.kuritayasuo.mycarmaintenance` を開き、Deploy Schema Changes で Production に配置する
4. `project.yml` の `CURRENT_PROJECT_VERSION` を上げて `xcodegen generate` し、Archive してアップロードする
