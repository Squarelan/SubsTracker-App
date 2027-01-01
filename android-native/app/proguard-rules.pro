# SubsTracker Android native release rules
-keepattributes Signature,InnerClasses,EnclosingMethod,*Annotation*
-keepclassmembers @kotlinx.serialization.Serializable class * {
    *** Companion;
    *** serializer(...);
}
-keepclasseswithmembers class * {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class **$$serializer { *; }
-dontwarn okhttp3.**
-dontwarn okio.**
