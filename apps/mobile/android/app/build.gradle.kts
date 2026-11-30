import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing. Reads android/key.properties for local builds, and falls back to the
// ANDROID_* environment variables that CI provides. If no keystore is configured, the
// release build falls back to debug signing so `flutter run --release` still works locally.
// (key.properties and *.jks are gitignored — never commit them.)
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun signingValue(propKey: String, envKey: String): String? =
    keystoreProperties.getProperty(propKey) ?: System.getenv(envKey)

val releaseStoreFile = rootProject.file(
    signingValue("storeFile", "ANDROID_KEYSTORE_PATH") ?: "upload.jks"
)
val hasReleaseSigning =
    releaseStoreFile.exists() && signingValue("storePassword", "ANDROID_KEYSTORE_PASSWORD") != null

android {
    namespace = "app.watoto.watoto_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications (parent reminders) uses java.time APIs
        // that older Android lacks; without desugaring the release build
        // fails its AAR metadata check.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.watoto.watoto_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Firebase Auth 5.x requires minSdk >= 23.
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = signingValue("storePassword", "ANDROID_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "ANDROID_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // Use the real upload key when configured (CI secrets or local key.properties).
            // In CI release tag runs, fail hard rather than silently producing a debug-signed AAB.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else if (System.getenv("CI") == "true") {
                throw GradleException(
                    "CI release build requires upload keystore (android/upload.jks + ANDROID_KEYSTORE_*)."
                )
            } else {
                logger.warn(
                    "WATOTO RELEASE WARNING: No upload keystore found (android/key.properties or ANDROID_KEYSTORE_*). " +
                    "Falling back to debug signing — Google Play will reject this bundle."
                )
                signingConfigs.getByName("debug")
            }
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
    // Version from the flutter_local_notifications 22.x setup guide.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Google Play Billing Library for native Android IAP (`app.watoto.iap`).
    implementation("com.android.billingclient:billing-ktx:7.1.1")
}
