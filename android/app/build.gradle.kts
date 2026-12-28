plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

android {
    namespace = "com.example.chat_app"
    compileSdk = flutter.compileSdkVersion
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
        applicationId = "com.example.chat_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The distribution key must be supplied by the owner, never a debug key.
    val releaseStore = System.getenv("CHATX_KEYSTORE")
    if (releaseStore != null) {
        signingConfigs.create("distribution") {
            storeFile = file(releaseStore)
            storePassword = System.getenv("CHATX_STORE_PASSWORD")
            keyAlias = System.getenv("CHATX_KEY_ALIAS")
            keyPassword = System.getenv("CHATX_KEY_PASSWORD")
        }
    }
    buildTypes {
        release {
            if (releaseStore != null) signingConfig = signingConfigs.getByName("distribution")
        }
    }
}

gradle.taskGraph.whenReady {
    if (allTasks.any { it.path.startsWith(":app:") && it.name.contains("release", true) }) {
        listOf("CHATX_KEYSTORE","CHATX_STORE_PASSWORD","CHATX_KEY_ALIAS","CHATX_KEY_PASSWORD").forEach {
            require(!System.getenv(it).isNullOrBlank()) { "Missing signing variable $it" }
        }
    }
}

flutter {
    source = "../.."
}
