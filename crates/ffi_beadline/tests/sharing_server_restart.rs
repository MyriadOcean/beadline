//! Sharing-server restart regression test.
//!
//! Own test binary (own process): `ROOM_PERSIST_DIR`/`ROOM_REGISTRY` are
//! process-wide `OnceLock`s, so sharing a process with other tests races
//! the "first setter wins" initialization. A separate process also keeps
//! the listener-port probe uncontested by other test binaries.

use ffi_beadline::api::sharing_api::{
    init_room, set_room_persist_dir, start_sharing_server, stop_sharing_server,
};

#[tokio::test]
async fn server_restarts_and_releases_port() {
    // Regression test: `stop_sharing_server` used to be a no-op, so the
    // accept loop kept the port bound and a rapid restart failed with
    // "Only one usage of each socket address ... (os error 10048)".
    let dir = std::env::temp_dir().join(format!(
        "beadline_server_restart_test_{}",
        std::process::id()
    ));
    let rooms_path = dir.join("rooms.json");
    let _ = std::fs::create_dir_all(&dir);
    if rooms_path.exists() {
        let _ = std::fs::remove_file(&rooms_path);
    }
    set_room_persist_dir(dir.to_string_lossy().into_owned());
    init_room("room-restart-test".into(), "Restart Room".into());

    // Pin a concrete port so a lingering listener is guaranteed to clash.
    let probe = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = probe.local_addr().unwrap().port();
    drop(probe);

    let url1 = start_sharing_server(port, "test".into(), None)
        .await
        .expect("first start");
    assert!(!url1.is_empty());
    stop_sharing_server().expect("stop");

    // The exact failing scenario: immediately re-start on the same port.
    let url2 = start_sharing_server(port, "test".into(), None)
        .await
        .expect("restart on the same port must succeed");
    assert!(!url2.is_empty());
    stop_sharing_server().expect("stop");

    let _ = std::fs::remove_file(&rooms_path);
    let _ = std::fs::remove_dir_all(&dir);
}
