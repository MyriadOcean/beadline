pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")

// Gradle 9 requires every included project directory to be writeable.
// The Nix Flutter SDK ships `integration_test/android` inside the read-only
// Nix store, so stage a writable copy for that one SDK plugin. A normal
// Flutter SDK lives in a writable cache and skips this branch.
rootProject.children
    .find { it.name == "integration_test" && !it.projectDir.canWrite() }
    ?.let { project ->
        val staged = file("../build/flutter_plugins/integration_test")
        staged.deleteRecursively()
        project.projectDir.copyRecursively(staged, overwrite = true)
        project.projectDir = staged
    }
