import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties").takeIf { it.isFile }
    ?: file(System.getProperty("user.home") + "/.android/exmind/key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}
val releaseKeyFile = if (hasReleaseKeystore) {
    keystoreProperties.getProperty("storeFile")?.let { rawStore ->
        File(rawStore).takeIf(File::isAbsolute) ?: File(keystorePropertiesFile.parentFile, rawStore)
    }
} else {
    null
}

android {
    namespace = "cn.hljup.exmind"
    compileSdk = maxOf(flutter.compileSdkVersion, 35)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "cn.hljup.exmind"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = maxOf(flutter.targetSdkVersion, 35)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (hasReleaseKeystore) {
                storeFile = releaseKeyFile
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// 所有 APK 和 AAB 共用同一发布证书，调试构建无需发布密钥。
val expectedDigest = rootProject.file("release-cert.sha256").readText().trim()
val verifyReleaseCertificate = tasks.register("verifyReleaseCertificate") {
    doLast {
        val keyFile = releaseKeyFile
        check(keyFile != null && keyFile.isFile &&
            listOf("storePassword", "keyAlias", "keyPassword").all {
                !keystoreProperties.getProperty(it).isNullOrBlank()
            }) { "Missing Android release signing credentials. See android/key.properties or ~/.android/exmind/key.properties." }
        val store = KeyStore.getInstance(keyFile, keystoreProperties.getProperty("storePassword").toCharArray())
        val alias = keystoreProperties.getProperty("keyAlias")
        check(store.isKeyEntry(alias)) { "Missing Android release key alias" }
        val digest = MessageDigest.getInstance("SHA-256").digest(store.getCertificate(alias).encoded)
            .joinToString("") { "%02x".format(it) }
        check(digest == expectedDigest) { "Unexpected Android release certificate SHA-256: $digest" }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(verifyReleaseCertificate)
}
