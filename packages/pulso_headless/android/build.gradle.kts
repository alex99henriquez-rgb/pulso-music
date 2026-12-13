group = "com.nexodigital.pulsoheadless"
version = "1.0"

plugins {
    id("com.android.library")
}

android {
    namespace = "com.nexodigital.pulsoheadless"
    compileSdk = 36

    defaultConfig {
        minSdk = 21
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
