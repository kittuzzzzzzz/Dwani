import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun resolveReleaseKeystoreFile(): File? {
    val envPath = System.getenv("DWANI_KEYSTORE_PATH")?.trim()
    if (!envPath.isNullOrEmpty()) {
        val f = file(envPath)
        if (f.exists()) return f
    }
    val propPath = keystoreProperties.getProperty("storeFile")?.trim()
    if (!propPath.isNullOrEmpty()) {
        val appRelative = file(propPath)
        if (appRelative.exists()) return appRelative
        val rootRelative = rootProject.file(propPath)
        if (rootRelative.exists()) return rootRelative
    }
    return null
}

val releaseKeystoreFile = resolveReleaseKeystoreFile()
val releaseStorePassword =
    System.getenv("DWANI_KEYSTORE_PASSWORD")?.trim()
        ?: keystoreProperties.getProperty("storePassword")?.trim()
val releaseKeyAlias =
    System.getenv("DWANI_KEY_ALIAS")?.trim()
        ?: keystoreProperties.getProperty("keyAlias")?.trim()
val releaseKeyPassword =
    System.getenv("DWANI_KEY_PASSWORD")?.trim()
        ?: keystoreProperties.getProperty("keyPassword")?.trim()
val hasReleaseSigning = releaseKeystoreFile != null &&
    !releaseStorePassword.isNullOrEmpty() &&
    !releaseKeyAlias.isNullOrEmpty() &&
    !releaseKeyPassword.isNullOrEmpty()

android {
    namespace = "com.music.dwani.dwani_music"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.music.dwani.dwani_music"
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

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseKeystoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // Fallback for local contributors without key.properties.
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    lint {
        disable += "PropertyEscape"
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
