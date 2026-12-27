# Reminders: flutter_local_notifications saves scheduled alerts with Gson,
# which needs generic type info that R8 strips in release builds otherwise.
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep public class * implements java.lang.reflect.Type

# Incoming call screen ("Call me" and real calls).
-keep class com.hiennv.flutter_callkit_incoming.** { *; }
