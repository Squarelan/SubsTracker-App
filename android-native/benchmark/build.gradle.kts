plugins {
    alias(libs.plugins.android.test)
}

android {
    namespace = "dev.sqdevs.substracker.benchmark"
    compileSdk = 37
    defaultConfig { minSdk = 24; targetSdk = 36 }
    targetProjectPath = ":app"
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation(libs.androidx.benchmark.macro.junit4)
    implementation(libs.androidx.junit)
    implementation(libs.androidx.uiautomator)
}
