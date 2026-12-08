//! **Diagnostic only — not a deliverable.**
//!
//! In-app entry for the hardware MediaCodec survey (`hw_survey`): the
//! Kotlin `HwSurveyReceiver` calls this over JNI so the survey runs *inside
//! the app process*, where ART has started the binder threadpool and Codec2's
//! one-way callbacks actually arrive (the whole point of moving off the
//! standalone-shell harness — see the module doc of
//! `beadline_picture::hw_survey`).
//!
//! Runs the survey on the receiver's worker thread (the receiver spawns one),
//! marks the report file as running before the survey starts, and always
//! writes the final report — including panic payloads — to it.

use jni_sys::{JNIEnv, jboolean, jint, jobject, jstring};
use std::panic::{AssertUnwindSafe, catch_unwind};

/// `com.example.beadline.HwSurveyReceiver#survey` — Kotlin `external` instance
/// method, so the second argument is the receiver instance.
#[unsafe(no_mangle)]
pub unsafe extern "system" fn Java_com_example_beadline_HwSurveyReceiver_survey(
    env: *mut JNIEnv,
    _this: jobject,
    jsource: jstring,
    jframes: jint,
    jcolor: jboolean,
    jout: jstring,
) {
    let Some(source) = jstring_to_string(env, jsource) else {
        return;
    };
    let Some(out) = jstring_to_string(env, jout) else {
        return;
    };
    let frames = jframes.max(1) as usize;
    let color = jcolor != 0;

    // Exists-but-short content = still running or died mid-run; the finished
    // report always replaces this file wholesale.
    let _ = std::fs::write(&out, "hw_survey: running\n");

    let result = catch_unwind(AssertUnwindSafe(|| {
        beadline_picture::hw_survey::run_survey(&source, frames, color)
    }));
    let report = match result {
        Ok(r) => r,
        Err(p) => {
            let msg = p
                .downcast_ref::<&str>()
                .map(|s| s.to_string())
                .or_else(|| p.downcast_ref::<String>().cloned())
                .unwrap_or_else(|| "non-string panic payload".into());
            format!("hw_survey: panic: {msg}\n")
        }
    };
    let _ = std::fs::write(&out, report);
}

/// `com.example.beadline.HwSurveyReceiver#convSelftest` — the colour-conversion
/// parity selftest (NEON vs scalar) over JNI: cross-compiled test binaries
/// are impractical on the phone, so the proof runs in-process and writes the
/// report to `outPath`. Marks the file running first; always replaces it at
/// the end — panic payloads included.
#[unsafe(no_mangle)]
pub unsafe extern "system" fn Java_com_example_beadline_HwSurveyReceiver_convSelftest(
    env: *mut JNIEnv,
    _this: jobject,
    jout: jstring,
) {
    let Some(out) = jstring_to_string(env, jout) else {
        return;
    };
    let _ = std::fs::write(&out, "conv_selftest: running\n");

    let result = catch_unwind(AssertUnwindSafe(|| {
        beadline_picture::yuvconv::conv_parity_selftest()
    }));
    let report = match result {
        Ok(r) => r,
        Err(p) => {
            let msg = p
                .downcast_ref::<&str>()
                .map(|s| s.to_string())
                .or_else(|| p.downcast_ref::<String>().cloned())
                .unwrap_or_else(|| "non-string panic payload".into());
            format!("conv_selftest: panic: {msg}\n")
        }
    };
    let _ = std::fs::write(&out, report);
}

/// Read a `jstring` as UTF-8.
///
/// `GetStringUTFChars`/`ReleaseStringUTFChars` are vtable entries — plain
/// `Option<fn>` fields in jni-sys 0.3, so this is safe to call: both pointers
/// are null-checked before any vtable access, and a bad handle yields `None`
/// rather than undefined behaviour.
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
