
// ---------------------------------------------------------------------------
// TEMPORARY PROBE — NOT PART OF THE SUITE. Appended to a throwaway copy of
// bridge_test.rs, run once by name, then the copy is deleted.
//
// Question it answers: what does the hub do with a PIN whose `record_id` is
// the record's `dedup_hash` — the key every receiving client stores the
// record under, and what the QCopy client actually sends?
// ---------------------------------------------------------------------------

/// The hub acks `accepted: true` for a PIN addressed by `dedup_hash`, but the
/// record is NOT pinned: the hub resolves PIN by its own UUID `id`.
#[tokio::test]
async fn probe_pin_by_client_dedup_hash() {
    let (sync, bus, registry, _state) = fixture();
    let mut rx = connect(&registry, "d1");
    let push = bus
        .handle(
            "d1",
            envelope(
                "PUSH_CLIP",
                serde_json::json!({"type": "text", "payload": "p", "client_ts": 7}),
            ),
        )
        .await
        .unwrap();
    let _ = rx.try_recv();
    let record_id = push.payload["record_id"].as_str().unwrap().to_string();
    let dedup_hash = sync.find_record(&record_id).await.unwrap().dedup_hash;
    eprintln!("PROBE hub_id={record_id}");
    eprintln!("PROBE hub_dedup_hash={dedup_hash}");
    assert_ne!(
        record_id, dedup_hash,
        "id and dedup_hash are distinct identities"
    );

    let pinned = bus
        .handle(
            "d1",
            envelope(
                "PIN",
                serde_json::json!({"record_id": dedup_hash, "pinned": true}),
            ),
        )
        .await
        .unwrap();
    eprintln!(
        "PROBE ack kind={} accepted={} code={:?}",
        pinned.kind, pinned.payload["accepted"], pinned.payload["code"]
    );
    let after = sync.find_record(&record_id).await.unwrap();
    eprintln!("PROBE pinned_after={}", after.pinned);

    assert_eq!(pinned.payload["accepted"], serde_json::json!(true));
    assert!(
        after.pinned,
        "PROBE RED: PIN by dedup_hash was acked accepted:true but the record is NOT pinned"
    );
}
