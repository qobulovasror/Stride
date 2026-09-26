import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "uz.stride.app"
    compileSdk = flutter.compileSdkVersion
    // O'rnatilgan NDK ga qotirildi: standart qiymat 2.4 GB yuklab olishni talab qildi
    // va bu muhitda yuklash tugamadi. Loyihada native kod yo'q.
    ndkVersion = "27.1.12297006"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications eski Android versiyalarida java.time talab qiladi.
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "uz.stride.app"
        // flutter_local_notifications va sqflite uchun minimal daraja.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release imzosi `android/key.properties` dan (git ga tushmaydi). Fayl bo'lmasa release
    // build debug kalit bilan imzolanmaydi — Play'ga yuklab bo'lmaydigan APK tasodifan chiqmasin.
    val keystoreProps = Properties().apply {
        val f = rootProject.file("key.properties")
        if (f.exists()) f.inputStream().use { load(it) }
    }
    signingConfigs {
        if (keystoreProps.getProperty("storeFile") != null) {
            create("release") {
                storeFile = file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    val wantsRelease = gradle.startParameter.taskNames.any { it.contains("Release") }
    if (wantsRelease && keystoreProps.getProperty("storeFile") == null) {
        throw GradleException("Release build uchun android/key.properties kerak (README → Android build).")
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}
