#include <cstring>
// Original test fixture. Not a Valve interface or engine implementation.
extern "C" __attribute__((visibility("default"))) void* CreateInterface(const char* name, int* code) {
    static int token = 1;
    const bool supported = name && std::strcmp(name, "PortProbe001") == 0;
    if (code) *code = supported ? 0 : 1;
    return supported ? &token : nullptr;
}
