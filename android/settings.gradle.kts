pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }
        mavenCentral()
        gradlePluginPortal()
    }
}

// Redirect Maven Central lookups across plugin subprojects (including their
// buildscript repositories) to Google's official Maven Central mirror when
// repo.maven.apache.org resets connections.
gradle.beforeProject {
    buildscript.repositories.all {
        if (this is org.gradle.api.artifacts.repositories.MavenArtifactRepository &&
            url.toString().contains("repo.maven.apache.org")
        ) {
            setUrl("https://maven-central.storage-download.googleapis.com/maven2/")
        }
    }
    buildscript.configurations.all {
        resolutionStrategy.eachDependency {
            if (requested.group == "org.jetbrains.kotlin" &&
                requested.name == "kotlin-gradle-plugin"
            ) {
                useVersion("2.4.20")
            }
            if (requested.group == "com.android.tools.build" &&
                requested.name == "gradle"
            ) {
                useVersion("9.3.1")
            }
        }
    }
    repositories.all {
        if (this is org.gradle.api.artifacts.repositories.MavenArtifactRepository &&
            url.toString().contains("repo.maven.apache.org")
        ) {
            setUrl("https://maven-central.storage-download.googleapis.com/maven2/")
        }
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")
