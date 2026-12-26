allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")

    // Some Flutter plugins still declare an old compileSdk. The Android
    // modules of package:jni declare compileSdk 35, which would require every
    // Android SDK installation to carry that exact platform package. Compile
    // them against the SDK of the app instead. The override is scoped by name
    // so no other module is changed.
    //
    // It runs after the evaluation of the plugin: the plugin sets its own
    // compileSdk while its build script is evaluated, an override that runs
    // earlier would simply be overwritten.
    if (name == "jni" || name == "jni_flutter") {
        afterEvaluate {
            extensions.findByName("android")?.let { android ->
                val methods = android.javaClass.methods.filter { method ->
                    val types = method.parameterTypes
                    (method.name == "compileSdkVersion" ||
                        method.name == "setCompileSdkVersion" ||
                        method.name == "setCompileSdk") &&
                        types.size == 1
                }
                // The integer setter is preferred: the string setter expects
                // a platform hash like "android-36", not a bare number.
                val setter = methods.firstOrNull {
                    it.parameterTypes[0] == Int::class.javaPrimitiveType
                } ?: methods.firstOrNull {
                    it.parameterTypes[0] == Int::class.javaObjectType
                } ?: methods.firstOrNull {
                    it.parameterTypes[0] == String::class.java
                }
                if (setter != null) {
                    val value: Any =
                        if (setter.parameterTypes[0] == String::class.java) "android-36" else 36
                    setter.invoke(android, value)
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

