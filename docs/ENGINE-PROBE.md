# Dynamic module probe

Only run trusted, authorized binaries: dlopen executes library initialization and CreateInterface invokes foreign code. The fixture is original and deliberately does NOT implement any Valve interface.

Linux host:
    cmake -S engine-probe -B build/engine
    cmake --build build/engine
    ctest --test-dir build/engine --output-on-failure

Android ARM64:
    cmake -S engine-probe -B build/engine-android -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-26 -DANDROID_STL=c++_static
    cmake --build build/engine-android
    adb shell mkdir -p /data/local/tmp/alienprobe
    adb push build/engine-android/engine_probe build/engine-android/libfixture.so /data/local/tmp/alienprobe/
    adb shell chmod 755 /data/local/tmp/alienprobe/engine_probe
    adb shell /data/local/tmp/alienprobe/engine_probe /data/local/tmp/alienprobe/libfixture.so PortProbe001

Expected exit 0. Unknown interface exits 4; missing factory exits 3; load failure exits 2.
For real candidates, first inspect ELF and dependencies with check_engine.py. Only query known factory contracts with authorization. A non-null result is NOT proof of ABI or engine compatibility. No actual game modules or runtime are included.
