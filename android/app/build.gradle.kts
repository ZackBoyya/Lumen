<<<<<<< HEAD
import java.util.Base64
=======
import java.io.FileInputStream
import java.util.Properties
>>>>>>> 5adcaabbd3f224978b961c008506cc3d2e701cc5

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val dartDefines: Map<String, String> = buildMap {
    if (project.hasProperty("dart-defines")) {
        project.property("dart-defines").toString().split(",").forEach { entry ->
            runCatching {
                val decoded = String(Base64.getDecoder().decode(entry.trim()), Charsets.UTF_8)
                val eqIndex = decoded.indexOf('=')
                if (eqIndex > 0) {
                    put(decoded.substring(0, eqIndex), decoded.substring(eqIndex + 1))
                }
            }
        }
    }
}
val isUatBuild = dartDefines["APP_ENV"]?.trim()?.equals("uat", ignoreCase = true) == true

android {
    namespace = "com.lumen.lumen"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = if (isUatBuild) "com.lumen.lumen.uat" else "com.lumen.lumen"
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
        if (isUatBuild) {
            versionNameSuffix = "-uat"
        }
        manifestPlaceholders["appName"] = if (isUatBuild) "Lumen UAT" else "Lumen"
    }

    val keystorePropertiesFile = rootProject.file("key.properties")
    val keystoreProperties = Properties()
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists() &&
            keystoreProperties.getProperty("storeFile")?.isNotBlank() == true
        ) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Uses android/key.properties when present; falls back to debug keys
            // only when no release keystore is configured locally.
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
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
