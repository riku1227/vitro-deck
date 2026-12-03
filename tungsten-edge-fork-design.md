# VitroDeck 設計書（Tungsten Edge カスタムフォーク / 実装・UI/UX 仕様）

- **アプリ名 / ブランド**: **VitroDeck**
- **リポジトリ名**: `vitro-deck`（フォーク元: [moonbai-studio/tungsten-edge](https://github.com/moonbai-studio/tungsten-edge)）
- **参照ベースライン上流 SHA**: `8e83530cf0ed4b4f024235946ac99a7f077fec7a`（クローン時の `upstream/master` HEAD を固定記録してベースライン検証する）
- **Bundle ID**: `com.sorabana.vitro-deck`（上流の TCC 権限・`UserDefaults` と完全分離）
- **作成・改訂日**: 2026-12-03（Rev 3: GPT-6.2-Astra 第2回レビュー Conditional Go 条件 6件すべて反映）
- **ライセンス**: GNU General Public License v3.0 or later (`GPL-3.0-or-later`)
- **商標制約**: `TRADEMARK.md` に従い、配布・公開時はアプリ名（「Tungsten Edge」「钨极」）・ロゴ・アイコン・Bundle ID・更新フィードをすべて **VitroDeck** 独自のものへ差し替える。一方、上流の著作権表示・GPL-3.0 ライセンス本文・事実に基づくフォーク元帰属表記は保持する。
- **対象 OS・配布範囲**:
  - **最低ビルド対象 OS**: macOS 12.0（上流プロジェクト設定に準拠）
  - **主検証環境**: ローカル macOS 27.2.1 / Xcode 27.2 / Swift 6.4.2（Apple Silicon arm64）、CI 上流互換環境 macOS 26 / Xcode 26
  - **機能別 OS 分岐**: Liquid Glass（`NSGlassEffectView`）は macOS 26.0+、ワンショットウィンドウ撮影（`SCScreenshotManager`）は macOS 14.0+ で有効化し、旧 OS にはフォールバックを提供する
  - **アーキテクチャ / 旧 OS 配布注意**: macOS 27 arm64 でのビルド・テスト成功だけでは Intel Mac や macOS 12–13 での実行互換を保証しないため、配布時は対象アーキテクチャ・OS での実機確認を別途行う
  - **署名・自動更新**: ローカル開発は固定署名アイデンティティ（再ビルド時の TCC リセット防止）。フォーク独自の Appcast / EdDSA 鍵を整備するまで **Sparkle の自動更新・手動更新チェックは完全無効化** する

---

## 1. コンセプトとゴール

### 1.1 目指すプロダクト像
macOS 上で「ウィンドウ単位のワンクリック切替」を実現する Tungsten Edge の堅牢なウィンドウ追跡基盤を土台に、以下の2大拡張機能を **「設定画面から個別に ON/OFF・調整できる追加機能」** として統合する。

1. **全幅フローティング＋中央揃えレイアウト ＆ macOS 26+ Liquid Glass マテリアル**
   - 画面下端に左右・下部のわずかな余白を持たせた全幅フローティングタスクバー。
   - アプリアイコン／ウィンドウカードを画面中央基準で配置し、右端スロットに App Drawer トリガーを統合する。
   - macOS 26+ では `NSGlassEffectView` を用いた光学屈折サーフェスを単一オーナーで描画し、設定画面から ON/OFF・スタイル（`.regular` / `.clear`）を切り替えられる（macOS 26 未満は `NSVisualEffectView` へフォールバック）。
2. **DockDoor 風ホバーウィンドウプレビュー**
   - タスクバー上のウィンドウカードにカーソルを合わせると、バー上方に独立パネルでプレビューカード（メタデータ＋任意サムネイル＋前面化／最小化／閉じる操作）を表示する。
   - 設定画面から **「オフ」「メタデータのみ（権限不要）」「サムネイル付き（画面収録権限をオプトイン取得）」** の3モードを切り替えられる。

### 1.2 最優先の非機能要件：低摩擦な上流追従
- `upstream/master` のバグ修正・macOS 新バージョン対応を定期的に `git rebase` で取り込める構造を維持する。
- **依存方向は厳格に `App → ForkKit` の一方向** とし、フォーク固有のドメインロジック・UI コンポーネント・状態機械・ローカライズ・テストを `Packages/ForkKit` へ隔離する。
- 上流の品質ゲート（全 XCTest スイート、`Scripts/check_localization.py`、`Scripts/check_debug_switches.py`、`Scripts/check_availability_warnings.py`）を **上流スクリプト無改変のまま全パス** させる。

---

## 2. 上流追従・隔離アーキテクチャ

### 2.1 ディレクトリ構成（新規追加分）

```text
.
├── Packages/
│   └── ForkKit/                      # フォーク固有ロジック・UI・テスト・ローカライズを隔離
│       ├── Package.swift             # swift-tools-version: 6.0, platforms: [.macOS(.v12)]
│       ├── Sources/ForkKit/
│       │   ├── Settings/             # ForkFeatureSettings, ForkSettingsStore, ForkSettingsView
│       │   ├── Contracts/            # 公開値型モデル・アクション・@MainActor ホスト契約（Sendable）
│       │   ├── Layout/               # TaskbarGeometryPolicy, DrawerAnchorPolicy, FloatingCenteredStripView
│       │   ├── Glass/                # GlassSurfaceContainer, GlassAppearancePolicy
│       │   ├── Preview/              # HoverPreviewStateMachine, SafeTrianglePolicy,
│       │   │                         # PreviewPanelController, WindowCaptureProvider,
│       │   │                         # SCScreenshotCaptureAdapter, ThumbnailCache, HoverPreviewCardView
│       │   └── Resources/            # Localizable.xcstrings（defaultLocalization: "en", en/ja 必須）
│       └── Tests/ForkKitTests/       # 幾何計算・状態遷移・競合優先度・キャッシュ上限・世代検証の単体テスト
├── App/
│   └── ForkBridge/                   # 上流内部型 ↔ ForkKit 公開契約をつなぐ薄いアプリ側アダプタ群
├── Fork/
│   ├── Config/
│   │   ├── Fork.xcconfig             # PRODUCT_BUNDLE_IDENTIFIER=com.sorabana.vitro-deck 等
│   │   └── Info.plist                # フォーク専用 Info.plist（Sparkle 無効化・画面収録説明文含む）
│   ├── Resources/
│   │   └── InfoPlist.xcstrings       # ローカライズ済み表示名（VitroDeck）
│   └── Assets/
│       └── Fork.xcassets/            # 独自 AppIcon（ForkAppIcon、TRADEMARK.md 対応）
├── Scripts/
│   ├── fork_build_and_run.sh         # 固定証明書署名ビルド＆.app ブランド検査＆起動
│   └── check_fork_hygiene.py         # ForkKit ローカライズ検査 + ビルド済み .app ブランド/Sparkle 検査
└── .github/workflows/
    ├── fork-ci.yml                   # 上流互換テスト(macos-26) + ForkKitテスト + hygiene検査
    └── upstream-drift-check.yml      # fork/main を既定ブランチとした毎日 rebase + テストドライラン
```

### 2.2 依存境界とライフサイクル接続（一方向 `App → ForkKit`）
SwiftPM パッケージである `ForkKit` はアプリターゲットの `internal` 型（`AppDelegate`、`TaskbarScreenOrchestrator`、`PanelCoordinator`、`DockStripView`、各種 Store）を直接参照できない。また上流では `AppDelegate` が `TaskbarScreenOrchestrator?` を保持し、Accessibility（AX）権限の許可・剥奪やディスプレイ着脱に応じて画面単位の `PanelCoordinator` が動的に生成・破棄される。

したがって以下を確定仕様とする。
- **一方向依存**: `ForkKit` は値型スナップショット（`Sendable`）、純粋ポリシー、アクションコールバック、`@MainActor` ホストプロトコル／UI ビューのみを公開する。
- **アプリ側ブリッジ（`App/ForkBridge/`）**: 上流の `TaskbarScreenOrchestrator`・`PanelCoordinator`・`DockStripView`・設定画面と `ForkKit` を接続する薄いアダプタをアプリターゲット内に配置する。
- **画面・AX ライフサイクル連動**: 起動末尾の一度きりの接続ではなく、**画面ごとの `PanelCoordinator` 生成時に attach、破棄・AX 停止・画面切断時に detach** し、タイマー・撮影タスク・Hover Lease・プレビューパネルを確実に解放する。なお単一プレビューパネルは所有画面 ID (`ownerScreenID`) で保護し、**画面 A の遅延 detach がすでに画面 B へ移ったプレビューパネルや Hover Lease を誤解放しない** ことを結合テストで保証する。
- **上流ファイル変更量の目安**: 上流既存ファイルへの変更は最小 Seam に留める（「10ファイル以内 / 150行以内」は完了条件ではなく保守性の計測指標とする）。

### 2.3 SwiftPM 結線・Swift 言語モード・並行性境界
- 上流プロジェクトは `app`・`window-lab`・`tests` の3ターゲットを持ち、`SWIFT_VERSION = 5.0` を採用している。
- `Packages/ForkKit/Package.swift` は `swift-tools-version: 6.0`（Xcode 26 / 27.2 両対応）、`platforms: [.macOS(.v12)]` とする。
- `import ForkKit` を行うソースをコンパイルする **すべてのターゲット（アプリ本体・ユニットテスト・該当時は `window-lab`）** に `ForkKit` プロダクト依存を追加する。
- **並行性規律**:
  - AppKit / SwiftUI / `PreviewPanelController` / `HoverPreviewStateMachine` の外部入口は `@MainActor`。
  - ウィンドウ撮影（`SCScreenshotCaptureAdapter`）と LRU キャッシュ（`ThumbnailCache`）は専用の `actor` または `@MainActor` 所有としてデータ競合を排除する。
  - `App ↔ ForkKit` 境界を跨ぐデータ型（ウィンドウ識別子、ジオメトリ、設定値、プレビュー要求）はすべて `Sendable` な値型とする。

### 2.4 リブランド・プロジェクト設定・ゲート隔離ルール

| ホットスポット | 隔離・回避ルール |
| :--- | :--- |
| `project.pbxproj` | Debug / Release 両構成の直接指定（`PRODUCT_BUNDLE_IDENTIFIER`、`ASSETCATALOG_COMPILER_APPICON_NAME`、`INFOPLIST_FILE` 等）を `Fork.xcconfig` 参照へ変数化し、上流設定による上書きを防ぐ。新規コードは原則 `Packages/ForkKit` へ置き、`pbxproj` へのファイル追加は `App/ForkBridge/` と `Fork/` の最小限に固定する。 |
| `Info.plist` & `InfoPlist.xcstrings` | 上流は `GENERATE_INFOPLIST_FILE = NO` で静的 `Resources/Info.plist` と `Resources/InfoPlist.xcstrings` を使う。フォークでは `Fork/Config/Info.plist` と `Fork/Resources/InfoPlist.xcstrings`（表示名 `VitroDeck`、`NSScreenCaptureUsageDescription` 追加、Sparkle の `SUFeedURL` / `SUPublicEDKey` 削除、`SUEnableAutomaticChecks = NO`、`SUAutomaticallyUpdate = NO`）を適用する。 |
| Sparkle 更新無効化 | フォーク独自の更新基盤ができるまで、`AppDelegate` からの `updateService.start()` 呼び出しを抑止し、手動「アップデートを確認」からも `SparkleUpdateService`（`startingUpdater: true`）が生成されない仕様とする（設定／メニュー側も無効化または非表示）。 |
| ローカライズ（`check_localization.py`） | 上流スクリプトは **16ロケール** を検査対象とする（対象は `Resources/InfoPlist.xcstrings`）。上流側ディレクトリにフォーク固有の `String(localized:)` を増やさず、フォーク文字列は `ForkKit` の `Localizable.xcstrings`（`defaultLocalization: "en"`, `.process("Resources")`, `Bundle.module`）へ閉じる。アプリ内の手動言語選択がある場合はブリッジ経由で `ForkKit` の参照ロケールを同期し、`Scripts/check_fork_hygiene.py` で `ForkKit` 側の `en` / `ja` 網羅および **ビルド済み `.app`（Debug / Release）の全16ロケール表示名** を検証する。 |
| デバッグスイッチ（`check_debug_switches.py`） | フォーク独自の環境変数は **`FORK_*`** プレフィックスに統一し、上流 `DOCK_*` 登録検査と分離する（`FORK_*` の一覧は `ForkKit` 内の単一レジストリで管理）。 |
| 初回起動前 `.app` 検査ゲート | 初回起動前にビルド済み `.app`（`TARGET_BUILD_DIR` と `FULL_PRODUCT_NAME` から解決）に対し、`CFBundleIdentifier == com.sorabana.vitro-deck`、上流16ロケールすべての表示名が `VitroDeck`、アイコン差し替え、Sparkle 上流フィード不在・更新器未起動、メニュー／設定からの商標文字列（`Tungsten Edge` / `钨极`）非混入を自動検査する。 |

---

## 3. UI/UX デザイン仕様 & 設定画面コントロール

本セクションは VitroDeck のビジュアル・インタラクション・設定 UI の規範仕様とする。

### 3.1 機能トグル設計（設定画面「VitroDeck 拡張機能」セクション）
すべての新機能は Tungsten Edge の既存設定を壊さず、設定画面に追加する **「VitroDeck 拡張」セクション（またはタブ）** から個別に制御できる。全トグルを OFF にするとクラシックな Tungsten Edge と同等の挙動へ即座に戻る。

| 設定項目 | キー（`UserDefaults`） | 型・選択肢 | デフォルト値 | 挙動・備考 |
| :--- | :--- | :--- | :--- | :--- |
| **全幅フローティングバー** | `fork.layout.fullWidthFloatingEnabled` | `Bool` | `true` | ON: 全幅フローティング＋中央揃え＋右端統合 App Drawer。OFF: 上流クラシックピル＋独立カプセルへ復帰。 |
| **左右マージン** | `fork.layout.horizontalMargin` | `Double` (`8...16pt`) | `10pt` | 全幅モード ON 時のみ有効。 |
| **下端マージン** | `fork.layout.bottomMargin` | `Double` (`6...12pt`) | `8pt` | 全幅モード ON 時のみ有効。最大化ウィンドウ予約高さへ連動。 |
| **Liquid Glass マテリアル** | `fork.glass.liquidGlassEnabled` | `Bool` | `true`（macOS 26+） | macOS 26+ のみ選択可能（26 未満は無効表示＋フォールバック説明）。OFF 時は `NSVisualEffectView` を使用。 |
| **Glass スタイル** | `fork.glass.style` | `regular` / `clear` | `regular` | `.clear` 選択時はテキスト・バッジ保護用のコントラストスクリムを自動有効化。 |
| **ホバーウィンドウプレビュー** | `fork.preview.mode` | `off` / `metadataOnly` / `thumbnail` | `metadataOnly` | **初回起動時に Screen Recording 権限を要求しない** ため、既定値は `metadataOnly`。`thumbnail` は macOS 14+ のみ選択可能（12–13 は説明付きで非活性）。 |
| **プレビュー表示遅延** | `fork.preview.openDelayMs` | `Int` (`150...500ms`) | `280ms` | すでにプレビュー表示中の横移動は即時切替（セーフティトライアングル有効時を除く）。 |
| **プレビュー表示中の定期更新** | `fork.preview.periodicRefreshEnabled` | `Bool` | `false` | `thumbnail` モード時のみ有効。OFF: ホバー時ワンショット静止画。ON: 表示中のみ `1.5s` 間隔で再撮影（非表示・権限喪失で即時停止）。 |
| **画面収録権限アクション** | （アクションUI） | 状態バッジ + ボタン | — | 未許可時は「画面収録の権限をリクエスト」（`CGRequestScreenCaptureAccess()` を明示操作で1回呼ぶ）と「システム設定を開く」を表示。設定画面アクティブ復帰時に状態を再評価。 |

#### 権限・OS 別の機能可用性マトリクス

| 状態 | 全幅＋中央揃え | Liquid Glass | プレビュー（メタデータ） | プレビュー（サムネイル） | カード内操作（前面化/最小化/閉じる） |
| :--- | :--- | :--- | :--- | :--- | :--- |
| macOS 26+ / AX 許可 / 画面収録 許可 | 可 | 可 | 可 | 可 | 可 |
| macOS 26+ / AX 許可 / 画面収録 未許可 | 可 | 可 | 可 | 自動降格（メタデータのみ＋設定導線） | 可 |
| macOS 14–25 / AX 許可 / 画面収録 許可 | 可 | 不可（VisualEffect） | 可 | 可 | 可 |
| macOS 14–25 / AX 許可 / 画面収録 未許可 | 可 | 不可（VisualEffect） | 可 | 自動降格（メタデータのみ＋設定導線） | 可 |
| macOS 12–13 / AX 許可 | 可 | 不可（VisualEffect） | 可 | 不可（メタデータのみ） | 可 |
| AX 権限喪失（全 OS） | タスクバー停止 | タスクバー停止 | 停止・パネル破棄 | 停止・キャッシュ破棄 | 不可（無効化） |

### 3.2 全幅フローティング＋中央揃えバーのビジュアル仕様
- **3ゾーン構造**:
  - **左ゾーン（Optional）**: 既存の Pinned Folders / Shelf 等の左端要素（幅 0pt の場合は消費なし）。
  - **中央ゾーン（Primary）**: ウィンドウカード・アプリアイコン列。コンテンツ幅が可用幅未満のときは **画面水平中央** を基準に配置し、左または右ゾーンと衝突する幅に達した時点で「左右ゾーンを除いた可用領域の中央」へ滑らかにクランプする。可用幅を超えた場合は先頭アラインの水平スクロールへ遷移し、左右端 `16pt` の透過フェードマスクを適用する。
  - **右ゾーン（Integrated App Drawer Slot）**: 全幅モード時は独立カプセルを作らず、バー右端に `1pt` の繊細な縦区切り線（`primary.opacity(0.14)`、高さ `barHeight * 0.45`）を挟んで App Drawer トリガーボタンを統合配置する（Windows 11 システムトレイ相当の位置関係）。
- **ジオメトリ・トークン**:
  - 外側角丸: `outerRadius = min(16, min(barHeight * 0.35, barHeight / 2))`
  - バー内側パディング: 水平 `8pt`、垂直 `max(4, barHeight * 0.10)`
  - 内側カード角丸（同心円則）: `innerRadius = max(4, outerRadius - verticalPadding)`
  - アイテム間スペーシング: `4pt`（コンパクト時）〜 `6pt`（通常時）
  - 内部アイテムのホバー／選択ハイライトには `NSGlassEffectView` をネストせず、軽量な半透明レイヤー（`primary.opacity(0.08)` / 選択時 `accentColor.opacity(0.18)` + `0.5pt` ハイライト枠）のみ使用する。
  - `.clear` スタイル選択時は、テキスト・バッジ背後に `Color.black.opacity(0.28)`（ライト外観時は `Color.white.opacity(0.55)`）の保護ピルまたは微弱ドロップシャドウ（`radius: 2, y: 1`）を適用し、白壁紙・白ウィンドウ上でも可読性を確保する。

### 3.3 ホバーウィンドウプレビューカードのビジュアル仕様
- **配置と分離**:
  - バー上端から **`gap = 10pt`（下限 `8pt`）** 上方へ非重複配置し、Glass-on-Glass を回避する。
  - 画面左右端から **`8pt`** の安全余白を残して水平クランプする。
- **カードサイズ・構成**:
  - **サムネイル付きカード**: 幅 `260pt`、高さ可変（サムネイル枠 `244 × 148pt`、`16:10` 基準でアスペクト比維持フィット、角丸 `8pt`）＋ヘッダー `32pt`＋フッター操作バー `28pt`（外枠角丸 `14pt`、内側パディング `8pt`）。
  - **メタデータのみ（コンパクト）カード**: 幅 `252pt`、高さ `84pt` 前後。アプリアイコン `24pt`、ウィンドウタイトル（最大2行）、アプリ名＋状態ピル（確認済みの「最小化中」「別デスクトップ」のみ表示）、下部操作ボタン列。
  - **ヘッダー**: アプリアイコン `16pt` + ウィンドウタイトル（1行省略、Tooltip で全文）+ 状態バッジ（必要な場合のみ）。
  - **アクションボタン列（非キー操作）**:
    - 「前面化（表示）」「最小化」「閉じる」の3ボタン（SF Symbols: `macwindow`, `minus`, `xmark`、ヒット領域 `24×24pt` 以上）。
    - 「閉じる」ボタンはホバー時のみ控えめなレッドティント（`Color.red.opacity(0.18)` 背景 + `Color.red` アイコン）を表示し、誤クリックを抑止する。
    - 対象が最小化不可／閉じられない場合は該当ボタンを非活性化する。
- **モーション & アクセシビリティ**:
  - 通常時: 表示 `140ms easeOut`（`scale: 0.97 -> 1.0`, `opacity: 0 -> 1`）、横スライド切替 `100ms easeOut`、消去 `100ms easeIn`。
  - `Reduce Motion` 有効時: スケール・スライド移動を無効化し、クロスフェードまたは即時切替のみとする。
  - `Reduce Transparency` / `Increase Contrast` 有効時: バー・プレビューともに不透明システムサーフェス（`.windowBackgroundColor` + `1pt` `.separatorColor` 枠線）へ動的切替する。
  - **キーボード・VoiceOver**:
    - プレビューカード内の各要素に明確な `accessibilityLabel`（例:「<ウィンドウ名> を前面に表示」「<ウィンドウ名> を最小化」「<ウィンドウ名> を閉じる」）を付与する。
    - **キーボードからの入口・フォーカス動線**: タスクバー上の対象アイテムがキーボード／VoiceOver フォーカスを持つ状態で、明示操作（`↑` / `Space` / VoiceOver カスタムアクション「プレビューを表示」）によりプレビューをキーボード対話モードで開く。開いた直後の初期フォーカスは「前面に表示」ボタン（または先頭アクション）へ移動し、`Tab` / 矢印キーでボタン間を移動できる。`Esc` キーでプレビューを閉じた際は、フォーカスを元のタスクバーアイテムへ復帰させる。
    - 一方、他アプリで入力中にポインタホバーしただけの通常プレビューは非キー（`.nonactivatingPanel`）を維持し、他アプリのキーフォーカスを奪わない（「前面化」実行時を除く）。両者（非キーホバーとキーボード対話）は個別に検証する。

---

## 4. 機能設計①：全幅フローティング＋中央揃え＋Liquid Glass

### 4.1 既存 Liquid Glass 構造との統合と単一サーフェスオーナー
上流は入力透過の背景パネル `dockGlassBackgroundPanel`、コンテンツ用 `dockPanel`、`ManualPanelHost` を組み合わせ、さらに `relayout()` が `fittingSize.width` から影の余白を引いて幅を算出している。ここに単純に新しい `NSGlassEffectView` を足すと二重描画や幅の循環振動が起きる。

そのため全幅モードでは以下を確定仕様とする。
- **単一サーフェスオーナーと 4組み合わせ（全幅 × Liquid Glass）の確定仕様**:
  - `Reduce Transparency` または `Increase Contrast` 有効時は、4組み合わせのどれであっても **不透明システムサーフェス（`.windowBackgroundColor` + `1pt` 枠線）を最優先** とする。
  - **全幅 ON × Glass ON（macOS 26+）**: 独立 `dockGlassBackgroundPanel` を非表示（未生成）にし、`dockPanel` 自身が単一ルート `NSGlassEffectView`（`glassView.contentView = hostingView`）を所有する。
  - **全幅 ON × Glass OFF（または macOS 12–25）**: 独立 `dockGlassBackgroundPanel` を非表示にし、`dockPanel` が `NSVisualEffectView`（`.hudWindow`）を所有する。
  - **全幅 OFF × Glass ON（macOS 26+）**: 上流クラシックピル＋独立カプセル構成をそのまま使用する。
  - **全幅 OFF × Glass OFF（または macOS 12–25）**: 上流クラシックピル＋独立カプセル構成において、上流の Glass 背景（`dockGlassBackgroundPanel` / `NSGlassEffectView`）を無効化し `NSVisualEffectView` へフォールバックさせる。
  - 実行中の4組み合わせ切替および `Reduce Transparency` 切替時に、旧 `dockGlassBackgroundPanel` が残存・二重描画されないことを結合テストおよび実機確認で保証する。
- **ルートサーフェス（`GlassSurfaceContainer`）**:
  - **macOS 26.0+ かつ `liquidGlassEnabled == true` かつ非 Reduce Transparency**: `NSGlassEffectView` をルートサーフェスとし、必ず **`glassView.contentView = hostingView`** に設定する（`addSubview` で背面配置しない）。`style` は設定に従い `.regular` / `.clear` を適用し、非キー `.nonactivatingPanel` 時の視認性を低アルファ `tintColor` で調整する。`panel.hasShadow` はガラス内蔵シャドウと二重化しないよう実機確認のうえ制御する。
  - **macOS 12–25 または `liquidGlassEnabled == false`**: `NSVisualEffectView`（`material = .hudWindow`, `blendingMode = .behindWindow`, `state = .active`, `cornerRadius = outerRadius`, `masksToBounds = true`）。
  - **Reduce Transparency / Increase Contrast**: 不透明システムサーフェス（`.windowBackgroundColor` + `1pt` 枠線）。
- **幅計算の循環遮断**:
  - `dockPanel` の外枠フレームは `TaskbarGeometryPolicy` が **`screen.frame` / `visibleFrame` から一方向に決定** する（`fittingSize.width` へ依存しない）。
  - macOS 13+ では `hostingView.sizingOptions = []` を設定し、SwiftUI の intrinsic size が `NSPanel` 幅を押し戻す現象を防ぐ。
  - 中央揃え vs. 水平スクロールの判定に使う自然コンテンツ幅は、パネル外枠ではなく **内側のカード列コンテンツ自身の計測値** から独立に算出する。

### 4.2 App Drawer 統合と `capsulePanel` 非依存化
上流の `presentInitialPanels()` と `layoutPanels(...)` は `dockPanel` と `capsulePanel` の双方が存在することを `guard` している。
- **統合アンカー抽象（`DrawerAnchor`）**:
  - クラシックモード: `capsulePanel.frame` を返す。
  - 全幅モード: `dockPanel` 右端の統合 App Drawer スロットの **画面グローバル座標（`NSRect`）** を返す。
- `presentInitialPanels()`・`layoutPanels(...)`・Drawer ポップアップ開閉・外部ファイルドロップ・ドラッグでの出し入れのすべてをこの `DrawerAnchor` 経由に統一し、全幅モードでは `capsulePanel` を非表示／不要として `guard` を通過させる。
- **循環依存の禁止**: 必ず §4.1 の手順で `dockPanel` の外枠フレームを画面ジオメトリから先に確定させ、その確定済み `dockPanel.frame` から右端スロットの `DrawerAnchor` 座標を導出する（初回バー表示がスロット座標を待つ循環を作らない）。
- **最初の結合検証条件**: 全幅モードで独立カプセルを表示せず、起動直後からバーが描画され、右端スロットから App Drawer を開閉できること。

### 4.3 ジオメトリ・最大化ウィンドウ回避・クリック透過境界
- **可視面・外枠・予約境界の分離**:
  - バーのパネル外枠は「可視ガラス板の矩形」と一致させ（余分な透明影パディングをパネル外枠に含めない）、左右 `horizontalMargin` と下端 `bottomMargin` の外側余白は **完全にパネル外（＝背後のデスクトップ／アプリへ自然にクリック透過）** とする。
  - バー内部のガラス板上の空き領域（中央アイテム列の左右スペース）はタスクバー領域として扱い、バーのコンテキストメニューやファイルドロップ先として機能させる（背後のアプリを誤クリックしない）。
- **最大化ウィンドウ回避（`windowLiftAvoidanceContext()`）**:
  - 既存の `bottomGap`・影余白・`bottomMargin` を重複加算しない。
  - 予約境界を **「その画面に表示されている可視バー上端の Y 座標 + clearance」** と一意に定義する。
  - 上流と同様、Auto-hide で非表示の間は予約を返さず、リサイズドラッグ中は高さを固定する。侵入／離脱には `4–6pt` のヒステリシスを設けて点滅（chatter）を防ぐ。
- **マルチディスプレイ・ネイティブ Dock 共存**:
  - ネイティブ macOS Dock が常時表示されている辺では `screen.visibleFrame` を基準に重なりを回避し、非表示時は `screen.frame` を基準に `bottomMargin` を適用する。
  - 縦置き・異スケール・負座標・ノッチ付きディスプレイごとに独立計算し、ポインタ追従モードおよび全画面個別表示モードの双方で整合性をテストする。

---

## 5. 機能設計②：DockDoor 風ホバーウィンドウプレビュー

### 5.1 プレビュー対象アイテムの仕様（対象別マトリクス）

| タスクバーアイテム種別 | ホバープレビュー表示 | 表示内容 | 可能アクション | 既存ツールチップ |
| :--- | :--- | :--- | :--- | :--- |
| **単一実在ウィンドウカード** | **表示（フル対応）** | サムネイル（設定＆権限あり時）＋タイトル＋アプリ名＋確認済み状態バッジ | 前面化・最小化・閉じる | プレビュー有効時は抑止 |
| **複数ウィンドウ集約アイコン / タブ統合カード** | **表示（メタデータリスト）** | v1: アプリ名＋ウィンドウ件数＋代表タイトル（最大3件リスト）※v2で横並びマルチサムネイル拡張可 | クリックで前面化 / 個別選択 | プレビュー有効時は抑止 |
| **未起動のピン留めアプリ** | **非表示（既存維持）** | プレビューパネルを出さない | 通常クリックで起動 | **上流ツールチップを維持** |
| **Pinned Folders / Trash / App Drawer スロット** | **非表示（既存維持）** | プレビューパネルを出さない | 上流動作のまま | **上流ツールチップを維持** |

### 5.2 キャプチャ方式・厳密照合・世代ガード（`WindowCaptureProvider`）
- **macOS 14.0+（`SCScreenshotCaptureAdapter`）**:
  - `SCScreenshotManager.captureImage(contentFilter:configuration:)` + `SCContentFilter(desktopIndependentWindow:)` による **ワンショット静止画撮影**。
  - 既定はホバー時1回撮影。設定 `periodicRefreshEnabled == true` の場合のみ、プレビュー表示中に限って `1.5s` 間隔で再撮影し、非表示・権限喪失・別対象切替で即時停止する（録画インジケータの見え方は macOS 26 / 27 実機で観測項目とする）。
  - 同時撮影数は **最大 1（最新要求優先・古い要求はキャンセル）** に制限し、CPU/GPU ピークを抑える。
- **厳密なウィンドウ照合とレース防止**:
  - `SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)` の結果を 1–2 秒短期キャッシュしつつ、撮影前に必ず **`scWindow.windowID == target.windowID`（`CGWindowID`）かつ `scWindow.owningApplication?.processID == target.pid` かつ `frame.width > 1 && frame.height > 1`** を検証する。
  - `Task.cancel()` 後も開始済み撮影が完了するケースや、設定切替（例: `thumbnail → off → thumbnail`）による遅延完了に備え、設定変更・モード変更時に単調増加する `settingsGeneration`（要求世代）を更新し、**キャッシュ登録前および UI 反映前** に `(windowID, pid, trackerGeneration, hoverRequestGeneration, settingsGeneration, screenCaptureAuthState)` の全6項目を再照合する。1つでも不一致ならキャッシュ登録も UI 反映も行わず破棄する。
  - **最終 AX 要素までの厳密照合（Critical 契約）**: 上流 `AccessibilitySource` は `CGWindowID` でハンドル取得に失敗した場合、タイトルと矩形による `bestMatch` へフォールバックする実装を持つ。プレビュー経由の「前面化」「最小化」「閉じる」実行時はこの `bestMatch` フォールバックを**一切許可せず**、クリック時点の上流最新ターゲット解決に加えて、**最終 AX 要素の所有 PID および `CGWindowID` が対象と完全一致した場合のみ操作を実行**し、照合不能または AX 権限喪失時は即座に中止（他ウィンドウへの操作呼び出し 0 回）する。
  - **必須回帰テスト**: ①同一プロセスの同名ウィンドウ A/B で、A 撮影中に B へ移動 → A クローズ → A の遅延結果到着時に B へ誤画像が表示されないこと、②A のレコード解決後・AX 操作前に A を閉じた場合、同名・同位置の B に対する AX 操作呼び出しが **0 回** であること、③撮影中の `thumbnail → off → thumbnail` で旧世代の遅延結果がキャッシュ登録前・反映前の双方で棄却されること。
- **解像度制限と `32 MiB` 実費 LRU バジェット（`ThumbnailCache`）**:
  - 出力サイズをサムネイル表示実寸 × `backingScaleFactor`（長辺最大 `520px` 程度、16:10 なら `520×325px` ≒ 約 `0.65 MiB`）に制限する。
  - キャッシュ上限は **`32 MiB`（`33,554,432 bytes`）** とし、登録前に `cgImage.bytesPerRow * cgImage.height` の実費を加算して超過分を LRU 退避する。
  - キャッシュキーは `(windowID, pid, windowGeneration)` とする。
  - **即時パージ契機**: 対象ウィンドウクローズ（個別削除）、メモリプレッシャー（`DispatchSource.makeMemoryPressureSource`）、スリープ復帰、セッションロック（`NSWorkspace.sessionDidResignActiveNotification`）、画面収録権限剥奪、プレビューモード OFF / `metadataOnly` 変更（全削除）。
- **Last-Known-Good と誠実な状態表示**:
  - 「最小化中」「別デスクトップ」バッジは **上流のウィンドウ追跡状態から確認できた場合のみ** 表示する。撮影失敗のみを根拠に状態を推定しない。
  - 可視時に取得した同一世代のキャッシュがある場合は、薄いオーバーレイ付きで最終取得画像を表示する。キャッシュがない場合や撮影失敗時は、エラーを出さずコンパクトメタデータカードへ静かに縮退する。

### 5.3 プレビューパネルのライフサイクル・セーフティトライアングル・Hover Lease
- **所有とライフサイクル（単一アクティブパネル）**:
  - マルチディスプレイ環境でも同時表示するプレビューパネルは **最大1枚** とし、`PreviewPanelController` が `ownerScreenID`（現在の所有画面）を保持する。
  - `collectionBehavior` には安易に `.canJoinAllSpaces` を付けず（別 Space への画像持ち越し防止）、`.moveToActiveSpace`・`.fullScreenAuxiliary`・`.transient` を基本とする。
  - **一括リセット（パネル非表示・撮影キャンセル・タイマー停止・Hover Lease 解除）を発火するイベント**:
    - ディスプレイ接続・切断・解像度変更
    - アクティブ Space 変更（`NSWorkspace.activeSpaceDidChangeNotification`）
    - フルスクリーン遷移開始
    - タスクバー停止・AX 権限喪失・アプリ終了
- **状態遷移（`HoverPreviewStateMachine`）**:
  - Open Delay: 設定値（既定 `280ms`）。
  - 横スライド即時切替: すでに別アイテムのプレビュー表示中に隣接対象へホバーした場合は `0ms` で切替する。**ただしセーフティトライアングル猶予がアクティブな間は、トライアングル保護を即時切替より優先する。**
  - Close Grace: `150ms`。
- **セーフティトライアングル（`SafeTrianglePolicy`）とギャップ観測**:
  - 同一画面のグローバル座標系で、バーアイテム離脱直前座標 $P_0$ と **画面端クランプ後のプレビューパネル下辺左右端（水平 `+12pt` 余白付き）** が作る三角形を算出する。
  - バーとプレビュー間の `gap >= 8pt` の空白領域をカーソルが通過する間も座標を観測できるよう、**プレビュー表示中または Close Grace / Safe Triangle 有効期間中のみ** スコープ限定のマウス移動モニタ（`NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved)` + `addLocalMonitorForEvents`）を起動し、非表示時に必ず解除する。
  - 三角形内の保護上限時間は最大 `300ms`。

### 5.4 Screen Recording 権限のオプトイン設計と降格境界
- **初回起動・通常ホバーで絶対に権限要求しない**:
  - デフォルトモードは `metadataOnly` であり、`CGRequestScreenCaptureAccess()` も `SCShareableContent` も呼ばない。
  - 設定画面でユーザーが `thumbnail` を選択した時、未許可（`CGPreflightScreenCaptureAccess() == false`）であれば設定 UI 内に明示的な **「画面収録の権限をリクエスト」ボタン** と **「システム設定を開く」ボタン** を表示し、ボタン押下時のみ `CGRequestScreenCaptureAccess()` を1回呼ぶ。
- **モード `off` と権限失効の明確な分離**:
  - **`preview.mode == .off`（ユーザーによる機能 OFF）**: プレビューパネルを即時クローズし、Hover Lease・ポインタ監視・保留キャプチャをすべて解除、`settingsGeneration` を進め、キャッシュを全破棄して、対象アイテムの既存上流ツールチップを復帰させる（メタデータカードへ降格しない）。
  - **グローバル権限失効**（`preview.mode == .thumbnail` のまま `CGPreflightScreenCaptureAccess() == false`、または `SCStreamError.userDeclined`（`-3801`）等の権限拒否・剥奪）: 全保留キャプチャをキャンセル、キャッシュを全破棄し、`settingsGeneration` を進めた上で、全カードをメタデータのみへ自動降格する（無限リトライ禁止）。
  - **単一カード失敗**（対象ウィンドウの一時消失・最小化中の撮影不可等）: 当該カードのみメタデータ（または同一世代キャッシュ）へ縮退させ、他ウィンドウのサムネイル表示は継続する。

---

## 6. 既存 Tungsten Edge 機能との UX 衝突マトリクス・入力優先度

| 既存機能 | 衝突内容 | 確定仕様（イベント単位の優先順位） |
| :--- | :--- | :--- |
| **Auto-hide（自動非表示）** | バーから上のプレビューへ移動するとバー外判定で消える | **Hover Lease** を導入。カーソルが「バー領域」「プレビューパネル領域」「アクティブなセーフティトライアングル内」にある間は Auto-hide タイマーを停止。プレビュー終了・画面切替・AX 停止時に Lease を確実に解放する。 |
| **最大化ウィンドウ回避** | `bottomMargin` 分めり込み、または既存余白との二重加算 | 予約境界を「可視バー上端 + clearance」に一本化。Auto-hide 非表示中は予約なし、リサイズ中は高さ固定、侵入／離脱に `4–6pt` ヒステリシスを適用。 |
| **App Drawer** | 独立カプセル廃止で上流の `guard` が失敗・配置破綻 | `DrawerAnchor` 抽象を導入し、全幅モードでは右端スロット座標へ初回表示・再配置・開閉・外部ドロップを接続。クラシックモード時は既存カプセルをそのまま使用。 |
| **プレビュー内クリック vs. 他入力** | `pressedMouseButtons != 0` 一律抑止だと「閉じる」等のクリックが失敗する | **イベント単位で分離**: ①プレビューパネル内のポインタ押下・クリックは完了まで保持。②以下のイベント開始時のみ即時クローズ＆撮影キャンセル：カード並び替えドラッグ開始、外部ファイル `drag-enter`（Finder 発を含む `DockStripView+ExternalDrop` 経路）、バー高さリサイズ開始、App Drawer / Shelf / Pinned Folder / コンテキストメニューのオープン。 |
| **ドラッグ並び替え・画面間移動** | 中央揃えスロット幅変動による振動 | ドラッグ開始時にスロット境界をスナップショット固定し、ドロップ確定時のみ中央再計算。ドラッグ開始と同時にプレビューを閉じ、終了後に現在ポインタ位置を再ヒットテストする。 |
| **大量ウィンドウ時の横スクロール** | スクロール中にホバー対象が連続変化し撮影スパイク | スクロール開始〜慣性（momentum）終了後 `180ms` デバウンスまでプレビュー生成を抑止。停止後に現在ポインタ位置を再ヒットテストして必要時のみ表示。 |
| **既存「ホバー時にアプリ名表示」** | プレビューと重複表示 | **対象単位の排他**: プレビュー表示対象のアイテムかつプレビューモード != `off` の時のみ既存ツールチップを抑止。未起動ピン留め・フォルダ・Trash 等には既存ツールチップを維持する。 |

---

## 7. 実装ロードマップ・検証手順・CI 運用

### 7.1 段階的実装順序（検証可能な垂直スライス）
各フェーズで画面着脱・AX 再許可・上流テスト通過を確認し、パネル寿命の不具合と撮影の不具合を独立に切り分ける。

1. **Phase 0（ベースライン固定）**: `upstream/master`（固定 SHA）をクローンし、無変更状態で上流 XCTest および全3検証スクリプトのベースライン結果を取得する。
2. **Phase 1（`ForkKit` 結線＋リブランド＋`.app` 検査）**: 空の `Packages/ForkKit` をアプリ・テスト（・必要に応じ `window-lab`）へリンク、`Fork.xcconfig` / `Fork/Config/Info.plist` / `Fork/Resources/InfoPlist.xcstrings` / `Fork.xcassets` で `com.sorabana.vitro-deck` / `VitroDeck` / Sparkle 無効化を適用し、`Scripts/fork_build_and_run.sh` と `Scripts/check_fork_hygiene.py` でビルド・XCTest・`.app` 検査を通過させる。
3. **Phase 2（最小 Seam ＋ 設定画面トグル）**: `App/ForkBridge/` と最小 Seam を導入し、画面ごとの `PanelCoordinator` 生成・破棄に連動した attach/detach と、設定画面の「VitroDeck 拡張」セクション（全トグル OFF で上流 100% 互換）を実装する。
4. **Phase 3（全幅フローティング＋中央揃え＋統合 Drawer＋Liquid Glass）**: `TaskbarGeometryPolicy`、`DrawerAnchor`、`GlassSurfaceContainer`、`FloatingCenteredStripView` を実装し、単体テスト＋独立カプセルなし初回表示・Drawer 開閉・最大化回避・Reduce Transparency を検証する。
5. **Phase 4（ホバープレビュー基盤：メタデータのみ＋Safe Triangle＋Hover Lease）**: `HoverPreviewStateMachine`、`SafeTrianglePolicy`、`PreviewPanelController`、入力競合優先度、Hover Lease、キーボード／VoiceOver 対応を実装し、単体テスト＋結合テストを通過させる。
6. **Phase 5（オプトイン画面収録サムネイル＋32 MiB キャッシュ＋世代ガード）**: `SCScreenshotCaptureAdapter`、`ThumbnailCache`、設定画面の明示的権限リクエスト UI、同一プロセス同名ウィンドウ A/B 競合回帰テストを実装・検証する。
7. **Phase 6（CI ワークフロー整備）**: `fork-ci.yml` と `upstream-drift-check.yml` を追加する。

### 7.2 必須検証コマンド（各フェーズ完了時に実行）

```bash
# Phase 0〜全フェーズ共通: 上流 XCTest 全スイート＋ビルドログ採取（終了コード保持）
set -o pipefail
mkdir -p build
rm -rf build/DerivedData
xcodebuild test -project macos-dock-cc-v2.xcodeproj -scheme macos-dock-cc-v2 \
  -derivedDataPath build/DerivedData -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO \
  2>&1 | tee build/xcodebuild-test.log

# Phase 0〜全フェーズ共通: 上流品質ゲート（無改変のまま全3スクリプト通過）
python3 Scripts/check_localization.py
python3 Scripts/check_debug_switches.py
python3 Scripts/check_availability_warnings.py build/xcodebuild-test.log

# Phase 1〜: ForkKit 単体テスト（幾何計算・状態遷移・競合優先度・32 MiB LRU・世代ガード）
swift test --package-path Packages/ForkKit

# Phase 1〜: フォーク衛生・16ロケール表示名・Sparkle 無効化検査（TARGET_BUILD_DIR / FULL_PRODUCT_NAME 解決）
APP_PATH="$(xcodebuild -project macos-dock-cc-v2.xcodeproj -scheme macos-dock-cc-v2 -configuration Debug -derivedDataPath build/DerivedData -showBuildSettings | awk -F ' = ' '/TARGET_BUILD_DIR/{d=$2} /FULL_PRODUCT_NAME/{p=$2} END{print d "/" p}')"
python3 Scripts/check_fork_hygiene.py --app "$APP_PATH"
```

### 7.3 ブランチ運用 & GitHub Actions CI
- **`master`**: `upstream/master` の純粋ミラー（直接コミット禁止）。
- **`fork/main`**（**リポジトリの既定ブランチに設定** — GitHub Actions の `schedule` トリガーを有効化するため）: 関心事ごとのクリーンなコミットスタックを維持し、`rerere.enabled = true` を設定。
- **CI ジョブ構成**:
  1. `upstream-parity-tests`（PR/push、`macos-26` + Xcode 26）：上流 CI と同条件で XCTest・`ForkKit` テスト・上流3スクリプトを実行し、終了コードと `.xcresult` を保存。
  2. `fork-hygiene-and-brand-audit`（PR/push）：`ForkKit` ローカライズ検査、ビルド済み `.app` の ID (`com.sorabana.vitro-deck`) / 表示名 (`VitroDeck`) / Sparkle 無効化 / 商標非混入チェック、変更ファイル監査（`App/` `Core/` `Platform/` `UI/` `Resources/` `project.pbxproj` 全域を対象）。
  3. `upstream-drift-check`（毎日 `cron` on `fork/main`）：完全履歴と `upstream` を fetch し、一時ブランチ上で実際に `git rebase` とテストを実行。競合または失敗時は Issue を起票し、成功時も自動 force-push せず **メンテナ確認付き PR / 承認後に `fork/main` へ反映** する。

---

## 8. 受け入れ・エッジケースチェックリスト

### リブランド・署名・設定制御
- [ ] 初回起動前検査で `.app`（Debug / Release）の `CFBundleIdentifier == com.sorabana.vitro-deck`、全16ロケールの表示名 `VitroDeck`、独自アイコン、Sparkle 上流フィード不在および `updateService.start()` / 手動更新器未生成を確認した
- [ ] 固定署名アイデンティティ・固定配置先への2回連続インストールで Accessibility / Screen Recording 権限が維持される
- [ ] 設定画面の「VitroDeck 拡張」から全幅×Liquid Glass の4組み合わせを実行中に切替でき、Reduce Transparency / Increase Contrast 時は全組み合わせで不透明表示が優先される
- [ ] 配布バイナリの UI・メニュー・アイコン・設定に `Tungsten Edge` / `钨极` が残っておらず、かつ上流の著作権表示・GPL-3.0・帰属表記を保持している

### Full-Width Floating & Liquid Glass
- [ ] 独立カプセルなしで起動直後から全幅バーが表示され、右端スロットから App Drawer を開閉・外部ドロップできる
- [ ] 単一サーフェスオーナーにより `dockGlassBackgroundPanel` との二重描画がなく、`Reduce Transparency` 切替後に旧背景パネルが残らない
- [ ] `hostingView.sizingOptions = []`（macOS 13+）かつ外枠フレーム一方向計算により、アイコン増減時にパネル幅・ガラス縁が振動しない
- [ ] `NSGlassEffectView` の子要素を `contentView` に格納し、非キー `.nonactivatingPanel` 状態で明・暗・白背景の視認性を実機確認した
- [ ] マルチディスプレイ（縦置き・異スケール・負座標・ノッチ・ネイティブ Dock 常時表示）で各画面の幅・マージン・最大化回避境界（重複加算なし・ヒステリシス付き）が正しい
- [ ] バーとプレビュー／メニューが `gap >= 8pt` 分離され、Glass-on-Glass が起きない

### Hover Window Preview & Accessibility
- [ ] 初回起動時に **Screen Recording の TCC プロンプトが一切出ない**（既定は `metadataOnly`）
- [ ] 設定画面の明示ボタンから Screen Recording 許可を要求でき、`preview.mode == .off` ではパネル／Lease／監視を全解放、権限拒否・剥奪時は保留キャプチャとキャッシュを全破棄してメタデータカードへ自動降格する（無限リトライなし）
- [ ] 同一プロセスの同名ウィンドウ A/B で、①A 撮影中に B へ移動 → A クローズ → A の遅延結果到着で誤表示なし、②A のレコード解決後・AX 操作前に A クローズ時に B への AX 操作呼び出しが **0 回**、③撮影中の `thumbnail → off → thumbnail` で旧世代結果がキャッシュ登録前・反映前に棄却される
- [ ] 画面 A の遅延 detach が、すでに画面 B へ移ったプレビューパネルや Hover Lease を誤解放しない
- [ ] 最小化・別 Space バッジは上流追跡情報で確認できた場合のみ表示し、撮影失敗から推定しない
- [ ] `32 MiB` 上限が `bytesPerRow * height` 実費で登録前退避され、クローズ・メモリプレッシャー・スリープ・ロック・権限喪失で解放される
- [ ] プレビュー上の「閉じる」「最小化」「前面化」クリックが正常完了し（`pressedMouseButtons` 誤クローズなし）、並べ替え・外部ドラッグ・リサイズ・Drawer/メニュー・横スクロール中は抑止／クローズされる
- [ ] バーからプレビューへの斜め移動でポストクランプ下辺ベースのセーフティトライアングルと `gap` 越しポインタ監視、Hover Lease が機能し、画面切断・Space 遷移・AX 停止時に一括解放される
- [ ] VoiceOver で対象名と操作を識別でき、タスクバーからのキーボード明示操作でプレビューを開き、初期フォーカス移動・操作・`Esc` による元アイテムへのフォーカス復帰ができる一方、他アプリ入力中のポインタホバーではキーフォーカスを奪わないことを個別に確認した
