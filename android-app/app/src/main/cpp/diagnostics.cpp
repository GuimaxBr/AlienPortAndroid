#include <jni.h>
#include <dlfcn.h>
#include <string>
using Factory = void* (*)(const char*, int*);
static std::string probe(const char* path, const char* version) {
    void* handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        const char* error = dlerror();
        return std::string("LOAD_FAILED: ") + (error ? error : "unknown");
    }
    dlerror();
    auto factory = reinterpret_cast<Factory>(dlsym(handle, "CreateInterface"));
    const char* error = dlerror();
    if (error || !factory) {
        dlclose(handle);
        return "FACTORY_MISSING";
    }
    int code = -1;
    void* result = factory(version, &code);
    const bool accepted = result != nullptr && code == 0;
    dlclose(handle);
    return std::string(accepted ? "ACCEPTED" : "REJECTED") + " (code=" + std::to_string(code) + ")";
}
extern "C" JNIEXPORT jstring JNICALL Java_br_guimax_alienport_MainActivity_runProbe(JNIEnv* env, jclass, jstring path, jstring version) {
    if (!path || !version) return env->NewStringUTF("INVALID_ARGUMENT");
    const char* p = env->GetStringUTFChars(path, nullptr);
    if (!p) return nullptr;
    const char* v = env->GetStringUTFChars(version, nullptr);
    if (!v) { env->ReleaseStringUTFChars(path, p); return nullptr; }
    const auto result = probe(p, v);
    env->ReleaseStringUTFChars(version, v);
    env->ReleaseStringUTFChars(path, p);
    return env->NewStringUTF(result.c_str());
}
