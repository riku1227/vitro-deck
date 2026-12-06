<div align="center">

<img src="assets/icon.png" width="128" alt="VitroDeck" />

# VitroDeck

**macOS 向けのウィンドウ単位フローティングタスクバー — Liquid Glass とホバープレビューで、開いているすべてのウィンドウにワンクリックで切り替え。**

*Based on [Tungsten Edge](https://github.com/moonbai-studio/tungsten-edge) · Licensed under GPL-3.0-or-later*

</div>

---

## VitroDeck とは

**VitroDeck** は、macOS 上でウィンドウ単位のワンクリック切替を実現する [Tungsten Edge](https://github.com/moonbai-studio/tungsten-edge) をベースにした独立フォークです。  
ネイティブ Swift 製の軽量なウィンドウ追跡基盤をそのまま活かしつつ、**全幅フローティングレイアウト**・**Liquid Glass マテリアル**・**ホバーウィンドウプレビュー** を追加しています。

---

## VitroDeck の拡張機能

拡張機能はすべて設定画面の **VitroDeck** タブから個別に ON/OFF・調整できます。

- **全幅フローティング＆中央揃えレイアウト**
  - 画面下端にわずかな余白を持たせたフローティングタスクバー。
  - アイコン・ウィンドウカードを画面中央基準で配置し、右端スロットに App Drawer トリガーを統合。
  - 左右マージン（8–16 pt）・下部マージン（6–12 pt）の調整に対応。
- **Liquid Glass マテリアル（macOS 26.0+）**
  - `NSGlassEffectView` を用いた光学屈折サーフェスに対応し、`Regular` / `Clear` スタイルを切り替え可能。
  - macOS 26 未満の環境では自動的に `NSVisualEffectView` へフォールバックします。
- **DockDoor 風ホバーウィンドウプレビュー**
  - タスクバー上のウィンドウカードにカーソルを合わせると、バー上方にプレビューカードを表示し、前面化・最小化・閉じる操作を直接行えます。
  - 設定から以下の 3 モードを切り替え可能：
    - **オフ**
    - **メタデータのみ**（画面収録権限不要）
    - **サムネイル付き**（macOS 14.0+、画面収録権限をオプトインで取得）
  - ホバー表示遅延（150–500 ms）や定期サムネイル更新の調整にも対応。

---

## ベースとなるタスクバー機能

- **ウィンドウ単位のカード表示** — 複数ウィンドウを持つアプリはウィンドウごとにカードを展開し、単一ウィンドウのアプリはコンパクトなアイコンとして表示。最小化・非表示・他 Space の状態も一目で判別可能。
- **ネイティブタブのスマート統合** — Finder や Ghostty のようにタブがウィンドウ扱いになるアプリでも、タブ切替でカードが分裂・ジャンプしない安定した表示を維持。
- **App Drawer ＆ ピン留めフォルダ** — あまり使わないアプリをドロワーに収納したり、フォルダをタスクバーにピン留めして Fan / Grid / List 形式で素早く閲覧可能。
- **マルチディスプレイ対応** — ポインター追従・特定画面固定・ディスプレイごとの独立タスクバー表示に対応。ディスプレイ間のドラッグ移動も可能。
- **エッジ自動非表示＆フルスクリーン対応** — `⌥⇧⌘D` で常時表示と自動非表示をトグル可能。ネイティブフルスクリーン遷移時のちらつきも抑止します。
- **マウスホイール反転** — トラックパッドには影響させず、外部マウスのホイール方向のみ反転するオプションを搭載。

---

## 動作環境・必要な権限

- **対象 OS**: macOS 12.0（Monterey）以降
  - サムネイル付きホバープレビュー: macOS 14.0（Sonoma）以降
  - Liquid Glass マテリアル: macOS 26.0 以降
- **アクセシビリティ権限（必須）**: ウィンドウ一覧の取得および前面化・最小化などの操作に使用します。初回起動時の案内に従い、`システム設定 → プライバシーとセキュリティ → アクセシビリティ` で **VitroDeck** を許可してください。
- **画面収録権限（任意）**: ホバープレビューで「サムネイル付き」を選択した場合のみオプトインで必要になります。

---

## ビルドと実行

### ビルド＆ハイジーン検証

```bash
./Scripts/fork_build_and_run.sh
```

ビルド後にそのまま起動する場合は `--run` を付けて実行します。

```bash
./Scripts/fork_build_and_run.sh --run
```

> **Tip:** 再ビルドのたびに macOS のアクセシビリティ権限がリセットされるのを防ぐには、ローカルのコード署名証明書を `FORK_SIGN_IDENTITY` に指定してビルドしてください。
> ```bash
> FORK_SIGN_IDENTITY="Your Signing Identity" ./Scripts/fork_build_and_run.sh --run
> ```

### テスト実行

```bash
swift test --package-path Packages/ForkKit
```

---

## Special Thanks & Credits

VitroDeck は以下の素晴らしいオープンソースプロジェクトのおかげで成り立っています。心から感謝いたします。

- **[Tungsten Edge](https://github.com/moonbai-studio/tungsten-edge)** by Moonbai Studio  
  本プロジェクトのフォーク元です。堅牢なウィンドウ識別・タスクバー基盤・ネイティブ macOS UI の土台を提供してくださっています。
- **[DockDoor](https://github.com/ejbills/DockDoor)**  
  ホバー時のウィンドウプレビュー機能（ポップアップカードによるプレビューとウィンドウ操作）の UI / UX のインスピレーション元です。

---

## ライセンス・商標について

- **ライセンス**: [GNU General Public License v3.0 or later](LICENSE)（`GPL-3.0-or-later`）
- **商標と独立フォーク表記**:  
  VitroDeck は [Tungsten Edge](https://github.com/moonbai-studio/tungsten-edge) のソースコードをベースにした独立・非公式のフォークであり、Moonbai Studio による公式ビルド・推奨・サポートではありません。  
  上流の [TRADEMARK.md](TRADEMARK.md) に従い、アプリ名・Bundle ID（`com.sorabana.vitro-deck`）・アプリアイコン・メニューバーアイコンをすべて独自のものへ置き換え、上流の自動更新フィード（Sparkle）は無効化しています。
