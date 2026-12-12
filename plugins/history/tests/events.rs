use plumeshift_history::{History, Rules};
use serde_json::json;
fn create(h: &mut History, id: u64, r: &Rules) -> bool {
    h.apply(1,"MESSAGE_CREATE",&json!({"id":id.to_string(),"channel_id":"12","guild_id":22,"author":{"id":33,"username":"Test"},"mentions":[{"id":"1"}],"content":"initial","attachments":[{"filename":"cat.png","url":"not logged"}]}),id,r)
}
#[test]
fn bulk_delete_and_search() {
    let mut h = History::new(1);
    let r = Rules::default();
    assert!(create(&mut h, 1, &r));
    assert!(create(&mut h, 2, &r));
    assert!(h.apply(
        1,
        "MESSAGE_DELETE_BULK",
        &json!({"channel_id":12,"ids":[1,"2","bad"]}),
        3,
        &r
    ));
    assert!(h.entries.iter().all(|e| {
        e.matches("in:12 guild:22 from:test is:deleted is:ghost has:file !is:edited cat.png")
    }));
    assert!(!serde_json::to_string(&h).unwrap().contains("not logged"));
}
#[test]
fn account_and_channel_boundaries() {
    let mut h = History::new(1);
    let r = Rules::default();
    create(&mut h, 1, &r);
    for (owner, ch) in [(1, 13), (2, 12), (0, 12)] {
        assert!(!h.apply(
            owner,
            "MESSAGE_DELETE",
            &json!({"id":1,"channel_id":ch}),
            2,
            &r
        ));
    }
    assert!(!h.entries[0].changed());
}
#[test]
fn filters_expiry_and_capacity() {
    let mut h = History::new(1);
    let mut r = Rules {
        allow: vec![22],
        block: vec![33],
        limit: 2,
        max_age_ms: 10,
        ..Default::default()
    };
    assert!(!create(&mut h, 1, &r));
    r.block.clear();
    for i in 1..=3 {
        assert!(create(&mut h, i, &r))
    }
    assert_eq!(h.entries.len(), 2);
    h.prune(&r, 12);
    assert_eq!(h.entries[0].id, 3);
    assert_eq!(h.entries.len(), 1);
    h.prune(&r, 13);
    assert!(h.entries.is_empty());
}
#[test]
fn repeated_edits_and_canceled_mention() {
    let mut h = History::new(1);
    let r = Rules::default();
    create(&mut h, 1, &r);
    for i in 0..25 {
        let data = json!({"id":1,"channel_id":12,"content":i.to_string(),"mentions":[]});
        assert!(h.apply(1, "MESSAGE_UPDATE", &data, 2, &r));
        assert!(!h.apply(1, "MESSAGE_UPDATE", &data, 3, &r));
    }
    assert_eq!(h.entries[0].edited.len(), 20);
    assert!(h.entries[0].matches("is:ghost is:edited !is:deleted 10"));
}
