import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The Firebase configuration is not in this public repo (it is git-ignored).
// Without it the app builds and runs with push notifications off.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

val dartDefines: Map<String, String> = (project.findProperty("dart-defines") as? String)
    ?.split(",")
    ?.mapNotNull { entry ->
        runCatching { String(Base64.getDecoder().decode(entry)) }.getOrNull()
    }
    ?.mapNotNull { decoded ->
        val separatorIndex = decoded.indexOf('=')
        if (separatorIndex > 0) {
            decoded.substring(0, separatorIndex) to decoded.substring(separatorIndex + 1)
        } else {
            null
        }
    }
    ?.toMap()
    .orEmpty()

val appAuthRedirectScheme: String = dartDefines["ENTRA_REDIRECT_URI"]
    ?.substringBefore("://")
    ?.trim()
    ?.lowercase()
    ?.takeIf { it.isNotEmpty() }
    ?: "dev.chelomama.peary"

android {
    namespace = "dev.chelomama.peary"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.chelomama.peary"
        // flutter_appauth requires API 24+.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appAuthRedirectScheme"] = appAuthRedirectScheme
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
