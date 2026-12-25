// For GitHub's runners. They share addresses, and Maven Central turns such an address away when it
// asks too often (429), so Google's mirror of Maven Central is asked first.
val mirror = "https://maven-central.storage-download.googleapis.com/maven2"

beforeSettings {
    pluginManagement.repositories.maven(mirror)
    dependencyResolutionManagement.repositories.maven(mirror)
}

allprojects {
    tasks.withType<Test>().configureEach {
        maxParallelForks = 2
        // Robolectric downloads its Android versions while the tests run.
        systemProperty("robolectric.dependency.repo.url", mirror)
    }
}
