use plugin_harness::{Event, Message, scenario};

scenario!(capture_is_opt_in, |app| {
    let m = Message::new(90).saying("private");
    app.gateway(Event::MessageCreate, &m);
    app.gateway(Event::MessageDelete, &m);
    app.action().press(&m);
    assert!(
        app.page()
            .texts()
            .iter()
            .any(|s| s.contains("履歴はありません"))
    );
});
scenario!(edit_and_delete, |app| {
    app.setting("capture").switch(true);
    let m = Message::new(900).saying("first");
    app.gateway(Event::MessageCreate, &m);
    app.gateway(Event::MessageUpdate, &Message::new(900).saying("second"));
    app.gateway(Event::MessageDelete, &m);
    app.action().press(&m);
    let page = app.page();
    assert!(
        page.texts()
            .iter()
            .any(|s| s.contains("first") && s.contains("second") && s.contains("削除")),
        "{:?}",
        page.texts()
    );
});

scenario!(filters_and_clear, |app| {
    app.setting("capture").switch(true);
    app.setting("persist").switch(true);
    let m = Message::new(300).saying("change me");
    app.gateway(Event::MessageCreate, &m);
    app.gateway(Event::MessageDelete, &m);
    app.setting("query").text("is:edited");
    app.action().press(&m);
    assert!(app.page().texts().iter().all(|s| !s.contains("change me")));
    app.setting("query").text("is:deleted");
    app.action().press(&m);
    assert!(app.page().texts().iter().any(|s| s.contains("change me")));
    phoenix_runtime::press("plumeshift-logger", "clear");
    app.action().press(&m);
    assert!(app.page().texts().iter().all(|s| !s.contains("change me")));
});
