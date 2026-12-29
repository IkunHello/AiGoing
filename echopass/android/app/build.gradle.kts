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
    val models = file("../../assets/offline")
    doLast {
        val chunk = 16L * 1024 * 1024
        mapOf(
            "HY-MT1.5-1.8B-Q4_K_M.gguf" to 1133080512L,
            "Qwen3-0.6B-Q8_0.gguf" to 639446688L,
            "voice-date.fst" to 59154L,
            "voice-lexicon.txt" to 6837671L,
            "voice-model.int8.onnx" to 53517430L,
            "voice-number.fst" to 64482L,
            "voice-phone.fst" to 88630L,
            "voice-tokens.txt" to 655L,
            "live-tokens.txt" to 56317L,
            "live-encoder-epoch-99-avg-1.int8.onnx" to 181895032L,
            "live-decoder-epoch-99-avg-1.onnx" to 13876452L,
            "live-joiner-epoch-99-avg-1.int8.onnx" to 3228404L,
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
