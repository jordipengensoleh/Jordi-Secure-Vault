# Keep Flutter wrapper & MainActivity
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.kursconverter.app.** { *; }

# Keep flutter_secure_storage / Google Tink / AndroidX Security
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.google.crypto.tink.** { *; }
-keep class androidx.security.crypto.** { *; }

# Keep photo_manager / Glide
-keep class com.fluttercandies.photo_manager.** { *; }
-keep public class * implements com.bumptech.glide.module.GlideModule
-keep class * extends com.bumptech.glide.module.AppGlideModule {
    <init>(...);
}

# Keep ExoPlayer / Media3 (video_player_android)
-keep class androidx.media3.** { *; }
