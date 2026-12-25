import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// When `--target-platform` narrows the build to a subset of ABIs, drop the other
// ABIs' native libraries from the APK.
//
// Flutter filters its own libflutter.so and libapp.so when it copies them, but a
// plugin's .so arrive prebuilt -- in the AAR, and for this app in the vendored
// cargokit output -- and nothing downstream filters them. Setting abiFilters on
// the plugin projects does not reach them either: it worked for the `jni`
// package and did nothing for cargokit.
//
// Left alone, an arm64-only build carries an x86_64 librustdroid_core.so that no
// device it can install on would ever load. The .so are stored uncompressed, so
// that is APK bytes, not just uncompressed total.
//
// The platform names and their mapping to ABIs are Flutter's own
// (FlutterPluginConstants.PLATFORM_ARCH_MAP); android-x86 is absent because
// Flutter dropped it, so x86 is always excluded. With no --target-platform the
// property is unset, this is a no-op, and the fat APK is left alone.
val requestedAbis: List<String> =
    (project.findProperty("target-platform") as String?)
        ?.split(",")
        ?.map { it.trim() }
        ?.filter { it.isNotEmpty() }
        ?.mapNotNull {
            when (it) {
                "android-arm" -> "armeabi-v7a"
                "android-arm64" -> "arm64-v8a"
                "android-x64" -> "x86_64"
                else -> null
            }
        }
        ?.takeIf { it.isNotEmpty() }
        ?: emptyList()

val allAbis = setOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64")
val unwantedAbis = allAbis - requestedAbis.toSet()

// The release signing secrets come from android/key.properties (untracked) or
// from the environment of the CI. Without them the release build is signed
// with the debug key, so `flutter build apk --release` still works locally.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

fun signingSecret(name: String, environment: String): String? {
    val fromFile = keystoreProperties.getProperty(name)?.trim()
    if (!fromFile.isNullOrEmpty()) return fromFile
    val fromEnvironment = System.getenv(environment)?.trim()
    return fromEnvironment?.takeIf { it.isNotEmpty() }
}

val releaseStoreFile = signingSecret("storeFile", "RUSTDROID_KEYSTORE_PATH")

// The release signing is only usable when every secret is present and the
// keystore file exists: a partial configuration would otherwise fail with an
// opaque signing error instead of falling back to the debug key.
val releaseSigningComplete =
    releaseStoreFile != null &&
        file(releaseStoreFile).exists() &&
        signingSecret("storePassword", "RUSTDROID_KEYSTORE_PASSWORD") != null &&
        signingSecret("keyAlias", "RUSTDROID_KEY_ALIAS") != null &&
        signingSecret("keyPassword", "RUSTDROID_KEY_PASSWORD") != null

android {
    namespace = "dev.masum.rustdroid"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    packaging {
        jniLibs {
            // Extract `librustdroid_exec.so` into `nativeLibraryDir` so the
            // Rust backend can pass its path in `LD_PRELOAD`.
            useLegacyPackaging = true
            if (unwantedAbis.isNotEmpty()) {
                excludes += unwantedAbis.map { "lib/$it/**" }
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.masum.rustdroid"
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
        if (releaseSigningComplete) {
            create("release") {
                storeFile = file(releaseStoreFile!!)
                storePassword = signingSecret("storePassword", "RUSTDROID_KEYSTORE_PASSWORD")
                keyAlias = signingSecret("keyAlias", "RUSTDROID_KEY_ALIAS")
                keyPassword = signingSecret("keyPassword", "RUSTDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // A signed release APK is only possible with the keystore of the
            // distribution; the debug key keeps the local build working.
            signingConfig = if (releaseSigningComplete) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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
    // The pure helpers of the SAF import are covered by a plain JVM test.
    testImplementation("junit:junit:4.13.2")
}
