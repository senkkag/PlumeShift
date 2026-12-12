fn choose(ids: &[u64], active: usize, direction: i32) -> Option<usize> {
    if active >= ids.len()
        || ids.len() < 2
        || !matches!(direction, -1 | 1)
        || ids.iter().enumerate().any(|(i, id)| ids[..i].contains(id))
    {
        return None;
    }
    Some((active as i32 + direction).rem_euclid(ids.len() as i32) as usize)
}

#[no_mangle]
pub unsafe extern "C" fn target(ids: *const u64, n: usize, active: usize, dir: i32) -> i32 {
    if ids.is_null() || n > 5 {
        return -1;
    }
    let ids = std::slice::from_raw_parts(ids, n);
    choose(ids, active, dir).map_or(-1, |i| i as i32)
}
#[no_mangle]
pub extern "C" fn hotkey(key: i32, mods: u64) -> i32 {
    // Ignore unrelated flags such as Fn and numeric pad on arrow events.
    const SHIFT: u64 = 1 << 17;
    const CONTROL: u64 = 1 << 18;
    const OPTION: u64 = 1 << 19;
    const COMMAND: u64 = 1 << 20;
    let mask = SHIFT | CONTROL | OPTION | COMMAND;
    let required = CONTROL | OPTION | if matches!(key, 125 | 126) { SHIFT } else { COMMAND };
    if mods & mask != required {
        return 0;
    }
    match key {
        18..=21 => key - 8,
        23 => 14,
        126 => -1,
        125 => 1,
        35 => 4,
        36 => 5,
        _ => 0,
    }
}
#[test]
fn rotation() {
    for n in 2..=5 {
        let ids: Vec<u64> = (0..n).collect();
        for i in 0..ids.len() {
            let next = choose(&ids, i, 1).unwrap();
            assert_eq!(next, (i + 1) % ids.len());
            assert_eq!(choose(&ids, next, -1), Some(i));
        }
    }
}
#[test]
fn invalid() {
    for ids in [&[1][..], &[], &[1, 1]] {
        assert!(choose(ids, 0, 1).is_none())
    }
}
#[test]
fn keys() {
    for (i, k) in [18, 19, 20, 21, 23].iter().enumerate() {
        assert_eq!(hotkey(*k, 0x1c0000), 10 + i as i32);
        assert_eq!(hotkey(*k, 0x40000), 0);
    }
    assert_eq!(hotkey(22, 0x1c0000), 0);
    for (key, direction) in [(125, 1), (126, -1)] {
        for flags in 0..16 {
            let expected = if flags == 7 { direction } else { 0 };
            assert_eq!(hotkey(key, flags << 17), expected);
            assert_eq!(hotkey(key, (flags << 17) | 0xa00000), expected);
        }
    }
    for key in [18, 19, 20, 21, 23, 35, 36] {
        assert_eq!(hotkey(key, 0xe0000), 0);
    }
    for k in [125, 126, 35, 34, 1] {
        assert_eq!(hotkey(k, 0xa0000), 0);
    }
    assert_eq!(hotkey(35, 0x1c0000), 4);
    assert_eq!(hotkey(36, 0x1c0000), 5);
    assert_eq!(hotkey(125, 0x20000), 0);
    assert_eq!(hotkey(125, 0x1a0000), 0);
}
