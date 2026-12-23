# Preserve JNI native bridge method names for whisper.cpp and sherpa-onnx
-keep class com.localecho.app.** { *; }
-keep class com.k2fsa.sherpa.onnx.** { *; }
-keep class io.flutter.** { *; }
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }
-keep class com.github.dart_lang.** { *; }
-keep class androidx.work.** { *; }
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keepclasseswithmembernames class * {
    native <methods>;
}
