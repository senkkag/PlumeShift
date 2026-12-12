# Discord 設定の PlumeShift ページ

[Sunbird 0.8.1 のデスクトップ UI](https://github.com/sunbird-tools/sunbird/tree/f5d3c13b336d0e002cf5079dc3b22d51c22dd738/crates/runtime-desktop) 向けのソース差分です。Sunbird の設定グループに PlumeShift を追加し、設定と履歴の 2 枚のカードを表示します。個別の行を表示できないビルドでは Sunbird 内のタブに表示します。

通常の Sunbird に WASM を追加した場合は「Sunbird → Plugins」で設定できます。専用行にはこの差分を含む Sunbird 本体が必要です。PlumeShift の通常のインストーラーにはこの本体を含めていません。

`./plugins/sidebar/check.sh` は固定リビジョンの一時コピーに差分を適用し、Rust の型検査を行います。インストール済みのアプリは更新しません。差分は Sunbird と同じ EUPL-1.2 で提供します。
