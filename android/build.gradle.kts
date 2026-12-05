allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

// Pin every subproject — including transitive plugins such as `jni` — to the
// exact SDK component versions the read-only Nix SDK ships (flake:
// ndkVersions = ["27.2.12479018"], buildToolsVersions = ["36.0.0"],
// platformVersions = ["36"]). Plugins hardcode other versions
// (`ndkVersion flutter.ndkVersion` = 28.2.x in jni, `compileSdk 35` in jni /
// jni_flutter / flutter_native_splash / permission_handler_android,
// build-tools 35 via the AGP default) and AGP would then try to *install*
// them into /nix/store and fail with InstallFailedException.
//
// Must be registered BEFORE the `evaluationDependsOn(":app")` block below:
// that block evaluates `:app` eagerly, and by then AGP has already read
// `compileSdk` (setting it later throws "It is too late to set compileSdk").
// Registered here, this hook runs before AGP's own afterEvaluate hooks
// (those are registered later, when each subproject applies the plugin).
subprojects {
    fun pin() {
        val android = extensions.findByName("android")
            as? com.android.build.api.dsl.CommonExtension ?: return
        android.ndkVersion = "27.2.12479018"
        android.buildToolsVersion = "36.0.0"
        // 36 is backward compatible for every library module here; :app
        // also pins itself in its own build file.
        android.compileSdk = 36
    }
    if (state.executed) {
        // Defensive: already evaluated — only the values AGP has not
        // snapshotted yet are safe. (:app pins itself in its own file.)
        val android = extensions.findByName("android")
            as? com.android.build.api.dsl.CommonExtension
        if (android != null) {
            android.ndkVersion = "27.2.12479018"
            android.buildToolsVersion = "36.0.0"
        }
    } else {
        afterEvaluate { pin() }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// AGP 9.3.1's lint crashes while parsing url_launcher_android's
// UrlLauncher.java (CommentDetector -> JavaDocParser NoSuchMethodError).
// Disable that plugin's vital-lint tasks; every other module still lints.
subprojects {
    if (name == "url_launcher_android") {
        tasks.matching { it.name.contains("lintVital") }.configureEach { enabled = false }
    }
}
