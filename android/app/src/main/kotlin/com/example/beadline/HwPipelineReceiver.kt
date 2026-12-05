package com.example.beadline

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.io.File

/**
 * **Diagnostic only — not a deliverable.**
 *
 * adb-triggered entry for the in-app picture-pipeline A/B (candidate F),
 * deliberately not tied to any Activity (the launcher activity is
 * audio_service's `AudioServiceActivity`, so app-activity hooks would never
 * run). It runs the *shipped* `PicturePipeline` inside the app process —
 * the only process where MediaCodec decoding produces pictures; a standalone
 * binary exec'd over `adb shell` feeds the decoder and gets zero frames
 * back (see `hw_survey`'s module doc).
 *
 * Trigger (shell holds DUMP; ordinary apps do not, so they cannot send this):
 *
 *     am broadcast -n com.example.beadline/.HwPipelineReceiver \
 *         -a com.example.beadline.action.HW_PIPELINE \
 *         --es source <file-under-external-files-dir> \
 *         --es font <file-under-external-files-dir> \
 *         --es lyrics <file-under-external-files-dir> --es out <out-name> \
 *         --es mode hw|sw|hw-style|sw-style -f 0x20
 *
 * Inputs and reports live in the app's external files dir
 * (`/sdcard/Android/data/com.example.beadline/files`), so a **release** build
 * (not debuggable, no `run-as`) can be surveyed too:
 * `adb push <file> /sdcard/Android/data/com.example.beadline/files/`, then
 * `adb shell cat .../files/<out>.log` (and pull the directory for a
 * pixel-level comparison against the software run).
 *
 * `hw` / `hw-style` run with the production `Auto` preference — hardware if
 * the device takes it, software otherwise — and the report records which
 * actually opened. `*-style` flips the lyric layout mid-run (the app's
 * rewrite trigger) and reports how long the production side took to react.
 */
class HwPipelineReceiver : BroadcastReceiver() {
    companion object {
        init {
            // The .so ships in the APK's jniLibs; loading it here (not only
            // via FRB's Dart-side dlopen) is what resolves the `external`
            // method below when no activity has booted Flutter yet.
            try {
                System.loadLibrary("ffi_beadline")
            } catch (_: Throwable) {
                // Reported as a throwable at call time below.
            }
        }
    }

    private external fun pipeline(
        sourcePath: String,
        fontPath: String,
        lyricsPath: String,
        outDir: String,
        reportPath: String,
        mode: String,
    )

    override fun onReceive(context: Context, intent: Intent) {
        fun arg(name: String): String? = intent.getStringExtra(name)?.let { File(it).name }

        val src = arg("source")
        val font = arg("font") ?: "font.ttf"
        val lyrics = arg("lyrics") ?: "lyric_fidelity.blrc"
        val out = arg("out") ?: "hwpipe"
        val mode = intent.getStringExtra("mode") ?: "hw"
        // External files dir when available: readable/writable over adb even
        // for a non-debuggable release build.
        val baseDir = context.getExternalFilesDir(null) ?: context.filesDir
        val reportFile = File(baseDir, "$out.log")
        if (src == null) {
            reportFile.writeText("no 'source' extra\n")
            return
        }
        // Everything stays inside the app's files dir no matter what the
        // intent carries.
        val srcPath = File(baseDir, src).absolutePath
        val fontPath = File(baseDir, font).absolutePath
        val lyricsPath = File(baseDir, lyrics).absolutePath
        val outDir = File(baseDir, out).absolutePath
        val reportPath = reportFile.absolutePath
        // onReceive must return promptly — a full song takes tens of seconds.
        Thread {
            try {
                pipeline(srcPath, fontPath, lyricsPath, outDir, reportPath, mode)
            } catch (t: Throwable) {
                reportFile.writeText("kotlin: $t\n")
            }
        }.start()
    }
}
