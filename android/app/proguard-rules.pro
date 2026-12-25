# RustDroid keep rules for the release build.

# The Android framework instantiates these classes by name from the manifest.
# AGP keeps the manifest components already; the rules are repeated because a
# reflective entry point inside them would otherwise be renamed.
-keep class dev.masum.rustdroid.MainActivity { *; }
-keep class dev.masum.rustdroid.RustDroidService { *; }

# The Flutter embedding loads the engine libraries; its classes are referenced
# by name from the framework.
-keep class io.flutter.embedding.** { *; }

# The Flutter embedding references Play Core for deferred components.
# RustDroid is distributed as a direct APK and never uses deferred
# components, so the optional classes are simply absent.
-dontwarn com.google.android.play.core.**
