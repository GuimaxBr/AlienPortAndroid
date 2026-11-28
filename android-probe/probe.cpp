#include <cstdint>
static_assert(sizeof(void*) == 8, "Expected 64-bit ABI");
#if !defined(__aarch64__) || !defined(__ANDROID__)
#error Expected Android AArch64
#endif
extern "C" __attribute__((visibility("default"))) std::uint32_t alien_port_probe_abi() noexcept {
    return 1u;
}
