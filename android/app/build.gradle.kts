plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeystore = System.getenv("ANDROID_KEYSTORE_PATH")?.takeIf { it.isNotBlank() }
val remoteOnly = System.getenv("DICENEXT_ANDROID_REMOTE_ONLY") == "true"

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
        manifestPlaceholders["launcherLabel"] = if (remoteOnly) "@string/app_name_remote" else "@string/app_name"
        manifestPlaceholders["bundledCoreEnabled"] = (!remoteOnly).toString()
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = providers.environmentVariable("ANDROID_VERSION_CODE")
            .map { it.toInt() }
            .orElse(flutter.versionCode)
            .get()
        versionName = providers.environmentVariable("ANDROID_VERSION_NAME")
            .orElse(flutter.versionName)
            .get()
        ndk {
            abiFilters += "arm64-v8a"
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
