plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

val iosParity = providers.gradleProperty("iosParity").orNull == "true"

android {
    namespace = "dev.sqdevs.substracker_app"
    compileSdk = 37

    val gitSha = providers.exec {
        workingDir = rootProject.projectDir.parentFile ?: rootProject.projectDir
        commandLine("git", "rev-parse", "--short=7", "HEAD")
        isIgnoreExitValue = true
    }.standardOutput.asText.map { text ->
        val clean = text.trim()
        if (clean.matches(Regex("[0-9a-fA-F]{7,40}"))) clean else "unknown"
    }.orElse("unknown").get()

    defaultConfig {
        applicationId = "dev.sqdevs.substracker"
        minSdk = 24
        targetSdk = 36
        versionCode = 3006
        versionName = "2.0.0-native.preview.7-proto"
        buildConfigField("String", "GIT_SHA", "\"$gitSha\"")
        buildConfigField("boolean", "IOS_PARITY", "false")
        buildConfigField("String", "DEEP_LINK_SCHEME", "\"substracker\"")
        manifestPlaceholders["appLabel"] = "SubsTracker"
        manifestPlaceholders["deepLinkScheme"] = "substracker"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        vectorDrawables { useSupportLibrary = true }
    }

    buildFeatures { compose = true; buildConfig = true }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Preview/test signing is strictly isolated from release signing.
    // The public preview-test.jks key is only ever attached to debug/qa/benchmark variants.
    // A release APK is signed only when an external production keystore is supplied via
    // RELEASE_STORE_FILE / RELEASE_STORE_PASSWORD / RELEASE_KEY_ALIAS / RELEASE_KEY_PASSWORD
    // (Gradle properties or environment variables). Otherwise assembleRelease emits an
    // unsigned APK and never falls back to the public preview key.
    val releaseStoreFile = providers.gradleProperty("RELEASE_STORE_FILE").orNull
        ?: System.getenv("RELEASE_STORE_FILE")
    val releaseStorePassword = providers.gradleProperty("RELEASE_STORE_PASSWORD").orNull
        ?: System.getenv("RELEASE_STORE_PASSWORD")
    val releaseKeyAlias = providers.gradleProperty("RELEASE_KEY_ALIAS").orNull
        ?: System.getenv("RELEASE_KEY_ALIAS")
    val releaseKeyPassword = providers.gradleProperty("RELEASE_KEY_PASSWORD").orNull
        ?: System.getenv("RELEASE_KEY_PASSWORD")
    val previewKeyFile = rootProject.file("keystore/preview-test.jks")
    val releaseSigning = !releaseStoreFile.isNullOrBlank() && !releaseStorePassword.isNullOrBlank() &&
        !releaseKeyAlias.isNullOrBlank() && !releaseKeyPassword.isNullOrBlank()

    signingConfigs {
        create("preview") {
            // Test-only preview key. Never use for production distribution/signing.
            storeFile = previewKeyFile
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
        if (releaseSigning) {
            val releaseFile = file(releaseStoreFile!!)
            require(releaseFile.canonicalPath != previewKeyFile.canonicalPath) {
                "RELEASE_STORE_FILE must not point at the public preview-test.jks key"
            }
            create("release") {
                storeFile = releaseFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".native.debug"
            versionNameSuffix = "-debug"
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("preview")
        }
        create("qa") {
            initWith(getByName("debug"))
            applicationIdSuffix = if (iosParity) ".native.iosref" else ".native.qa"
            versionNameSuffix = if (iosParity) "-iosref-qa" else "-qa"
            buildConfigField("boolean", "IOS_PARITY", iosParity.toString())
            buildConfigField("String", "DEEP_LINK_SCHEME", if (iosParity) "\"substracker-iosref\"" else "\"substracker\"")
            if (iosParity) {
                manifestPlaceholders["appLabel"] = "SubsTracker 对照"
                manifestPlaceholders["deepLinkScheme"] = "substracker-iosref"
            }
            matchingFallbacks += listOf("debug")
            isDebuggable = true
            signingConfig = signingConfigs.getByName("preview")
        }
        create("benchmark") {
            initWith(getByName("release"))
            applicationIdSuffix = ".native.benchmark"
            versionNameSuffix = "-benchmark"
            signingConfig = signingConfigs.getByName("preview")
            matchingFallbacks += listOf("release")
            isDebuggable = false
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Null when no production keystore is supplied -> unsigned release, never preview key.
            signingConfig = signingConfigs.findByName("release")
        }
    }

    testBuildType = "qa"

    testOptions {
        unitTests.isIncludeAndroidResources = true
        animationsDisabled = true
    }

    packaging {
        resources.excludes += setOf("/META-INF/{AL2.0,LGPL2.1}", "/META-INF/DEPENDENCIES")
    }
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

dependencies {
    implementation(project(":domain"))
    implementation(project(":data"))
    implementation(project(":design"))
    implementation(project(":platform"))
    implementation(project(":migration"))
    implementation(project(":feature:auth"))
    implementation(project(":feature:subscriptions"))
    implementation(project(":feature:dashboard"))
    implementation(project(":feature:logs"))
    implementation(project(":feature:settings"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.fragment.ktx)
    implementation(libs.androidx.window)
    implementation(libs.androidx.core.splashscreen)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.process)
    implementation(libs.androidx.navigation.compose)
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.foundation)
    implementation(libs.androidx.compose.material3)
    implementation(libs.miuix.ui)
    implementation(libs.miuix.preference)
    implementation(libs.miuix.icons)
    implementation(libs.okhttp)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.androidx.work.runtime.ktx)
    implementation(libs.androidx.biometric)
    implementation(libs.androidx.datastore.preferences)
    implementation(libs.androidx.room.runtime)
    coreLibraryDesugaring(libs.desugar.jdk.libs)
    debugImplementation(libs.androidx.compose.ui.tooling)
    debugImplementation(libs.androidx.compose.ui.test.manifest)
    add("qaImplementation", libs.androidx.compose.ui.test.manifest)
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.mockwebserver)
    androidTestImplementation(libs.androidx.junit)
    androidTestImplementation(libs.androidx.espresso.core)
    androidTestImplementation(libs.androidx.uiautomator)
    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation(libs.androidx.compose.ui.test.junit4)
    androidTestImplementation(libs.mockwebserver)
}
