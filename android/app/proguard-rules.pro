# Minification is off for now (see README). If you enable it, keep kotlinx.serialization
# metadata for the @Serializable row classes in com.lifewheel.app.data.
-keepattributes *Annotation*, InnerClasses
-keep,includedescriptorclasses class com.lifewheel.app.**$$serializer { *; }
-keepclassmembers class com.lifewheel.app.** { *** Companion; }
