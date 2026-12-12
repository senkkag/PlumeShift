use plugin_harness::scenario;
scenario!(switches_are_registered, |app| {
    app.setting("profiles").switch(false);
    app.setting("switching").switch(true);
    assert!(app.toasts().is_empty());
    let path = phoenix_runtime::state().unwrap().storage_path("plumeshift");
    for _ in 0..100 {
        if let Ok(bytes) = std::fs::read(&path) {
            if let Ok(v) = serde_json::from_slice::<serde_json::Value>(&bytes) {
                let p = &v["preferences"];
                if p["profiles"] == false
                    && p["switching"] == true
                    && p.get("badge").is_none()
                    && p["revision"].is_u64()
                {
                    return;
                }
            }
        }
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
    panic!("missing preference update");
});
