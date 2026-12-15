# Spotify Android SDK (App Remote & Auth) R8/ProGuard rules
-dontwarn com.fasterxml.jackson.**
-dontwarn com.spotify.base.annotations.NotNull

-keep class com.spotify.android.appremote.** { *; }
-keep class com.spotify.protocol.types.** { *; }
-keep class com.spotify.protocol.mappers.** { *; }
-keep class com.spotify.sdk.android.auth.** { *; }
