plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.latentspace.app"
    // flutter_local_notifications 23.x requires compileSdk 37; Flutter's
    // default is lower, so it is pinned here explicitly.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications for scheduled
        // notifications on older Android versions.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.latentspace.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        // MediaPipe's image and text tasks. Speech has its own library.
        jniLibs.excludes += "**/libmediapipe_tasks_jni.so"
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

dependencies {
    // Persistent, system-scheduled work for the large private model download.
    implementation("androidx.work:work-runtime-ktx:2.12.0")

    // LiteRT-LM: On-device LLM inference engine by Google AI Edge.
    // Pinned to 0.21.0. The installed Gemma 4 model asks for 0.20.0 or newer, and
    // 0.19.1 empties free-form object arguments under constrained decoding.
    // Compatible with AGP 9.3.1 and Kotlin 2.4.20.
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.21.0")

    // Natural voices, made on the device. Apache 2.0. Needs Android 9, see AndroidManifest.xml.
    implementation("com.google.mediapipe:tasks-audio:1.5.0") {
        // LiteRT-LM above brings its own build of the same engine.
        exclude(group = "com.google.ai.edge.litert")
        // Usage reports to Google. Speech does not need them, and the app sends none.
        exclude(group = "com.google.android.datatransport")
    }

    // Backport of newer Java APIs used by flutter_local_notifications.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
