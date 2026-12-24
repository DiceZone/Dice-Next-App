plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeystore = System.getenv("ANDROID_KEYSTORE_PATH")?.takeIf { it.isNotBlank() }
val remoteOnly = System.getenv("DICENEXT_ANDROID_REMOTE_ONLY") == "true"
// A test build has its own application ID, so it installs next to the released
// App with its own data and never replaces it.
val testBuild = System.getenv("DICENEXT_ANDROID_TEST") == "true"
// One ABI per APK, matching the bundled core: "arm64-v8a" (default), "x86_64"
// or "armeabi-v7a" (32-bit TV boxes).
val targetAbi = System.getenv("DICENEXT_ANDROID_ABI")?.takeIf { it.isNotBlank() } ?: "arm64-v8a"

android {
    namespace = "zone.dice.dicenext"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.2.12479018"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = if (remoteOnly) "zone.dice.dicenext.app.remote" else "zone.dice.dicenext.app"
        if (testBuild) applicationIdSuffix = ".beta"
        manifestPlaceholders["launcherLabel"] = when {
            remoteOnly -> "@string/app_name_remote"
            testBuild -> "@string/app_name_test"
            else -> "@string/app_name"
        }
        manifestPlaceholders["bundledCoreEnabled"] = (!remoteOnly).toString()
        // Flutter's own minimum; Android 7 TV boxes run the App with its core.
        minSdk = 24
        // Keep in step with the WebView shell (Dice-Next/android) so the bundled
        // core runs under the same platform restrictions in both shells.
        targetSdk = 35
        versionCode = providers.environmentVariable("ANDROID_VERSION_CODE")
            .map { it.toInt() }
            .orElse(flutter.versionCode)
            .get()
        versionName = providers.environmentVariable("ANDROID_VERSION_NAME")
            .orElse(flutter.versionName)
            .get()
        ndk {
            abiFilters += targetAbi
        }
    }

    signingConfigs {
        if (releaseKeystore != null) {
            create("production") {
                storeFile = file(releaseKeystore)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.findByName("production")
                ?: signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    if (remoteOnly) {
        // The staged WebUI and server defaults belong to the bundled core.
        // Flutter adds its own assets through the variant's asset pipeline.
        sourceSets.getByName("main").assets.setSrcDirs(emptyList<String>())
    }

    packaging {
        jniLibs {
            if (remoteOnly) excludes += setOf("**/libdice-next.so", "**/libdnexecwrap.so")
            // Plugin AARs bring prebuilt libraries for other ABIs that
            // abiFilters does not remove.
            excludes += setOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64")
                .filter { it != targetAbi }
                .map { "**/$it/*.so" }
            // Required so Android extracts libdice-next.so and libdnexecwrap.so
            // into nativeLibraryDir where dladdr() and exec wrappers can invoke them.
            useLegacyPackaging = true
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
}

flutter {
    source = "../.."
}
