// SPDX-License-Identifier: GPL-3.0-or-later
use plumeshift_history::{History, Rules};
use std::cell::RefCell;
use sunbird::plugin::{
    entities::Message,
    gateway::{Filter, Payload, Subscription, subscribe},
    host::{current_user, now},
    settings::{self, Kind, Spec, SwitchSpec, Value},
    storage,
    ui::{
        Action, Align, Choice, Component, MessageAction, Mounted, Node, Space, Stack, Text,
        TextStyle, add_message_action, copy, open_page, toast,
    },
};
use sunbird_sdk::Event;
#[derive(Default)]
struct State {
    history: History,
    hooks: Vec<Subscription>,
    action: Option<Action>,
    page: Option<Mounted>,
}
thread_local! {static STATE:RefCell<State>=RefCell::default();}
fn on(key: &str) -> bool {
    matches!(settings::get(key), Value::Switch(true))
}
fn text(key: &str) -> String {
    if let Value::Text(s) = settings::get(key) {
        s
    } else {
        String::new()
    }
}
fn number(key: &str) -> usize {
    if let Value::Number(n) = settings::get(key) {
        n as usize
    } else {
        1
    }
}
fn ids(key: &str) -> Vec<u64> {
    text(key)
        .split([',', ' ', '\n'])
        .filter(|v| !v.is_empty())
        .map(|v| v.parse().unwrap_or(0))
        .collect()
}
fn rules() -> Rules {
    Rules {
        ignore_self: on("self"),
        ignore_bots: on("bots"),
        ignore_webhooks: on("webhooks"),
        allow: ids("allow"),
        block: ids("block"),
        limit: number("limit").clamp(1, 500),
        max_age_ms: number("days").clamp(1, 30) as u64 * 86400000,
    }
}
fn key(owner: u64) -> String {
    format!("history-{owner}")
}
fn load(owner: u64) -> History {
    if !on("persist") {
        return History::new(owner);
    }
    let mut h = storage::get(&key(owner))
        .and_then(|s| serde_json::from_str::<History>(&s).ok())
        .filter(|h| h.owner == owner)
        .unwrap_or_else(|| History::new(owner));
    let n = h.entries.len();
    h.prune(&rules(), now());
    if h.entries.len() != n {
        save(&h)
    }
    h
}
fn save(h: &History) {
    if h.owner == 0 {
        return;
    }
    let k = key(h.owner);
    if !on("persist") {
        storage::delete(&k);
        return;
    }
    let mut changed = History::new(h.owner);
    changed
        .entries
        .extend(h.entries.iter().filter(|e| e.changed()).cloned());
    if changed.entries.is_empty() {
        storage::delete(&k);
        return;
    }
    if let Ok(json) = serde_json::to_string(&changed) {
        if storage::set(&k, &json).is_err() {
            toast("履歴を保存できませんでした")
        }
    }
}
fn select(s: &mut State, owner: u64) {
    if s.history.owner != owner {
        s.page = None;
        s.history = load(owner);
    }
}
fn display(s: &mut State) -> Result<(), String> {
    let q = text("query");
    let page = number("page").max(1);
    let root = Node::create(
        1,
        &Component::Column(Stack {
            gap: Space::Md,
            align: Align::Stretch,
            wrap: false,
        }),
    )
    .map_err(|e| e.name())?;
    let mut lines = vec![];
    for e in s
        .history
        .entries
        .iter()
        .filter(|e| e.changed() && e.matches(&q))
        .skip((page - 1).saturating_mul(20))
        .take(20)
    {
        let status = if e.deleted { "削除" } else { "編集" };
        let ghost = if e.ghost {
            " · メンション取消"
        } else {
            ""
        };
        let body = e
            .edited
            .iter()
            .chain([&e.content])
            .map(String::as_str)
            .collect::<Vec<_>>()
            .join("\n→ ");
        lines.push(format!(
            "{status}{ghost}　{}　#{}\n{body}\n{}",
            e.name,
            e.channel,
            e.files.join(", ")
        ));
    }
    if lines.is_empty() {
        lines.push("このページに履歴はありません".into())
    }
    for (i, value) in lines.into_iter().enumerate() {
        let node = Node::create(
            2 + i as u32,
            &Component::Text(Text {
                value,
                style: TextStyle::Body,
                color: None,
            }),
        )
        .map_err(|e| e.name())?;
        root.insert(&node, None);
    }
    s.page =
        Some(open_page(&format!("MessageLoggerEnhanced · {page}"), &root).map_err(|e| e.name())?);
    Ok(())
}
fn press(key: &str) {
    let Some(me) = current_user() else { return };
    STATE.with_borrow_mut(|s| {
        select(s, me);
        s.history.prune(&rules(), now());
        match key {
            "clear" => {
                s.page = None;
                s.history = History::new(me);
                storage::delete(&self::key(me));
                toast("このアカウントの履歴を消去しました")
            }
            "view" => {
                if display(s).is_err() {
                    toast("履歴を開けませんでした")
                }
            }
            "copy" => {
                let q = text("query");
                let entries: Vec<_> = s
                    .history
                    .entries
                    .iter()
                    .filter(|e| e.changed() && e.matches(&q))
                    .collect();
                if let Ok(json) = serde_json::to_string(&entries) {
                    copy(&json);
                    toast("検索結果をコピーしました")
                }
            }
            _ => {}
        }
    });
}
struct Logger;
#[sunbird_sdk::plugin(platform:"desktop",grants:[gateway],description:"MessageLoggerEnhanced · 編集と削除のローカル履歴（初期状態はオフ）",version:"0.2.0",author:"senkkag",)]
impl Plugin for Logger {
    async fn init() -> Result<(), String> {
        let switch = |default| {
            Kind::Switch(SwitchSpec {
                default,
                holds: None,
            })
        };
        let specs = [
            (
                "capture",
                "全アカウントで受信したメッセージを記録",
                switch(false),
            ),
            ("persist", "変更された履歴を端末に平文で保存", switch(false)),
            ("bots", "Bot を除外", switch(true)),
            ("webhooks", "Webhook を除外", switch(true)),
            ("self", "自分を除外", switch(false)),
            (
                "allow",
                "対象 ID（ユーザー・サーバー・チャンネル、空欄で全件）",
                Kind::Text(String::new()),
            ),
            (
                "block",
                "除外 ID（カンマ区切り）",
                Kind::Text(String::new()),
            ),
            ("limit", "受信キャッシュ件数（1〜500）", Kind::Number(250.)),
            ("days", "保持日数（1〜30）", Kind::Number(7.)),
            (
                "query",
                "検索（本文、from:、in:、is:deleted など）",
                Kind::Text(String::new()),
            ),
            ("page", "ページ番号（20件ごと）", Kind::Number(1.)),
            ("view", "履歴を開く", Kind::Button(None)),
            ("copy", "検索結果を JSON でコピー", Kind::Button(None)),
            ("clear", "現在のアカウントの履歴を消去", Kind::Button(None)),
        ]
        .map(|(key, title, kind)| Spec {
            key: key.into(),
            title: title.into(),
            description: None,
            kind,
        });
        settings::define(&specs);
        let mut hooks = vec![];
        for event in [
            Event::MessageCreate,
            Event::MessageUpdate,
            Event::MessageDelete,
            Event::MessageDeleteBulk,
        ] {
            let hook = subscribe(
                0,
                event.name(),
                Filter {
                    channel: None,
                    guild: None,
                    author: None,
                },
            );
            if event == Event::MessageDeleteBulk && hook.is_err() {
                continue;
            }
            hooks.push(hook?);
        }
        let action = add_message_action(
            0,
            &MessageAction {
                row: Choice {
                    label: "編集・削除履歴を開く".into(),
                    icon: None,
                    danger: false,
                },
                priority: 0,
                conditional: false,
                children: vec![],
            },
        )
        .map_err(|e| e.name())?;
        STATE.with_borrow_mut(|s| {
            s.hooks = hooks;
            s.action = Some(action);
        });
        Ok(())
    }
    async fn gateway_event(_tag: u32, payload: &Payload) {
        if !on("capture") {
            return;
        }
        let Some(me) = current_user() else { return };
        let Ok(v) = serde_json::from_str(&payload.json().to_text()) else {
            return;
        };
        let event = payload.event();
        STATE.with_borrow_mut(|s| {
            select(s, me);
            let before = s.history.entries.iter().filter(|e| e.changed()).count();
            let changed = s.history.apply(me, &event, &v, now(), &rules());
            if on("persist")
                && ((changed && event != "MESSAGE_CREATE")
                    || before != s.history.entries.iter().filter(|e| e.changed()).count())
            {
                save(&s.history)
            }
        });
    }
    async fn account_switched(_user: u64) {
        STATE.with_borrow_mut(|s| {
            s.page = None;
            s.history = History::default()
        });
    }
    async fn setting_changed(key: String, value: Value) {
        if key == "persist" && matches!(value, Value::Switch(false)) {
            for k in storage::keys() {
                if k.starts_with("history-") {
                    storage::delete(&k)
                }
            }
        }
        STATE.with_borrow_mut(|s| {
            s.page = None;
            if key == "capture" && matches!(value, Value::Switch(false)) {
                s.history = History::default();
                return;
            }
            s.history.prune(&rules(), now());
            if on("persist") {
                save(&s.history)
            }
        });
    }
    async fn setting_pressed(key: String) {
        press(&key)
    }
    async fn message_action(_tag: u32, _child: Option<u32>, _message: &Message) {
        press("view")
    }
}
