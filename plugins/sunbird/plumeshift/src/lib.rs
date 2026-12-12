use sunbird::plugin::{
    host,
    settings::{self, Kind, Spec, SwitchSpec, Value},
    storage,
    ui::toast,
};
struct PlumeShift;
const FEATURES: [(&str, &str); 8] = [
    ("switching", "アカウント切替"),
    ("voice", "通話に戻る"),
    ("pip", "配信を引き継ぐ"),
    ("pinning", "プレイヤーの固定"),
    ("profiles", "追加プロフィール"),
    ("mirror", "ウィンドウのミラー（Mac）"),
    ("snapshot", "静止画の固定（Mac）"),
    ("badge", "設定の補助ボタン"),
];
#[sunbird_sdk::plugin(platform:"desktop", grants:[],description:"PlumeShift のデスクトップ機能を設定",version:"0.2.0",author:"senkkag",)]
impl Plugin for PlumeShift {
    async fn init() -> Result<(), String> {
        let specs: Vec<_> = FEATURES
            .iter()
            .map(|&(key, title)| Spec {
                key: key.into(),
                title: title.into(),
                description: None,
                kind: Kind::Switch(SwitchSpec {
                    default: key != "badge",
                    holds: None,
                }),
            })
            .collect();
        settings::define(&specs);
        write(None);
        Ok(())
    }
    async fn setting_changed(key: String, value: Value) {
        if let Value::Switch(on) = value {
            write(Some((&key, on)))
        }
    }
}
fn write(change: Option<(&str, bool)>) {
    let mut prefs = serde_json::json!({"revision":host::now()});
    for (key, _) in FEATURES {
        let Value::Switch(on) = settings::get(key) else {
            return;
        };
        prefs[key] = on.into();
    }
    if let Some((key, on)) = change {
        prefs[key] = on.into();
    }
    if storage::set("preferences", &prefs.to_string()).is_err() {
        toast("設定を保存できませんでした")
    }
}
