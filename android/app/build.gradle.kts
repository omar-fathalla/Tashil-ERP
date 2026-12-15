plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.tashil.erp"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.tashil.erp"
        // SUNMI V3 runs Android 13 Go (API 33); Firebase SDKs require >= 23.
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "pl.leancode.patrol.PatrolJUnitRunner"
        testInstrumentationRunnerArguments["clearPackageData"] = "true"
    }

    testOptions {
        execution = "ANDROIDX_TEST_ORCHESTRATOR"
    }

    flavorDimensions += "env"
    productFlavors {
        create("dev") {
            dimension = "env"
            applicationIdSuffix = ".dev"
        }
        create("prod") {
            dimension = "env"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Native google-services.json files are git-ignored (repo is public). Apply the
// Firebase Gradle plugins only when the matching flavor's google-services.json
// exists on disk so a dev-only config never mis-applies to a prod build, and
// secret-less CI runs can still compile.
val requestedTasks = gradle.startParameter.taskNames.joinToString(" ").lowercase()
val hasRootGoogleServices = file("google-services.json").exists()
val hasDevGoogleServices = file("src/dev/google-services.json").exists()
val hasProdGoogleServices = file("src/prod/google-services.json").exists()
val shouldApplyFirebasePlugins = when {
    requestedTasks.contains("prod") && !requestedTasks.contains("dev") ->
        hasRootGoogleServices || hasProdGoogleServices
    requestedTasks.contains("dev") && !requestedTasks.contains("prod") ->
        hasRootGoogleServices || hasDevGoogleServices
    else ->
        hasRootGoogleServices || (hasDevGoogleServices && hasProdGoogleServices)
}
if (shouldApplyFirebasePlugins) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
    apply(plugin = "com.google.firebase.firebase-perf")
}

dependencies {
    androidTestUtil("androidx.test:orchestrator:1.5.1")
}
