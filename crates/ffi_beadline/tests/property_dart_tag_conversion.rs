//! Property-based tests for domain Tag ↔ FFI Tag conversion functions.

use beadline_tags::model::tag::{Tag as DomainTag, TagType as DomainTagType};
use ffi_beadline::api::tag_api::{domain_to_ffi, ffi_to_domain, Tag as FfiTag, TagType as FfiTagType};
use proptest::prelude::*;

// ── Generators ──────────────────────────────────────────────────────────

fn arb_domain_tag_type() -> impl Strategy<Value = DomainTagType> {
    prop_oneof![
        Just(DomainTagType::BuiltIn),
        Just(DomainTagType::User),
        Just(DomainTagType::Automatic),
    ]
}

fn arb_optional_string() -> impl Strategy<Value = Option<String>> {
    prop_oneof![
        Just(None),
        "[a-z0-9_]{1,20}".prop_map(Some),
    ]
}

fn arb_alias_names() -> impl Strategy<Value = Vec<String>> {
    prop::collection::vec("[a-z0-9]{1,15}", 0..5)
}

fn arb_domain_tag() -> impl Strategy<Value = DomainTag> {
    (
        "[a-f0-9\\-]{8,36}",
        arb_optional_string(),
        "[a-z0-9]{1,30}",
        arb_domain_tag_type(),
        arb_optional_string(),
        arb_alias_names(),
        any::<bool>(),
        any::<bool>(),
        any::<bool>(),
        any::<i32>(),
    )
        .prop_map(
            |(id, key, value, tag_type, parent_id, alias_names, include_children, is_group, is_locked, display_order)| {
                DomainTag {
                    id, key, value, tag_type, parent_id, alias_names,
                    include_children, is_group, is_locked, display_order,
                    collection_metadata: None,
                }
            },
        )
}

fn arb_ffi_tag_type() -> impl Strategy<Value = FfiTagType> {
    prop_oneof![
        Just(FfiTagType::BuiltIn),
        Just(FfiTagType::User),
        Just(FfiTagType::Automatic),
    ]
}

fn arb_ffi_tag() -> impl Strategy<Value = FfiTag> {
    (
        "[a-f0-9\\-]{8,36}",
        "[a-z0-9]{1,30}",
        arb_optional_string(),
        arb_ffi_tag_type(),
        arb_optional_string(),
        arb_alias_names(),
        any::<bool>(),
        any::<bool>(),
        any::<bool>(),
        any::<i32>(),
    )
        .prop_map(
            |(id, name, key, tag_type, parent_id, alias_names, include_children, is_group, is_locked, display_order)| {
                FfiTag {
                    id, name, key, tag_type, parent_id, alias_names,
                    include_children, is_group, is_locked, display_order,
                    metadata: None,
                }
            },
        )
}

fn ffi_tag_type_matches_domain(ffi: &FfiTagType, domain: &DomainTagType) -> bool {
    matches!(
        (ffi, domain),
        (FfiTagType::BuiltIn, DomainTagType::BuiltIn)
            | (FfiTagType::User, DomainTagType::User)
            | (FfiTagType::Automatic, DomainTagType::Automatic)
    )
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(100))]

    #[test]
    fn domain_to_ffi_preserves_all_fields(tag in arb_domain_tag()) {
        let ffi = domain_to_ffi(tag.clone());
        prop_assert_eq!(&ffi.id, &tag.id);
        prop_assert_eq!(&ffi.name, &tag.value);
        prop_assert_eq!(&ffi.key, &tag.key);
        prop_assert!(ffi_tag_type_matches_domain(&ffi.tag_type, &tag.tag_type));
        prop_assert_eq!(&ffi.parent_id, &tag.parent_id);
        prop_assert_eq!(&ffi.alias_names, &tag.alias_names);
        prop_assert_eq!(ffi.include_children, tag.include_children);
        prop_assert_eq!(ffi.is_group, tag.is_group);
        prop_assert_eq!(ffi.is_locked, tag.is_locked);
        prop_assert_eq!(ffi.display_order, tag.display_order);
        prop_assert_eq!(ffi.metadata.is_some(), tag.collection_metadata.is_some());
    }

    #[test]
    fn ffi_tag_round_trip_preserves_all_fields(ffi in arb_ffi_tag()) {
        let domain = ffi_to_domain(FfiTag {
            id: ffi.id.clone(), name: ffi.name.clone(), key: ffi.key.clone(),
            tag_type: ffi.tag_type.clone(), parent_id: ffi.parent_id.clone(),
            alias_names: ffi.alias_names.clone(), include_children: ffi.include_children,
            is_group: ffi.is_group, is_locked: ffi.is_locked,
            display_order: ffi.display_order,
            metadata: ffi.metadata.clone(),
        });
        let round_tripped = domain_to_ffi(domain);
        prop_assert_eq!(&round_tripped.id, &ffi.id);
        prop_assert_eq!(&round_tripped.name, &ffi.name);
        prop_assert_eq!(&round_tripped.key, &ffi.key);
        let expected_domain_type = match &ffi.tag_type {
            FfiTagType::BuiltIn => DomainTagType::BuiltIn,
            FfiTagType::User => DomainTagType::User,
            FfiTagType::Automatic => DomainTagType::Automatic,
        };
        prop_assert!(ffi_tag_type_matches_domain(&round_tripped.tag_type, &expected_domain_type));
        prop_assert_eq!(&round_tripped.parent_id, &ffi.parent_id);
        prop_assert_eq!(&round_tripped.alias_names, &ffi.alias_names);
        prop_assert_eq!(round_tripped.include_children, ffi.include_children);
        prop_assert_eq!(round_tripped.is_group, ffi.is_group);
        prop_assert_eq!(round_tripped.is_locked, ffi.is_locked);
        prop_assert_eq!(round_tripped.display_order, ffi.display_order);
        // ffi_to_domain sets collection_metadata to None when metadata is None, so round-trip preserves
        prop_assert_eq!(round_tripped.metadata.is_some(), ffi.metadata.is_some());
    }
}
