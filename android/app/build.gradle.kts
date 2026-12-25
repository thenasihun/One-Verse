import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

// Statistics and crash reports. The config is not in the repository, so a
// build without it (a fork) works and sends nothing.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
} else {
    println("⚠ google-services.json not found. This build has no statistics or crash reports.")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.nasihun.oneverse"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.0.12077973"

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.nasihun.oneverse"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // --------------- SIGNING -----------------
    val keystoreFilePath = keystoreProperties["storeFile"] as String?
    val sfile = keystoreFilePath?.let { file(it) }
    val alias = keystoreProperties["keyAlias"] as String?
    val password = keystoreProperties["keyPassword"] as String?
    val spasswords = keystoreProperties["storePassword"] as String?

    val hasReleaseKeystore = alias != null &&
        password != null &&
        spasswords != null &&
        sfile != null &&
        sfile.exists()

    signingConfigs {
        create("release") {
            if (hasReleaseKeystore) {
                storeFile = sfile
                keyAlias = alias
                keyPassword = password
                storePassword = spasswords

                println("✔ Using release keystore")
            } else {
                println("⚠ Keystore not found. Release will use debug signing (NOT uploadable to Play Store).")
            }
        }
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName(if (hasReleaseKeystore) "release" else "debug")
            
            isMinifyEnabled = true 
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // FileProvider, for the share studio's WhatsApp Status button.
    implementation("androidx.core:core-ktx:1.13.1")
    // The update reminder: PlayUpdates.kt.
    implementation("com.google.android.play:app-update:2.1.0")
}