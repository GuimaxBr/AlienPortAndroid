# Auditoria inicial da engine

Inspeção parcial da branch reactivedrop_beta (revisão ainda não fixada).
- src/public/tier1/interface.h: caminho POSIX usa dlfcn.h, dlopen/dlsym; CreateInterface é uma factory versionada.
- src/public/eiface.h: VEngineServer022, interface virtual entre engine e servidor.
- src/public/engine/ivmodelinfo.h: VModelInfoClient004 e VModelInfoServer002.
- README.md: build Windows gera client.dll, server.dll, missionchooser.dll; engine completa não fornecida.

URLs: https://github.com/ReactiveDrop/reactivedrop_public_src/tree/reactivedrop_beta/src/public

Compatibilidade POSIX não implica Android/Bionic. Investigar ABI C++, vtables, alinhamento, tipos dependentes de ponteiro, SSE, bibliotecas tier0/vstdlib e dependências transitivas. Não implementar interfaces fictícias como se fossem uma engine funcional.

Status: auditoria parcial, nenhuma engine compatível autorizada identificada. Gates de integração do jogo, renderização, mapas e crossplay bloqueados até resolução.
