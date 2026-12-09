# iOS ネイティブ版（Swift）移行計画

ローカルの Claude Code セッションで、この文書を読み込ませて作業する前提の指示書。
Mac（Xcode）でビルド・テストまで行うこと。

## 0. 決定事項

- **方式**: SwiftUI + SwiftData + CloudKit（iCloud 同期）。サーバーは使わない
- **利用者**: 夫婦それぞれの iPhone・Apple ID で利用する。データは Apple ID ごとの iCloud（CloudKit のプライベートデータベース）に保存され、自動で分離される。アプリ内のログイン・新規登録機能は作らない
- **データ移行**: 既存の Web 版（Next.js、このリポジトリ）に JSON エクスポート機能を追加し、各ユーザーが自分のアカウントでエクスポートして、iOS アプリで取り込む
- **Web 版**: 夫婦とも移行と検証が終わるまで稼働させる。停止は最終フェーズで判断する
- **対象 OS**: iOS 17 以上
- **配布**: TestFlight（内部テスト）で夫婦の iPhone に配布する
- **開発機**: MacBook Air (M1)
- **リポジトリ構成**: Web 版はルートのまま残し、iOS 版は `ios/` 配下に置く

## 1. 作業ルール

- ブランチを切って作業する。main へ直接コミットしない
- Web 版を変更する前に、`AGENTS.md` の指示どおり `node_modules/next/dist/docs/` の該当ガイドを読む（Next.js 16 は従来から破壊的変更がある）
- Xcode プロジェクトは **XcodeGen**（`ios/project.yml`）で生成し、`.xcodeproj` はコミットしない。テキストでレビューできるようにするため
  - `brew install xcodegen` → `cd ios && xcodegen generate`
- 各フェーズの終わりに、ビルドとテストを通してからコミットする
  - `xcodebuild -scheme MyCar -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test`
- Bundle ID と Team ID はユーザーに確認する。勝手に決めない（例: `com.<自分のドメイン>.mycar`）

## 2. フェーズ1：Web 版にエクスポート機能を追加する

### API

`GET /api/export`（要ログイン）。ログイン中のユーザーのデータだけを返す。既存 API と同じく `getCurrentUserId()`（`src/lib/session.ts`）でユーザーを特定する。
レスポンスには `Content-Disposition: attachment; filename="mycar-export-YYYYMMDD.json"` を付ける。

### JSON 形式（formatVersion 1）

```json
{
  "formatVersion": 1,
  "exportedAt": "2026-12-09T12:00:00.000Z",
  "user": { "email": "...", "name": "..." },
  "maintenanceTypes": [
    { "id": "cuid", "name": "オイル交換", "vehicleType": "CAR", "defaultIntervalKm": 5000,
      "defaultIntervalMonths": 6, "isCustom": false, "isCheckOnly": false, "createdAt": "ISO8601" }
  ],
  "vehicles": [
    { "id": "cuid", "name": "...", "type": "CAR", "make": null, "model": null, "year": null,
      "grade": null, "plateNumber": null, "purchaseDate": null, "currentOdometer": 12345,
      "photoUrl": "data:image/jpeg;base64,... または null", "createdAt": "ISO8601" }
  ],
  "records": [
    { "id": "cuid", "vehicleId": "cuid", "maintenanceTypeId": "cuid または null",
      "customTitle": null, "date": "ISO8601", "odometer": 12000, "cost": 4500,
      "memo": null, "createdAt": "ISO8601" }
  ],
  "summary": { "vehicleCount": 2, "maintenanceTypeCount": 20, "recordCount": 35, "totalCost": 123456 }
}
```

- 日付はすべて ISO 8601（UTC）で出力する
- `passwordHash`・`isAdmin`・`userId` は出力しない
- `summary` は iOS 側で取り込んだあとの照合に使う

### UI

ヘッダーなど、ログイン後に必ず通る場所に「データをエクスポート」リンクを置く。

### 完了条件

- 夫婦それぞれのアカウントでエクスポートでき、相手のデータが含まれないこと
- `npm run lint` と `npm run build` が通ること

## 3. フェーズ2：iOS プロジェクトの土台

### プロジェクト設定

- ターゲット: アプリ本体（`MyCar`）、ユニットテスト（`MyCarTests`）
- Capabilities:
  - iCloud（CloudKit）。コンテナ名は `iCloud.<Bundle ID>`
  - Push Notifications（CloudKit の同期通知を受け取るのに必要）
  - Background Modes → Remote notifications

### データモデル（SwiftData）

Prisma のスキーマ（`prisma/schema.prisma`）の `Vehicle`・`MaintenanceType`・`MaintenanceRecord` を移植する。`User` は不要。

**CloudKit 同期の制約（必ず守る）**

- `@Attribute(.unique)` は使えない
- すべてのプロパティを Optional にするか、既定値を持たせる
- リレーションはすべて Optional にし、`inverse` を明示する
- 削除ルール: Vehicle → records は `.cascade`。MaintenanceType → records は `.nullify`（Web 版と同じ挙動）

**追加するプロパティ**

- 各モデルに `legacyId: String?` を持たせ、Web 版の cuid を保存する。再取り込み時の重複防止に使う
- 車両の写真は `photoData: Data?` とし、`@Attribute(.externalStorage)` を付ける
- 種別（`CAR` / `MOTORCYCLE`）は String で保存し、computed property で enum に変換する（CloudKit との互換性のため）

### 既定の整備項目

- `src/lib/defaultMaintenanceTypes.ts` の内容を Swift に移植する
- **注意**: iCloud 同期があるため、2台目の端末で初回起動したときに既定項目が重複して作られうる
  - 初回起動では、データ取り込みか既定項目の作成かをユーザーに選んでもらう
  - そのうえで、同じ名前・同じ種別の項目の重複を自動でまとめる処理を入れる
- Web 版の「管理者が作った項目を新規ユーザーに配る」機能は移植しない

## 4. フェーズ3：データの取り込み

- `.fileImporter` で JSON を選び、`Codable` でデコードする（日付は `.iso8601` に、ミリ秒付きにも対応させる）
- 取り込む順番: MaintenanceType → Vehicle → MaintenanceRecord。records の参照は `legacyId` で解決する
- `photoUrl` の data URL は Base64 をデコードして `photoData` に入れる
- 冪等にする: `legacyId` が既にあるレコードは更新し、新規作成しない
- 取り込み後、件数と合計費用を `summary` と照合して、結果を画面に表示する（一致・不一致・スキップした件数）
- ユニットテスト: サンプル JSON（`ios/MyCarTests/Fixtures/`）で取り込みと照合をテストする。2回取り込んでも件数が増えないこともテストする

## 5. フェーズ4：画面

Web 版の画面を対応させる。ナビゲーションはタブバーにする（Web 版の `BottomNav` に相当）。

| Web 版 | iOS 版 |
|---|---|
| `src/app/page.tsx`（ダッシュボード） | ホーム。期限が近い順にリマインダーを一覧表示 |
| `src/app/vehicles/` | 車両一覧・詳細・追加・編集。写真は PhotosPicker で選ぶ |
| `src/app/vehicles/[id]/records/new/` | 整備記録の追加 |
| `src/app/maintenance-types/` | 整備項目の編集・追加・削除 |
| `src/app/costs/` | 年別・車両別のコスト。Swift Charts で表示 |
| 設定（新規） | データの取り込み・iCloud の状態・通知設定 |

- 走行距離の入力は3桁区切りで表示する（Web 版の `OdometerUpdateForm` と同じ）
- 同じ項目の整備履歴をまとめて表示し、「都度確認」項目を扱う（Web 版の `MaintenanceHistoryList` と `isCheckOnly`）

## 6. フェーズ5：リマインダーと通知

- 計算ロジックは `src/lib/maintenance.ts`、`src/components/ReminderBadge.tsx`、`src/components/ReminderList.tsx` を読んで、そのまま Swift に移植する。移植した部分は、Web 版と同じ入力で同じ結果になることをユニットテストで確認する
- ローカル通知（`UNUserNotificationCenter`）を使う。リモートプッシュ用のサーバーは作らない
  - 日付ベース: 期限日の朝（例: 9時）と、その7日前に通知を予約する
  - 距離ベース: 走行距離を更新したときに判定し、残り距離がしきい値（例: 500km）を下回ったら通知する
- アプリの起動時とデータ変更時に、通知をすべて予約し直す
- iOS の予約通知は最大64件なので、期限が近いものから優先して予約する

## 7. フェーズ6：配布と移行

1. App Store Connect でアプリを登録し、TestFlight の内部テストに夫婦を追加する
   - 内部テスターになるには、App Store Connect のチームに招待されている必要がある（妻の Apple ID を「Customer Support」などのロールで招待する）
   - TestFlight のビルドは 90日で期限が切れるので、定期的にアップロードし直す
2. 夫婦それぞれが Web 版でエクスポートし、自分の iPhone で取り込む
3. 照合結果を確認したうえで、1〜2週間は両方を並行して使う
4. 問題がなければ、最後にもう一度 `turso db shell mycar-maintenance .dump > backup.sql` で全体をバックアップしてから、Web 版の停止を判断する（ユーザーの承認を得てから行う）

## 8. 今回はやらないこと（あとで検討）

- 夫婦で同じ車両のデータを共有する機能（CloudKit の共有機能が必要で複雑になるため、まず個別利用で始める）
- ホーム画面ウィジェット
- App Store での一般公開
