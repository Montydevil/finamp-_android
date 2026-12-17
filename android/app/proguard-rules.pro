# Widget shuffle/repeat actions read the running AudioService and its media session by name.
-keep class com.ryanheise.audioservice.AudioService { *; }

# Glance recreates action callbacks by class name when a widget button is tapped.
-keep class * implements androidx.glance.appwidget.action.ActionCallback { <init>(); }
-keep class com.unicornsonlsd.finamp.ToggleShuffleAction { *; }
-keep class com.unicornsonlsd.finamp.ToggleRepeatAction { *; }
