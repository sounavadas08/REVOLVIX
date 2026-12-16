import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingSettings = rootProject.file("key.properties")
val releaseSigning = Properties()
if (signingSettings.isFile) {
    signingSettings.inputStream().use(releaseSigning::load)
}

val uiPreview = providers.gradleProperty("dart-defines").orNull
    ?.split(",")
    ?.any { String(Base64.getDecoder().decode(it), Charsets.UTF_8) == "REVOLVIX_UI_PREVIEW=true" } == true

android {
    namespace = "com.revolvix.music"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = if (uiPreview) "com.revolvix.music.preview" else "com.revolvix.music"
        manifestPlaceholders["revolvixLabel"] = if (uiPreview) "REVOLVIX Preview" else "REVOLVIX"
        manifestPlaceholders["revolvixAuthScheme"] = if (uiPreview) "revolvix-preview" else "revolvix"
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

    if (signingSettings.isFile) {
        signingConfigs.create("release") {
            fun required(key: String): String =
                requireNotNull(releaseSigning.getProperty(key)?.takeIf(String::isNotBlank)) {
                    "Missing $key in android/key.properties"
                }
            storeFile = rootProject.file(required("storeFile"))
            storePassword = required("storePassword")
            keyAlias = required("keyAlias")
            keyPassword = required("keyPassword")
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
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
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.18.1")
}
