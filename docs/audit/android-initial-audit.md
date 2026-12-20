# Melodia Android 初期監査レポート

- 監査対象: `SYSTEMA556/melodia`
- 基準ブランチ: `main`
- 監査基準コミット: `1f8cef9d25b769a7bb10f65304bbba88ae8bc33f`
- 監査方針: Android を優先。既存機能は維持しつつ、UI は現行の Apple Music 風デザインを基本に磨き込む。
- 状態: 静的コード確認による初期監査。実機検証・全経路の動的検証は未実施。

## 1. 方針

全面改修は一括置換ではなく、機能単位で段階的に行う。既存のユーザーデータと再生体験を守り、各段階でテストを追加してから次へ進む。

優先順位:
1. 再生キューと再生状態の整合性
2. Android ストレージ権限と MediaStore の設計
3. 非同期処理・ライフサイクル・リソース管理
4. ユーザーデータの堅牢性
5. ライブラリ走査・キャッシュ・大規模ライブラリ性能
6. UI/UX の磨き込み
7. 自動テストとリリース検証の強化

## 2. 初期確認事項

### 2.1 再生キュー

確認対象: `lib/player.dart`

再生キューの一部をプレイヤーへ投入し、残りを保留リストで扱う構造がある。大規模ライブラリでのキュー補充、シャッフル変更、再生中の追加・削除・並べ替えが同じ順序モデルを共有できているか、重点的な検証が必要。

対応方針:
- キューの正本を一か所に集約する。
- 現在曲・次曲・保留曲の順序を明示的にモデル化する。
- 追加、削除、移動、シャッフル、リピート、復元の境界値テストを先に作る。
- 既存の再生位置と再生状態を壊さず段階移行する。

### 2.2 Android 権限とストレージ

確認対象: `android/app/src/main/AndroidManifest.xml`、`MainActivity.kt`

Manifest に広範なストレージアクセス権限が含まれる。音楽ライブラリ取得は MediaStore を中心にし、アプリの用途に対して必要最小限の権限へ整理できるかを確認する。

対応方針:
- 対応 Android バージョンごとに必要な権限を整理する。
- 音源・ジャケット・歌詞ファイルそれぞれのアクセス経路を分けて評価する。
- 権限拒否・部分許可・設定変更後の復帰をテストする。
- 既存ユーザーの保存データや参照を壊さない移行手順を用意する。
- Play 配布要件と実装上の必要性を照合してから権限を削除する。

### 2.3 BPM 解析の非同期処理

確認対象: `lib/beat.dart`、Android ネイティブ解析実装

解析中の曲切り替え、同一区間の重複要求、古い Future の完了、失敗後の再試行について、状態の所有者と世代管理を明確にする必要がある。

対応方針:
- 解析セッションまたは世代トークンを導入する。
- 古いセッションの結果を現行曲へ反映しない。
- 区間単位の in-flight 管理をセッションに紐付ける。
- 解析エラーを UI とログで識別可能にする。
- BPM 値の妥当性・推定安定性をテストデータで検証する。

### 2.4 永続化

確認対象: `lib/library_store.dart`

設定読み込み時の例外処理が複数項目にまたがっている箇所や、保存完了を待たない更新がある。壊れた値が他の設定の読み込みを妨げないよう、項目別のデコードと検証を行う。

対応方針:
- 設定ごとの安全な decode と既定値への復帰。
- 保存処理の順序・失敗の扱いを整理する。
- プレイリスト、再生履歴、お気に入りの整合性テストを追加する。
- データ形式のバージョン管理と移行を検討する。
- 既存データの後方互換性を優先する。

### 2.5 ライフサイクルと購読

確認対象: `lib/player.dart`、`MainActivity.kt`

Stream 購読、タイマー、ネイティブリソースの生成・破棄について、所有者と終了条件を整理する。画面再生成、バックグラウンド再生、サービス終了、連続操作を重点的に検証する。

### 2.6 CI / テスト

確認した GitHub Actions 実行では Android の analyze、test、release APK build が成功している。一方、スクリーンショット系ジョブには失敗を成功扱いにし得る設定が見られるため、CI の判定を厳格化する前に意図を確認する。

対応方針:
- キュー・永続化・解析の Dart 単体テストを追加する。
- Kotlin の純粋ロジックを単体テストする。
- Android の権限・MediaStore・再生サービスは可能な範囲で instrumentation test を用意する。
- スクリーンショット検証の失敗を握りつぶさない。
- analyze、test、build の各結果を PR の必須チェックにする。

## 3. 改修時の品質ゲート

各変更は次の条件を満たしてから次へ進む。

- `dart format` による整形
- `flutter analyze` の新規警告・エラーなし
- 関連する `flutter test` の成功
- Android release build の成功
- 既存データとの互換性確認
- 変更内容とリスクをコミットメッセージまたは PR に記録

実機でしか確認できない項目は「未検証」と明記し、静的確認だけで完了扱いにしない。

## 4. 改修ロードマップ

| Phase | 内容 | 完了条件 |
|---|---|---|
| 0 | 初期監査・基準の記録 | 対象範囲と優先順位を文書化 |
| 1 | 再生キューの設計・テスト | キュー操作の順序と状態が一貫 |
| 2 | 権限・MediaStore | 最小権限で主要機能が動作 |
| 3 | BPM 解析 | 曲切り替え・失敗・重複要求が安全 |
| 4 | 永続化 | 壊れた項目から個別復旧できる |
| 5 | ライブラリ性能 | 大規模ライブラリの負荷を測定・改善 |
| 6 | UI/UX | 現行の視覚的方向性を保ち操作性を改善 |
| 7 | CI・実機検証 | 失敗が正しく検知される |
| 8 | 最終レビュー | 回帰・権限・性能・保守性を再評価 |

## 5. 監査上の制約

この文書は GitHub 上のソースを中心とした初期静的監査である。実機の Android バージョン別挙動、長時間再生、端末メーカー固有の省電力制御、巨大ライブラリの性能、音質・BPM 推定精度は未測定。これらは改修中のテストと実機検証で確認する。

## Follow-up implementation (2026-12-20)

The first source changes are committed on `refactor/android-quality-upgrade`:

- `lib/player.dart`: serialize asynchronous queue mutations so a refill cannot race a queue replacement or another structural queue operation. Failed refills retain their deferred songs for retry. Appending songs while a deferred tail exists now extends that tail, preserving logical queue order.
- `lib/beat.dart`: tag native BPM-analysis work with a generation number. Results from a previous track or after analysis is disabled are ignored; completion of an older task cannot clear the in-flight marker for a newer track.

Validation status:
- Source was re-fetched from the branch after the commits and the edited sections were inspected.
- GitHub Actions has not run for these commits. The current workflow is configured for pushes to `main` and manual dispatch, not pushes to this feature branch. Therefore Dart formatting, `flutter analyze`, `flutter test`, and Android release build remain unverified. Do not treat this milestone as build-validated.
