# Plano de portabilidade

## Gate 0 — baseline
Clonar upstream localmente e registrar git rev-parse HEAD. O README upstream indica reactivedrop_public como branch atual e reactivedrop_vs13.sln para Visual Studio. Confirmar branch e instruções no checkout. Compilar Release Windows; registrar logs, arquitetura dos módulos e dependências importadas (dumpbin /dependents e /imports). Não confundir SDK com engine.

## Gate 1 — inventário
Executar python tools/audit_sdk.py CAMINHO_SDK > audit.json. Verificar referências a Win32, D3D, Steamworks, assembly x86, projetos Visual Studio e bibliotecas pré-compiladas. A análise textual não substitui análise de linker/ABI. Identificar interfaces CreateInterface, versões de interface e dependências transitivas.

## Gate 2 — Android
Instalar NDK e CMake. Executar:
    cmake -S android-probe -B build/android -G Ninja -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-26
    cmake --build build/android
Verificar ELF AArch64 com llvm-readelf -h. A prova só valida toolchain e ABI básica; não carrega código do jogo. A API 26 é escolha experimental, revisável.

## Gate 3 — engine
Obter uma implementação autorizada que satisfaça interfaces do SDK, ou interromper port direto e avaliar alternativas. Não usar código vazado. Mapear VPhysics, filesystem, renderer, áudio, Steamworks e networking; confirmar cada dependência antes de substituir. Não assumir que Source SDK 2013 é compatível.

## Gate 4 — integração
Somente após Gate 3: bootstrap Android, lifecycle, assets locais legitimamente obtidos, renderização, input touch, mapa de teste offline, desempenho e estabilidade. Crossplay é etapa posterior, depende de compatibilidade de protocolo e autorização; não testar em servidores ranqueados.

## Critério de sucesso inicial
Build Android ARM64 reproduzível, relatório de interfaces e decisão documentada sobre engine. Nenhum APK jogável prometido.
