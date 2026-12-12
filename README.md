# PlumeShift

Discord Phoenix のアカウントをキーで切り替え、別のアカウントでチャット中も元の配信を見続けるためのデスクトップアプリです。Discord 内の設定とメッセージ履歴には [Sunbird](https://github.com/sunbird-tools/sunbird) を使用します。

[プレビュー版をダウンロード](https://github.com/senkkag/PlumeShift/releases) · [ビルド状況](https://github.com/senkkag/PlumeShift/actions)

## 対応状況

| | macOS 14 以降・Apple Silicon | Windows 11 x64 |
|---|---|---|
| アカウントの番号指定・前後移動 | Canary Phoenix 2.0.101368 で確認 | 実験版 |
| 通話アカウントへの復帰・純正 PiP の維持 | 日本語 UI で確認 | 実験版 |
| Discord 内の設定・履歴 | Sunbird 0.8.1 模擬環境で確認 | 同じ WASM を同梱、実機未確認 |
| 追加プロフィール | Canary で別データ領域の起動を確認 | 実験版 |
| ウィンドウのミラー・静止画固定 | 対応 | 未対応 |

Windows はビルドと基本的な自己テストを対象にしています。実際の Windows 版 Phoenix との連携は未検証です。Discord のバージョンや表示言語によってボタンを認識できないことがあります。

## はじめに

1. [Releases](https://github.com/senkkag/PlumeShift/releases) から OS 用の ZIP を展開します。macOS は PlumeShift.app をアプリケーションに移動し、Windows は PlumeShift.exe を開きます。Apple の公証と Windows の署名はありません。Windows では先に対応する Discord Phoenix をインストールしてください。
2. 通話や配信を終えて Discord を終了し、PlumeShift の **パッチを適用** を選びます。設定と履歴の 2 本が一緒に入ります。未導入の場合、Mac では公式 Sunbird インストーラーで推奨版を選びます（Node.js または brotli が必要）。Windows では確認後に公式ランチャーをダウンロードして SHA-256 を照合し、起動します。
3. **Sunbird から Discord を起動**します。Mac は別コピーへの再ログインを求められる場合があります。**ユーザー設定 → Sunbird → Plugins** で **PlumeShift** を開き、切替・配信・プロフィールをオン／オフします。独立した PlumeShift サイドバー項目はありません。履歴は **PlumeShift Logger** で管理します。
4. デスクトップ操作には PlumeShift を起動しておきます。Mac では「プライバシーとセキュリティ」でアクセシビリティと入力監視を許可し PlumeShift を再起動します。Windows は Discord と同じ通常権限で実行します。

再適用はメニューバーまたは通知領域の「Discord にパッチを適用…」から行います。設定は Sunbird からデスクトップへ一方向に反映します。プラグイン全体を無効にしても直前のデスクトップ設定は残ります。個々の機能をオフにするか PlumeShift を終了してください。従来の「設定・プラグイン」も利用できます。パッチが行うのは Sunbird の plugins フォルダへの配置です。公式 Canary 単体では設定項目が出ません。

設定画面の上に重なるボタンは廃止しました。Mac はメニューバーの鳥アイコン →「設定・プラグイン…」、Windows は通知領域 →「設定・プラグイン」からも開けます。[Sunbird 本体向けの専用メニュー差分](plugins/sidebar/) は開発版です。

### 追加プロフィール

メニューバーまたは通知領域の「プロフィール → 新しいプロフィールを追加」で Phoenix の別ウィンドウを開き、そこでログインします。追加数は固定していません。[純正切替の上限](https://support.discord.com/hc/en-us/articles/4412732047127-Discord-Account-Switcher-FAQ) は 1 プロフィールにつき 5 件です。番号キーと PiP 引き継ぎの対象は同一ウィンドウ内です。Mac は通常の Canary の phoenix-* 版、Windows は phoenix-* 配下の起動中のクライアントが必要です。別の Sunbird コピー単独での追加、6 件目のログイン、OS の資格情報の完全な分離は未確認です。

### MessageLoggerEnhanced の Rust 移植

[Equicord](https://github.com/Equicord/Equicord/tree/96c4bc842e6a35942754d246ed9f691896ceb21e/src/equicordplugins/messageLoggerEnhanced) の機能の一部を移植しました。記録と永続保存は初期状態でオフです。記録をオンにすると各アカウントで受信した本文・投稿者・添付名を処理します。対象 ID と除外 ID で範囲を絞れます。記録前や未受信の投稿は復元できません。適切な同意と権限がある場所で使用してください。

- メッセージの右クリック「編集・削除履歴を開く」または設定から閲覧します。本文、`from:123`、`in:456`、`is:deleted`、`is:edited`、`is:ghost`、`has:file`、`!is:deleted` で検索し、結果を JSON でコピーできます。添付本体の保存・チャット本文への埋め戻しは未対応です。
- アカウント切替時にメモリをクリアします。永続保存を有効にすると変更された投稿をアカウント別に Sunbird の `storage/plumeshift-logger.json` に平文保存します。受信キャッシュは最大 500 件、編集は投稿ごとに 20 回まで。保持日数は読み込み・処理時に判定し、アプリ停止中の自動消去はありません。
- 「現在のアカウントの履歴を消去」で削除できます。永続保存をオフにすると全アカウントのディスク上の履歴を消去します。アンインストール前に必要に応じて消去し、Sunbird で両プラグインを削除してください。履歴実装は [GPL-3.0-or-later](plugins/history/NOTICE.md) です。

## キー操作

Discord を前面にして次の修飾キーと一緒に押します。Windows ではキーを押したあと修飾キーを離してください。

| 操作 | macOS Canary | Windows プレビュー |
|---|---|---|
| 前後のアカウント | Control + Shift + Option + ↑ / ↓ | Ctrl + Alt + Shift + ↑ / ↓ |
| 番号指定 | Control + Option + Command + 1〜5 | 同じ修飾キー + 1〜5 |
| 通話中のアカウントに戻る | Control + Option + Command + Return | 同じ修飾キー + Enter |
| プレイヤー操作 | Control + Option + Command + P で最前面に固定 | 同じ修飾キー + P で PiP 表示切替 |

番号指定は Phoenix 純正のアカウント切替キーを利用します。上下移動は初回だけ管理画面を開いて順序を取得します。追加・削除・並べ替え後は「アカウント順を再取得」を選んでください。入力欄やダイアログにフォーカスがある場合は閉じてから試してください。

### 配信を引き継ぐ

配信を視聴しながら別のチャットに移動し、Discord 内の小さな PiP を表示します。「配信を引き継ぐ」を有効にして、PlumeShift の番号キーか上下キーで切り替えます。純正 PiP の「他のウィンドウの上に表示」を使い、元のアカウントに戻ると「Discord内に固定」を選び直します。P キーは不要です。

- 視聴は元のアカウントに残ります。元の通話を切断すると継続できません。
- フロート中は他のアプリの上にも映ります。デスクトップ全体を共有する際はご注意ください。
- メニューが一瞬見える場合があります。手動のアカウント切替や全画面プレイヤーは自動化の対象外です。

## 権限とデータ

PlumeShift はローカルで動作し、Discord のログイン情報を要求しません。OS のアクセシビリティ機能を利用して表示中のアカウントやボタンを判別します。アカウント順はメモリにのみ保持します。macOS はキーボードイベントからショートカットを判定し、Windows は Discord が前面のときにショートカットを登録します。通常起動で入力内容を記録しません。macOS の任意のミラー・静止画機能には画面収録の許可が必要になる場合があります。静止画は一時ファイルからメモリに読み込んだ後にファイルを削除します。

## ビルド

設定と履歴は Rust → WebAssembly、Mac の切替ロジックは Rust、OS 連携は Swift と C# です。先に macOS で Git、rustup、Binaryen を使い両 OS 共通の WASM をビルドします。Windows では生成した build/plugins を同じ位置にコピーしてから .NET 10 SDK で発行します。macOS アプリには Xcode が必要です。

```sh
cargo test --locked --manifest-path plugins/history/Cargo.toml
./plugins/build.sh
rustc --test core/switch.rs -o /tmp/plumeshift-tests && /tmp/plumeshift-tests
./macos/build.sh
```

```powershell
dotnet publish windows/PlumeShift.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -o build/windows
```

非公式の独立したプロジェクトです。Discord および Sunbird との提携はありません。
