import com.android.build.api.dsl.ApplicationExtension
import com.android.build.api.variant.ApplicationAndroidComponentsExtension
import com.android.build.api.variant.FilterConfiguration
import org.gradle.api.DefaultTask
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.provider.MapProperty
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.InputFiles
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.TaskAction

plugins {
    id("com.android.application")
    // Built-in Kotlin (AGP 9) replaces the Kotlin Gradle Plugin.
    // The Flutter Gradle Plugin must be applied after the Android plugin.
    id("dev.flutter.flutter-gradle-plugin")
}

// Pinned to the SDK components the Nix shell ships (flake:
// ndkVersions = ["30.0.16248370"], buildToolsVersions = ["37.0.0"],
// platformVersions = ["36"]). AGP would otherwise try to install its defaults
// into the read-only /nix/store SDK.
val pinnedCompileSdk = 36
val pinnedBuildToolsVersion = "37.0.0"
val pinnedNdkVersion = "30.0.16248370"
val pinnedAbis = listOf("arm64-v8a", "x86_64")

extensions.configure<ApplicationExtension> {
    namespace = "com.example.beadline"
    compileSdk = pinnedCompileSdk
    // Must be set here: `:app` is evaluated before the root script's
    // subproject pin hook, so AGP captures this value early.
    buildToolsVersion = pinnedBuildToolsVersion
    ndkVersion = pinnedNdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = false
    }

    defaultConfig {
        applicationId = "com.example.beadline"
        minSdk = 31  // Android 12
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        ndk {
            // arm64-v8a: production target. x86_64: keeps the emulator usable
            // for development/testing (FFmpegKit ships both).
            abiFilters.addAll(pinnedAbis)
        }
    }

    splits {
        abi {
            isEnable = true
            reset()
            include("arm64-v8a", "x86_64")
            isUniversalApk = true
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

// ---- libc++_shared.so packaging hook ------------------------------------------------
// libffi_beadline.so has `NEEDED libc++_shared.so` (the Rust cdylib links the NDK
// clang C++ runtime), but no build step provided it: two copies were hand-placed
// into src/main/jniLibs instead. Copy it out of the pinned, versioned NDK at build
// time into a generated jniLibs dir, so the NDK binaries never enter the repo
// (src/main/jniLibs is gitignored and must stay empty).
val cxxSharedAbis = mapOf(
    "arm64-v8a" to "aarch64-linux-android",
    "x86_64" to "x86_64-linux-android",
)

val sdkDirectory: File = extensions
    .getByType(ApplicationAndroidComponentsExtension::class.java)
    .sdkComponents
    .sdkDirectory
    .get()
    .asFile

val cxxSharedNdkDir: File = run {
    val versioned = File(sdkDirectory, "ndk/$pinnedNdkVersion")
    if (versioned.isDirectory) versioned
    else File(sdkDirectory, "ndk").listFiles()?.firstOrNull { it.isDirectory }
        ?: throw GradleException("NDK not found under $sdkDirectory")
}

val cxxSharedHostTag = run {
    val os = System.getProperty("os.name").lowercase()
    when {
        os.contains("mac") ->
            if (System.getProperty("os.arch") == "aarch64") "darwin-arm64" else "darwin-x86_64"
        os.contains("windows") -> "windows-x86_64"
        else -> "linux-x86_64"
    }
}

// Fail fast at configuration time if the NDK layout ever changes (nix rebuild,
// ndkVersion bump): better a clear message than an APK that dlopen-crashes on
// libffi_beadline.so load.
val cxxSharedSources: Map<String, File> = cxxSharedAbis.mapValues { (abi, triple) ->
    File(cxxSharedNdkDir, "toolchains/llvm/prebuilt/$cxxSharedHostTag/sysroot/usr/lib/$triple/libc++_shared.so")
        .also { if (!it.isFile) throw GradleException("libc++_shared.so ($abi) not found in NDK at $it") }
}

abstract class CopyCxxSharedLibs : DefaultTask() {
    @get:Input
    abstract val abis: MapProperty<String, String>

    @get:InputFiles
    abstract val sources: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun copy() {
        val outRoot = outputDirectory.get().asFile
        val byTriple = sources.files.associateBy { it.parentFile.name }
        abis.get().forEach { (abi, triple) ->
            val src = byTriple[triple]
                ?: throw GradleException("libc++_shared.so for $abi ($triple) not found")
            val dst = File(outRoot, "$abi/libc++_shared.so")
            dst.parentFile.mkdirs()
            src.copyTo(dst, overwrite = true)
        }
    }
}

// Native artifact naming: `beadline-<version>-release.apk` for the universal
// APK, `beadline-<version>-<abi>-release.apk` for ABI splits. These land in
// build/app/outputs/apk/<buildType>/. (The Flutter Gradle Plugin additionally
// copies them into flutter-apk/ under its own app-* names — those copies keep
// the plugin naming because flutter's tooling resolves them by name.)
extensions.configure<ApplicationAndroidComponentsExtension> {
    onVariants { variant ->
        val buildType = variant.buildType ?: "release"
        variant.outputs.forEach { output ->
            val abi = output.filters
                .firstOrNull { it.filterType == FilterConfiguration.FilterType.ABI }
                ?.identifier
            val abiSuffix = if (abi.isNullOrEmpty()) "" else "-$abi"
            output.outputFileName.set(
                "beadline-${output.versionName.get()}${abiSuffix}-${buildType}.apk"
            )
        }

        val copyTask = tasks.register<CopyCxxSharedLibs>(
            "copy${variant.name.replaceFirstChar { it.uppercase() }}CxxSharedLibs"
        ) {
            abis.set(cxxSharedAbis)
            sources.from(cxxSharedSources.values)
            outputDirectory.set(
                layout.buildDirectory.dir("generated/cxx-shared/${variant.name}/jniLibs")
            )
        }
        variant.sources.jniLibs?.addGeneratedSourceDirectory(copyTask) { it.outputDirectory }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
}
