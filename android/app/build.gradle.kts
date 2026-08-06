import com.android.build.gradle.internal.api.BaseVariantOutputImpl

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.beadline"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = false
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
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
            abiFilters.addAll(listOf("arm64-v8a", "x86_64"))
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

    applicationVariants.all {
        outputs.all {
            val outputImpl = this as BaseVariantOutputImpl
            val appName = "beadline"
            val versionName = versionName
            val buildType = buildType.name
            val abi = outputImpl.filters
                .firstOrNull { it.filterType == "ABI" }
                ?.identifier
            val currentExtension = outputImpl.outputFile.name.substringAfterLast('.', "apk")
            // Native artifact naming: `beadline-<version>-release.apk` for the
            // universal APK, `beadline-<version>-<abi>-release.apk` for ABI
            // splits. These land in build/app/outputs/apk/<buildType>/.
            // (The Flutter Gradle Plugin additionally copies them into
            // flutter-apk/ under its own app-* names — those copies keep the
            // plugin naming because flutter's tooling resolves them by name.)
            val abiSuffix = if (abi.isNullOrEmpty()) "" else "-${abi}"
            outputImpl.outputFileName = "${appName}-${versionName}${abiSuffix}-${buildType}.${currentExtension}"
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
}
