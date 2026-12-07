# Flutter wrapper & engine keep rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Preserve generic type signatures for Gson / scheduled notifications
-keepattributes Signature, InnerClasses, EnclosingMethod, *Annotation*

# flutter_local_notifications & Gson TypeToken (prevents R8 crash on scheduled reminders)
-keep class com.dexterous.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken

# Google Play Billing Client
-keep class com.android.billingclient.api.** { *; }
