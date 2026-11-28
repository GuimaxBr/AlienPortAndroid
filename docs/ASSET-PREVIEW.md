# Asset preview v0.2

User-reported device validation of v0.1: Android API 30, arm64-v8a, accepted/rejected/missing factory/load failure all as expected.

v0.2 adds Android Storage Access Framework file selection, bounded reads (64 MiB), VPK v1/v2 directory listing, and BSP v19–21 uncompressed vertex/edge inspection. GLES 3.0 draws lines with drag rotation. No proprietary content included.

Copy a legally obtained .bsp or *_dir.vpk to the device and select it via Abrir BSP ou VPK. BSP preview is an all-edge diagnostic, not faithful world rendering; may show unused or internal edges. VPK index does not read external archives or extract content. Compressed BSP lumps, materials, faces, VTF, visibility, collision, entities and gameplay are not implemented. Large maps or nonstandard variants may be rejected. Device GL driver compatibility not yet validated.

CI compiles synthetic parser tests, then builds the APK. Real Reactive Drop map testing remains necessary.
