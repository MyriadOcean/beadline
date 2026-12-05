package com.example.beadline

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import java.io.File

/**
 * **Diagnostic only — not a deliverable.**
 *
 * adb-triggered entry for the hardware MediaCodec survey, deliberately not
 * tied to any Activity (works with no UI up and before any activity exists;
 * the launcher being MainActivity now does not change that — this stays
 * activity-independent on purpose). It runs the
 * survey *inside the app process* — where ART has started the binder
 * threadpool and Codec2's callbacks arrive — which a standalone binary exec'd
 * over `adb shell` can never have.
 *
 * Trigger (shell holds DUMP; ordinary apps do not, so they cannot send this):
 *
 *     am broadcast -a com.example.beadline.action.HW_SURVEY \
 *         --es source <file-name-under-filesDir> --ei frames 60 \
 *         --ez color true -f 0x20
 *
 * The report lands in `filesDir/hw_survey.log`; read it with
 * `run-as com.example.beadline cat files/hw_survey.log`.
 *
 * Second action on the same receiver — pure-Kotlin codec inventory, no JNI.
 * Lists every video codec the device exposes (encoder + decoder) with the
 * size / fps / bitrate ranges each supports, which is how we learn whether
 * AV1 hardware encode exists and what the AVC ceiling is:
 *
 *     am broadcast -a com.example.beadline.action.HW_CODEC_LIST -f 0x20
 *
 * Report: `filesDir/hw_codec_list.log` (same run-as readback).
 *
 * Third action — the colour-conversion parity selftest (cross-compiled test
 * binaries are impractical on the phone, so the NEON-vs-scalar proof runs
 * in-process over JNI, same rationale as `survey`):
 *
 *     am broadcast -a com.example.beadline.action.HW_CONV_SELFTEST -f 0x20
 *
 * Report: `filesDir/conv_selftest.log` — must print `PASS: n/n`.
 */
class HwSurveyReceiver : BroadcastReceiver() {
    companion object {
        init {
            // The .so ships in the APK's jniLibs; loading it here (not only
            // via FRB's Dart-side dlopen) is what resolves the `external`
            // method below when no activity has booted Flutter yet.
            try {
                System.loadLibrary("ffi_beadline")
            } catch (_: Throwable) {
                // Reported as MissingLinkError at call time below.
            }
        }

        private val VIDEO_TYPES = listOf(
            "video/avc", "video/hevc", "video/av01", "video/x-vnd.on2.vp9",
        )
    }

    private external fun survey(sourcePath: String, frames: Int, color: Boolean, outPath: String)
    private external fun convSelftest(outPath: String)

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == "com.example.beadline.action.HW_CODEC_LIST") {
            val out = File(context.filesDir, "hw_codec_list.log")
            Thread {
                try {
                    out.writeText(codecListReport())
                } catch (t: Throwable) {
                    out.writeText("kotlin: $t\n")
                }
            }.start()
            return
        }

        if (intent.action == "com.example.beadline.action.HW_CONV_SELFTEST") {
            val out = File(context.filesDir, "conv_selftest.log")
            out.writeText("conv_selftest: running\n")
            Thread {
                try {
                    convSelftest(out.absolutePath)
                } catch (t: Throwable) {
                    out.writeText("kotlin: $t\n")
                }
            }.start()
            return
        }

        val src = intent.getStringExtra("source") ?: run {
            File(context.filesDir, "hw_survey.log").writeText("no 'source' extra\n")
            return
        }
        val frames = intent.getIntExtra("frames", 60)
        val color = intent.getBooleanExtra("color", true)
        // Keep the source inside filesDir no matter what the intent carries.
        val srcPath = File(context.filesDir, File(src).name).absolutePath
        val outPath = File(context.filesDir, "hw_survey.log").absolutePath
        // onReceive must return promptly — the survey takes up to a minute.
        Thread {
            try {
                survey(srcPath, frames, color, outPath)
            } catch (t: Throwable) {
                File(context.filesDir, "hw_survey.log").writeText("kotlin: $t\n")
            }
        }.start()
    }

    private fun codecListReport(): String = buildString {
        appendLine("codec inventory (${MediaCodecList.REGULAR_CODECS}) — ${System.currentTimeMillis()}")
        for (info in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos) {
            val types = info.supportedTypes.filter { it in VIDEO_TYPES }
            if (types.isEmpty()) continue
            val hw = if (android.os.Build.VERSION.SDK_INT >= 29)
                info.isHardwareAccelerated else "n/a(api<29)"
            appendLine(
                "${if (info.isEncoder) "ENC" else "DEC"}  ${info.name}" +
                    "  hw=$hw"
            )
            for (type in types) {
                appendLine("  [$type]")
                try {
                    val vc = info.getCapabilitiesForType(type).videoCapabilities
                        ?: run { appendLine("    no video capabilities"); continue }
                    appendLine("    widths : ${vc.supportedWidths}")
                    appendLine("    heights: ${vc.supportedHeights}")
                    appendLine("    fps    : ${vc.supportedFrameRates}")
                    appendLine("    bitrate: ${vc.bitrateRange}")
                    // Spot-check the sizes the pipeline would actually ask for.
                    for ((w, h) in listOf(
                        1920 to 1080, 2560 to 1440, 3840 to 2160,
                    )) {
                        val ok = try { vc.isSizeSupported(w, h) } catch (_: Throwable) { false }
                        appendLine(
                            "    ${w}x$h: ${if (ok) "supported" else "NOT supported"}"
                        )
                    }
                } catch (e: Exception) {
                    appendLine("    $type unsupported here: $e")
                }
            }
        }
    }
}

