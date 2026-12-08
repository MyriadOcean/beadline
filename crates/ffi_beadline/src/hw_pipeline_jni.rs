//! **Diagnostic only — not a deliverable.**
//!
//! JNI entry for the in-app picture-pipeline A/B (`hw_pipeline_probe`): the
//! Kotlin `HwPipelineReceiver` calls this over JNI so the probe runs *inside
//! the app process*, where ART has started the binder threadpool and
//! MediaCodec decoding actually produces pictures — the shell-process
//! limitation recorded in `beadline_picture::hw_survey`'s module doc.
//!
//! Like `hw_survey_jni`, the report file is marked running first and always
//! ends up holding the final text — including panic payloads.

use jni_sys::{JNIEnv, jobject, jstring};
use std::panic::{AssertUnwindSafe, catch_unwind};

/// `com.example.beadline.HwPipelineReceiver#pipeline` — Kotlin `external`
/// instance method, so the second argument is the receiver instance.
#[unsafe(no_mangle)]
pub unsafe extern "system" fn Java_com_example_beadline_HwPipelineReceiver_pipeline(
    env: *mut JNIEnv,
    _this: jobject,
    jsource: jstring,
    jfont: jstring,
    jlyrics: jstring,
    joutdir: jstring,
    jreport: jstring,
    jmode: jstring,
) {
    let (Some(source), Some(font), Some(lyrics), Some(out_dir), Some(report_path), Some(mode)) = (
        jstring_to_string(env, jsource),
        jstring_to_string(env, jfont),
        jstring_to_string(env, jlyrics),
        jstring_to_string(env, joutdir),
        jstring_to_string(env, jreport),
        jstring_to_string(env, jmode),
    ) else {
        if let Some(p) = jstring_to_string(env, jreport) {
            let _ = std::fs::write(p, "hw_pipeline: null argument from Kotlin\n");
        }
        return;
    };

    // Exists-but-short content = still running or died mid-run; the finished
    // report always replaces this file wholesale.
    let _ = std::fs::write(&report_path, "hw_pipeline: running\n");

    let result = catch_unwind(AssertUnwindSafe(|| {
        beadline_picture::hw_pipeline_probe::run_probe(
            &source,
            &font,
            &lyrics,
            &out_dir,
            &mode,
            &report_path,
        )
    }));
    let report = match result {
        Ok(r) => r,
        Err(p) => {
            let msg = p
                .downcast_ref::<&str>()
                .map(|s| s.to_string())
                .or_else(|| p.downcast_ref::<String>().cloned())
                .unwrap_or_else(|| "non-string panic payload".into());
            format!("hw_pipeline: panic: {msg}\n")
        }
    };
    let _ = std::fs::write(&report_path, report);
}

/// Read a `jstring` as UTF-8 (same helper shape as `hw_survey_jni`).
/// Read a `jstring` as UTF-8.
///
/// Safe to call: both pointers are null-checked before any vtable access, so a
/// bad handle yields `None` rather than undefined behaviour.
fn jstring_to_string(env: *mut JNIEnv, s: jstring) -> Option<String> {
    if env.is_null() || s.is_null() {
        return None;
    }
    // SAFETY: `env` is the JNI environment the caller passed in for this
    // thread; the null checks above cover both pointers, and the vtable
    // entries below are called only when present.
    unsafe {
        let table = *env; // *const JNINativeInterface_
        let get = (*table).GetStringUTFChars?;
        let chars = get(env, s, std::ptr::null_mut());
        if chars.is_null() {
            return None;
        }
        let text = std::ffi::CStr::from_ptr(chars)
            .to_string_lossy()
            .into_owned();
        if let Some(release) = (*table).ReleaseStringUTFChars {
            release(env, s, chars);
        }
        Some(text)
    }
}
