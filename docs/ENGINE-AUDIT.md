# Auditoria inicial da engine

Inspeção parcial da branch reactivedrop_beta (revisão ainda não fixada).
- src/public/tier1/interface.h: caminho POSIX usa dlfcn.h, dlopen/dlsym; CreateInterface é uma factory versionada.
- src/public/eiface.h: VEngineServer022, interface virtual entre engine e servidor.
- src/public/engine/ivmodelinfo.h: VModelInfoClient004 e VModelInfoServer002.
- README.md: build Windows gera client.dll, server.dll, missionchooser.dll; engine completa não fornecida.

URLs: https://github.com/ReactiveDrop/reactivedrop_public_src/tree/reactivedrop_beta/src/public

Compatibilidade POSIX não implica Android/Bionic. Investigar ABI C++, vtables, alinhamento, tipos dependentes de ponteiro, SSE, bibliotecas tier0/vstdlib e dependências transitivas. Não implementar interfaces fictícias como se fossem uma engine funcional.

Status: auditoria parcial, nenhuma engine compatível autorizada identificada. Gates de integração do jogo, renderização, mapas e crossplay bloqueados até resolução.

## Local binary inventory

Added tools/runtime_inventory.py: parses PE headers and normal/delay import tables without loading or executing modules. Local Windows integration test inspected 16 original game/engine modules in the installed game. All 16 were PE32 x86, including reactivedrop.exe, engine.dll, client.dll, server.dll, missionchooser.dll, tier0.dll, vstdlib.dll, vphysics.dll, shaderapidx9.dll, materialsystem.dll and others. The shader backend imports d3d9.dll; client imports dsound.dll, steam_api.dll and Win32 components. Engine imports tier0/vstdlib, Steam API and Win32 networking/system APIs. This is direct-import evidence only; dynamically loaded dependencies and C++ ABI/version contracts remain to be audited. Native Android dlopen cannot load these Windows x86 binaries directly. No compatible authorized ARM64 engine identified; no game binaries executed or copied into the project. A compatibility-layer experiment would be a distinct path, not a native port.
