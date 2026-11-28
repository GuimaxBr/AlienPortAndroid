#include <dlfcn.h>
#include <cstdio>
using Factory = void* (*)(const char*, int*);
int main(int argc, char** argv) {
    if (argc != 3) {
        std::fprintf(stderr, "usage: engine_probe /absolute/path/module.so InterfaceVersion\n");
        return 64;
    }
    void* handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        std::fprintf(stderr, "dlopen: %s\n", dlerror());
        return 2;
    }
    dlerror();
    auto factory = reinterpret_cast<Factory>(dlsym(handle, "CreateInterface"));
    const char* error = dlerror();
    if (error || !factory) {
        std::fprintf(stderr, "CreateInterface unavailable: %s\n", error ? error : "null");
        dlclose(handle);
        return 3;
    }
    int code = -1;
    void* result = factory(argv[2], &code);
    bool accepted = result != nullptr && code == 0;
    std::printf("interface=%s accepted=%d code=%d\n", argv[2], accepted, code);
    dlclose(handle);
    return accepted ? 0 : 4;
}
