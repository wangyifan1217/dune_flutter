import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    // 不使用 com.huawei.agconnect 插件：与当前 AGP 9 / Flutter 插件 DSL 不兼容。
    // 华为 AppId 通过 AndroidManifest meta-data + agconnect-services.json 生效。
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    localProperties.load(FileInputStream(localPropertiesFile))
}

fun localProp(key: String, fallback: String): String =
    localProperties.getProperty(key)?.trim()?.takeIf { it.isNotEmpty() } ?: fallback

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "nova.dunes.dunes_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    sourceSets.getByName("main").jniLibs.srcDir("../../packages/kelivo/android/app/src/main/jniLibs")
    externalNativeBuild {
        cmake { path = file("../../packages/kelivo/android/app/src/main/cpp/CMakeLists.txt") }
    }
    packaging { jniLibs { useLegacyPackaging = true } }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "nova.dunes.dunes_app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // 腾讯云 TPNS：在 android/local.properties 配置 tpns.accessId / tpns.accessKey。
        // run-android.ps1 会自动读取并注入 --dart-define。
        manifestPlaceholders["XG_ACCESS_ID"] =
            localProp("tpns.accessId", "your_tpns_access_id")
        manifestPlaceholders["XG_ACCESS_KEY"] =
            localProp("tpns.accessKey", "your_tpns_access_key")
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        debug {
            // 厂商通道（华为等）要求正式签名；有 keystore 时 debug 也用同一把钥匙。
            if (hasReleaseKeystore) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
        release {
            signingConfig =
                if (hasReleaseKeystore) {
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

// release 只打手机 ARM 架构，须与 flutter build apk --target-platform android-arm,android-arm64 一致。
// ndk.abiFilters 会被 Flutter 插件覆盖，只能在打包时排除：否则插件的 x86_64 库还在而没有
// libflutter.so，x86_64 设备会选中该目录后启动崩溃。debug 不排除，模拟器照常运行。
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.excludes.addAll(listOf("lib/x86_64/**", "lib/x86/**"))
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
    implementation("org.tukaani:xz:1.10")
    testImplementation("junit:junit:4.13.2")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("com.tencent.tpns:tpns:1.4.4.6-release")
    // 华为厂商通道：版本与主 SDK 同系列；需配合 app/agconnect-services.json
    implementation("com.tencent.tpns:huawei:1.4.4.6-release")
    implementation("com.huawei.hms:push:6.12.0.300")
    implementation("me.leolin:ShortcutBadger:1.1.22@aar")
}

val fetchTurtleProot by tasks.registering(Exec::class) {
    val turtleRoot = rootProject.projectDir.parentFile.resolve("packages/kelivo")
    workingDir(turtleRoot)
    val gitBash = file("C:/Program Files/Git/bin/bash.exe")
    commandLine(if (gitBash.isFile) gitBash.absolutePath else "bash", turtleRoot.resolve("tool/fetch_proot.sh").absolutePath)
}
tasks.matching { it.name == "preBuild" }.configureEach { dependsOn(fetchTurtleProot) }
