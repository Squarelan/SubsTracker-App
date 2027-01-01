pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "SubsTrackerNative"
include(
    ":domain",
    ":data",
    ":design",
    ":platform",
    ":migration",
    ":feature:auth",
    ":feature:subscriptions",
    ":feature:dashboard",
    ":feature:logs",
    ":feature:settings",
    ":app",
    ":benchmark"
)
