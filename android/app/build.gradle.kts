import com.android.build.gradle.internal.api.ApkVariantOutputImpl
import org.jetbrains.kotlin.konan.properties.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose") apply false
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val agpMajorVersion = com.android.Version.ANDROID_GRADLE_PLUGIN_VERSION
    .substringBefore('.')
    .toInt()
val builtInKotlinProperty = providers.gradleProperty("android.builtInKotlin").orNull
val isBuiltInKotlinEnabled = agpMajorVersion >= 9 &&
        (builtInKotlinProperty == null || builtInKotlinProperty.toBoolean())
if (!isBuiltInKotlinEnabled) {
    apply(plugin = "org.jetbrains.kotlin.android")
}
apply(plugin = "org.jetbrains.kotlin.plugin.compose")

// Keep the JVM namespace stable for the generated JNI bindings.
val pixelChannel = providers.gradleProperty("pixel10").orNull
require(pixelChannel == null || pixelChannel == "stable")
require(pixelChannel == null || !project.hasProperty("dev"))
// Only the isolated x86_64 playback fixture can run on an older CI image.
val pixelSmoke = providers.gradleProperty("pixelSmoke").orNull == "true"
require(!pixelSmoke || (pixelChannel == "stable" &&
    providers.gradleProperty("target-platform").orNull == "android-x64"))
val pixelProfile = providers.gradleProperty("pixelProfile").orNull == "true"
require(!pixelProfile || (pixelChannel == "stable" && !pixelSmoke))
val appId = when (pixelChannel) {
    "stable" -> "io.github.treedllycoder.pilipixel10"
    else -> "com.example.pilinara"
}

android {
    namespace = "com.example.pilinara"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    if (pixelProfile) {
        sourceSets.getByName("release").manifest.srcFile("src/pixelProfile/AndroidManifest.xml")
    }
    if (pixelSmoke) {
        // The loopback AVD fixture is HTTP only. Never merge its exceptions
        // into the installable app or the benchmark target.
        sourceSets.getByName("release").apply {
            manifest.srcFile("src/pixelSmoke/AndroidManifest.xml")
            res.srcDir("src/pixelSmoke/res")
        }
    }
    defaultConfig {
        applicationId = if (pixelProfile) "$appId.bench" else appId
        manifestPlaceholders["appLabel"] = when (pixelChannel) {
            "stable" -> "PiliPixel"
            else -> "@string/app_name"
        }
        manifestPlaceholders["appLauncherIcon"] =
            if (pixelChannel == "stable") "@mipmap/pilipixel" else "@mipmap/ic_launcher"
        manifestPlaceholders["appLaunchTheme"] =
            if (pixelChannel == "stable") "@style/PiliPixelLaunchTheme" else "@style/LaunchTheme"
        minSdk = when {
            pixelChannel == null -> flutter.minSdkVersion
            pixelSmoke -> 35
            else -> 37
        }
        targetSdk = 37
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packagingOptions.jniLibs.useLegacyPackaging = true
    // Exercise the same compressed DEX layout in the Pixel emulator APK.
    if (pixelChannel != null) packaging.dex.useLegacyPackaging = true

    val keyProperties = Properties().also {
        val properties = rootProject.file("key.properties")
        if (pixelChannel == null && properties.exists())
            it.load(properties.inputStream())
    }

    val config = keyProperties.getProperty("storeFile")?.let {
        signingConfigs.create("release") {
            storeFile = file(it)
            storePassword = keyProperties.getProperty("storePassword")
            keyAlias = keyProperties.getProperty("keyAlias")
            keyPassword = keyProperties.getProperty("keyPassword")
            enableV1Signing = true
            enableV2Signing = true
        }
    }

    buildFeatures {
        resValues = true
        compose = true
    }

    buildTypes {
        all {
            // Sign the aligned release outside Gradle. No ephemeral debug key
            // may sign an installable PiliPixel package.
            signingConfig = if (pixelChannel == null) {
                config ?: signingConfigs["debug"]
            } else {
                null
            }
        }
        release {
            if (project.hasProperty("dev")) {
                applicationIdSuffix = ".dev"
                resValue(
                    type = "string",
                    name = "app_name",
                    value = "PiliNara dev",
                )
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        debug {
            applicationIdSuffix = ".debug"
        }
    }

    applicationVariants.all {
        val variant = this
        variant.outputs.forEach { output ->
            (output as ApkVariantOutputImpl).versionCodeOverride = flutter.versionCode
        }
    }
}

// Flutter 3.47.9 forwards the app's minSdk to the JNI native asset build
// hook. Its NDK r27 sysroot stops at API 35. Limit just that compiler
// input, leaving minSdk/targetSdk and the packaged manifest at API 37.
if (pixelChannel == "stable" && !pixelSmoke) {
    afterEvaluate {
        tasks.withType<com.flutter.gradle.tasks.FlutterTask>().configureEach {
            minSdkVersion = 35
            logger.lifecycle("PiliPixel native assets: API 35, Android application: API 37")
        }
    }
}

androidComponents.onVariants { variant ->
    variant.resValues.put(
        variant.makeResValueKey("string", "shortcut_package"),
        variant.applicationId.map { com.android.build.api.variant.ResValue(it) }
    )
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
    val media3 = "1.11.2"
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.compose.material3:material3:1.5.0")
    implementation("androidx.core:core-ktx:1.17.0")
}
