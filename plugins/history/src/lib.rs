// SPDX-License-Identifier: GPL-3.0-or-later
// Rust adaptation of Equicord's MessageLoggerEnhanced. See NOTICE.md.
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::VecDeque;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct Entry {
    pub id: u64,
    pub channel: u64,
    pub guild: Option<u64>,
    pub author: u64,
    pub name: String,
    pub content: String,
    pub files: Vec<String>,
    pub at: u64,
    pub edited: Vec<String>,
    pub deleted: bool,
    pub mentioned: bool,
    pub ghost: bool,
}
fn id(v: &Value) -> Option<u64> {
    v.as_u64()
        .or_else(|| v.as_str()?.parse().ok())
        .filter(|x| *x != 0)
}
fn mentioned(v: &Value, me: u64) -> bool {
    v["mentions"]
        .as_array()
        .is_some_and(|users| users.iter().any(|u| id(&u["id"]) == Some(me)))
}
fn files(v: &Value) -> Vec<String> {
    v["attachments"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|item| {
            item["filename"]
                .as_str()
                .map(|x| x.chars().take(255).collect())
        })
        .take(16)
        .collect()
}
#[derive(Clone)]
pub struct Rules {
    pub ignore_bots: bool,
    pub ignore_self: bool,
    pub ignore_webhooks: bool,
    pub allow: Vec<u64>,
    pub block: Vec<u64>,
    pub limit: usize,
    pub max_age_ms: u64,
}
impl Default for Rules {
    fn default() -> Self {
        Self {
            ignore_bots: true,
            ignore_self: false,
            ignore_webhooks: true,
            allow: vec![],
            block: vec![],
            limit: 500,
            max_age_ms: 86400000 * 7,
        }
    }
}
impl Entry {
    pub fn changed(&self) -> bool {
        self.deleted || self.ghost || !self.edited.is_empty()
    }
    pub fn matches(&self, q: &str) -> bool {
        q.split_whitespace().all(|token| {
            let (token, negate) = token
                .strip_prefix('!')
                .map_or((token, false), |s| (s, true));
            let matches = match token.split_once(':') {
                Some(("in" | "channel", v)) => v.parse().ok() == Some(self.channel),
                Some(("user" | "from", v)) => {
                    v.parse().ok() == Some(self.author) || self.name.eq_ignore_ascii_case(v)
                }
                Some(("guild" | "server", v)) => {
                    v.parse::<u64>().is_ok_and(|n| Some(n) == self.guild)
                }
                Some(("message", v)) => v.parse().ok() == Some(self.id),
                Some(("has", "file" | "attachment")) => !self.files.is_empty(),
                Some(("is", "deleted")) => self.deleted,
                Some(("is", "edited")) => !self.edited.is_empty(),
                Some(("is", "ghost")) => self.ghost,
                Some(("after", v)) => v.parse::<u64>().is_ok_and(|ms| self.at > ms),
                Some(("before", v)) => v.parse::<u64>().is_ok_and(|ms| self.at < ms),
                _ => std::iter::once(&self.content)
                    .chain(&self.edited)
                    .chain(&self.files)
                    .any(|text| text.to_lowercase().contains(&token.to_lowercase())),
            };
            matches != negate
        })
    }
}
impl Rules {
    fn accepts(&self, channel: u64, guild: Option<u64>, author: u64) -> bool {
        let ids = [Some(channel), guild, Some(author)];
        let any = |list: &Vec<u64>| ids.iter().flatten().any(|x| list.contains(x));
        !any(&self.block) && (self.allow.is_empty() || any(&self.allow))
    }
}
#[derive(Default, Serialize, Deserialize)]
pub struct History {
    pub owner: u64,
    pub entries: VecDeque<Entry>,
}
impl History {
    pub fn new(owner: u64) -> Self {
        Self {
            owner,
            entries: VecDeque::new(),
        }
    }
    pub fn prune(&mut self, r: &Rules, now: u64) {
        self.entries.retain(|e| {
            (r.max_age_ms == 0 || now.saturating_sub(e.at) < r.max_age_ms)
                && r.accepts(e.channel, e.guild, e.author)
        });
        self.entries.truncate(r.limit.clamp(1, 5000));
    }
    pub fn apply(&mut self, me: u64, event: &str, v: &Value, now: u64, r: &Rules) -> bool {
        if self.owner != me || me == 0 {
            return false;
        }
        let Some(channel) = id(&v["channel_id"]) else {
            return false;
        };
        self.prune(r, now);
        if event == "MESSAGE_DELETE_BULK" {
            let mut changed = false;
            for mid in v["ids"].as_array().into_iter().flatten().filter_map(id) {
                changed |= self.modify(channel, mid, "MESSAGE_DELETE", v, now);
            }
            return changed;
        }
        let Some(mid) = id(&v["id"]) else {
            return false;
        };
        if event != "MESSAGE_CREATE" {
            return self.modify(channel, mid, event, v, now);
        }
        let Some(author) = id(&v["author"]["id"]) else {
            return false;
        };
        let guild = id(&v["guild_id"]);
        if !r.accepts(channel, guild, author)
            || (r.ignore_self && author == me)
            || (r.ignore_bots && v["author"]["bot"] == true)
            || (r.ignore_webhooks && !v["webhook_id"].is_null())
            || self
                .entries
                .iter()
                .any(|e| e.id == mid && e.channel == channel)
        {
            return false;
        }
        self.entries.push_front(Entry {
            id: mid,
            channel,
            guild,
            author,
            name: v["author"]["username"]
                .as_str()
                .unwrap_or("")
                .chars()
                .take(100)
                .collect(),
            content: v["content"]
                .as_str()
                .unwrap_or("")
                .chars()
                .take(4000)
                .collect(),
            files: files(v),
            at: now,
            edited: vec![],
            deleted: false,
            mentioned: mentioned(v, me),
            ghost: false,
        });
        self.entries.truncate(r.limit.clamp(1, 5000));
        true
    }
    fn modify(&mut self, ch: u64, mid: u64, event: &str, v: &Value, now: u64) -> bool {
        let Some(i) = self
            .entries
            .iter()
            .position(|e| e.id == mid && e.channel == ch && !e.deleted)
        else {
            return false;
        };
        let e = &mut self.entries[i];
        match event {
            "MESSAGE_DELETE" => {
                e.deleted = true;
                e.ghost |= e.mentioned;
            }
            "MESSAGE_UPDATE" => {
                let mut changed = false;
                if let Some(content) = v["content"].as_str().filter(|s| *s != e.content) {
                    if e.edited.len() >= 20 {
                        e.edited.remove(0);
                    }
                    e.edited.push(std::mem::replace(
                        &mut e.content,
                        content.chars().take(4000).collect(),
                    ));
                    changed = true;
                }
                if v["mentions"].is_array() {
                    let was = e.mentioned;
                    e.mentioned = mentioned(v, self.owner);
                    e.ghost |= was && !e.mentioned;
                    changed |= was != e.mentioned;
                }
                if v["attachments"].is_array() {
                    let names = files(v);
                    changed |= names != e.files;
                    e.files = names;
                }
                if !changed {
                    return false;
                }
            }
            _ => return false,
        }
        e.at = now;
        let e = self.entries.remove(i).unwrap();
        self.entries.push_front(e);
        true
    }
}
