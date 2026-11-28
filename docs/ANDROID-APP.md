# Android diagnostics application

This is an original diagnostic app, not a playable port. It bundles only the two original test fixtures and JNI diagnostics. No permissions, game assets, engine or remote code loading.

Build with JDK 17, Gradle 8.9, Android SDK 35, NDK 27.2.12479018 and CMake 3.22.1:
    gradle -p android-app :app:assembleDebug
Install on an ARM64 Android API 26+ device:
    adb install -r android-app/app/build/outputs/apk/debug/app-debug.apk

Expected results: ACCEPTED for PortProbe001, REJECTED for VEngineServer022, FACTORY_MISSING for the second fixture, LOAD_FAILED for an absent library. The app reports device ABI and Android API. These are expected, not verified device results. No virtual engine methods are invoked.

CI builds and checks APK contents; it does not execute the APK. Device testing and an authorized compatible engine remain prerequisites.
