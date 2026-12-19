plugins {
    id("com.android.application")

    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "vn.aevor.aevor"
    compileSdk = 36
    packaging.jniLibs.useLegacyPackaging = true

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {

        applicationId = "vn.aevor.aevor"

        minSdk = 29
        targetSdk = 36

        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val signingPass = System.getenv("AEVOR_PASSWORD")
    if (signingPass != null) {
        signingConfigs.create("localRelease") {
            storeFile = file(System.getenv("AEVOR_KEY"))
            storePassword = signingPass
            keyAlias = "aevor"
            keyPassword = signingPass
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("localRelease")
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
