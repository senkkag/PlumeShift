# PlumeShift

Discord Phoenix のアカウントをキーで切り替え、別のアカウントでチャット中も元の配信を見続けるためのデスクトップアプリです。Discord 本体の変更や Sunbird の導入は不要です。

[プレビュー版をダウンロード](https://github.com/senkkag/PlumeShift/releases) · [ビルド状況](https://github.com/senkkag/PlumeShift/actions)

## 対応状況

| | macOS 14 以降・Apple Silicon | Windows 11 x64 |
|---|---|---|
| アカウントの番号指定・前後移動 | Canary Phoenix 2.0.101368 で確認 | 実験版 |
| 通話アカウントへの復帰・純正 PiP の維持 | 日本語 UI で確認 | 実験版 |
| プラグイン設定 | メニューバー・設定画面の横 | 通知領域・対応する設定画面の横 |
| ウィンドウのミラー・静止画固定 | 対応 | 未対応 |

Windows はビルドと基本的な自己テストを対象にしています。実際の Windows 版 Phoenix との連携は未検証です。Discord のバージョンや表示言語によってボタンを認識できないことがあります。

## はじめに

1. Discord で Phoenix を有効にして、切り替えたいアカウントにログインします。
2. Releases から自分の OS の ZIP を取得します。macOS は展開した PlumeShift.app をアプリケーションに移動して開きます。Windows は展開した PlumeShift.exe を起動します。配布物は Apple の公証・Windows のコード署名を受けていません。ソースからもビルドできます。
3. macOS ではシステム設定の「プライバシーとセキュリティ」で PlumeShift のアクセシビリティと入力監視を許可し、PlumeShift を再起動します。Windows は Discord と同じ通常ユーザー権限で実行します。
4. Discord のユーザー設定を開きます。対応する構成では、設定サイドバーのすぐ上に **PlumeShift · 設定** が表示されます。これは PlumeShift が描画する独立したボタンです。表示されないときはメニューバーまたは通知領域の **設定・プラグイン** を選びます。

組み込みプラグインは個別にオン・オフでき、設定は端末に保存されます。外部コードの読み込み機能はありません。以前の PhoenixPin を使っている場合は重複起動を避けるため先に終了してください。

## キー操作

Discord を前面にして次の修飾キーと一緒に押します。Windows ではキーを押したあと修飾キーを離してください。

| 操作 | macOS Canary | Windows プレビュー |
|---|---|---|
| 前後のアカウント | Control + Option + Command + ↑ / ↓ | Ctrl + Alt + Shift + ↑ / ↓ |
| 番号指定 | 同じ修飾キー + 1〜5 | 同じ修飾キー + 1〜5 |
| 通話中のアカウントに戻る | 同じ修飾キー + Return | 同じ修飾キー + Enter |
| プレイヤー操作 | 同じ修飾キー + P で最前面に固定 | 同じ修飾キー + P で PiP 表示切替 |

番号指定は Phoenix 純正のアカウント切替キーを利用します。上下移動は初回だけ管理画面を開いて順序を取得します。追加・削除・並べ替え後は「アカウント順を再取得」を選んでください。入力欄やダイアログにフォーカスがある場合は閉じてから試してください。

### 配信を引き継ぐ

配信を視聴しながら別のチャットに移動し、Discord 内の小さな PiP を表示します。「配信を引き継ぐ」を有効にして、PlumeShift の番号キーか上下キーで切り替えます。純正 PiP の「他のウィンドウの上に表示」を使い、元のアカウントに戻ると「Discord内に固定」を選び直します。P キーは不要です。

- 視聴は元のアカウントに残ります。元の通話を切断すると継続できません。
- フロート中は他のアプリの上にも映ります。デスクトップ全体を共有する際はご注意ください。
- メニューが一瞬見える場合があります。手動のアカウント切替や全画面プレイヤーは自動化の対象外です。

## 権限とデータ

PlumeShift はローカルで動作し、Discord のログイン情報を要求しません。OS のアクセシビリティ機能を利用して表示中のアカウントやボタンを判別します。アカウント順はメモリにのみ保持します。macOS はキーボードイベントからショートカットを判定し、Windows は Discord が前面のときにショートカットを登録します。通常起動で入力内容を記録しません。macOS の任意のミラー・静止画機能には画面収録の許可が必要になる場合があります。静止画は一時ファイルからメモリに読み込んだ後にファイルを削除します。

## ビルド

macOS は Xcode と Rust stable、Windows は .NET 10 SDK を使用します。

```sh
rustc --test core/switch.rs -o /tmp/plumeshift-tests && /tmp/plumeshift-tests
./macos/build.sh
```

```powershell
dotnet publish windows/PlumeShift.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -o build/windows
```

非公式の独立したプロジェクトです。Discord および Sunbird との提携はありません。
