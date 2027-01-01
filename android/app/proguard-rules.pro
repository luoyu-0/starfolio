# Keep ML Kit core, DI components, text recognition, and bundled Chinese model classes
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google.firebase.components.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.internal.mlkit_**
-dontwarn com.google.firebase.components.**

# Keep Starfolio native channels, activities, and DocumentsProvider
-keep class com.starfolio.album.** { *; }

# Keep WorkManager worker classes invoked via reflection
-keep class androidx.work.** { *; }
-keep class dev.fluttercommunity.workmanager.** { *; }
-dontwarn dev.fluttercommunity.workmanager.**
