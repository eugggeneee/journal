group = "eugggeneee.journal.tracking"
version = "1.0"
buildscript {
    repositories { google(); mavenCentral() }
    dependencies { classpath("com.android.tools.build:gradle:9.3.1") }
}
plugins { id("com.android.library") }
android {
    namespace = "eugggeneee.journal.tracking"
    compileSdk = 36
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    defaultConfig { minSdk = 24 }
}
