# R8 in AGP 9 strips the constructor Room loads by reflection (WorkManager crashes on launch without it).
-keep class * extends androidx.room.RoomDatabase { <init>(); }
