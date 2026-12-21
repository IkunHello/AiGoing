plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    androidResources { noCompress += "chunk" }
    namespace = "app.echopass.mobile"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.echopass.mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}


val verifyBundledModels by tasks.registering {
    val models = file("../../assets/models")
    doLast {
        val chunk = 16L * 1024 * 1024
        mapOf(
            "gemma-4-E2B-it.litertlm" to 2481831936L,
            "ggml-base.bin" to 147951465L
        ).forEach { (name, size) ->
            for (index in 0L..((size - 1) / chunk)) {
                val part = models.resolve("$name.${index.toString().padStart(3, '0')}.chunk")
                check(part.length() == minOf(chunk, size - index * chunk)) {
                    "Missing or invalid $part. Run python tool/bundle_models.py from echopass."
                }
            }
        }
    }
}

tasks.named("preBuild") { dependsOn(verifyBundledModels) }
