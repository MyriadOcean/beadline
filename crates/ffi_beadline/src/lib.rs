pub mod api;
pub mod logging;
pub mod texture;

/// **Diagnostic only — not a deliverable.** JNI entry for the in-app
/// hardware-survey run (`HwSurveyReceiver` → this → `hw_survey`).
#[cfg(target_os = "android")]
#[allow(dead_code)]
mod hw_survey_jni;

/// **Diagnostic only — not a deliverable.** JNI entry for the in-app
/// picture-pipeline A/B (`HwPipelineReceiver` → this → `hw_pipeline_probe`).
#[cfg(target_os = "android")]
#[allow(dead_code)]
mod hw_pipeline_jni;

#[cfg(not(feature = "skip_frb"))]
mod frb_generated;
