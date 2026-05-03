//! Property test for SourceOrigin::Remote JSON round-trip.
//!
//! Feature: library-sharing, Property: SourceOrigin::Remote round-trip
//! Validates: Requirements 4.2, 4.4

use beadline_core::model::source::SourceOrigin;
use proptest::prelude::*;

fn arb_remote_source_origin() -> impl Strategy<Value = SourceOrigin> {
    (".*", ".*", ".*").prop_map(|(proxy_url, server_url, remote_source_id)| {
        SourceOrigin::Remote {
            proxy_url,
            server_url,
            remote_source_id,
        }
    })
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(100))]

    #[test]
    fn remote_source_origin_json_round_trip(origin in arb_remote_source_origin()) {
        let json = serde_json::to_value(&origin).expect("serialization should not fail");

        // Verify type field serializes as "remote"
        prop_assert_eq!(
            json["type"].as_str().unwrap(),
            "remote",
            "type field should be 'remote'"
        );

        // Round-trip: deserialize back
        let deserialized: SourceOrigin = serde_json::from_value(json)
            .expect("deserialization should not fail");

        prop_assert_eq!(
            &deserialized, &origin,
            "JSON round-trip failed for SourceOrigin::Remote"
        );
    }
}
