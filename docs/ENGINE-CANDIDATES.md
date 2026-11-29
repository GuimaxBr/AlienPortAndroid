# Decisão de engine — 2026-11-28

Nenhuma engine comprovadamente compatível com Reactive Drop em Android ARM64 foi encontrada.

- SauceEngine: https://github.com/PiskaBobraStudios/SauceEngine — reimplementação independente declarada; README documenta Windows x64, OpenGL, GLFW e Jolt. Não há licença explícita visível na raiz consultada; obter autorização antes de incorporar. Não há evidência de suporte às interfaces do Reactive Drop. Não executar como administrador.
- P2Android: https://github.com/F1xTrack/P2Android — hub de pesquisa, não um port confirmado de Alien Swarm. A engine vinculada declara origem em código vazado; não incorporar.
- Source SDK 2012: https://github.com/nn-firc/source-sdk-2012 — instruções ARM64, mas Alien Swarm explicitamente marcado como não suportado; procedência da engine não validada.
- Xash3D FWGS: GoldSrc, não Source 1.
- SDK oficial: fornece módulos do jogo, não runtime Android completo.

## Próximo teste concreto
Executar tools/check_engine.py contra bibliotecas ELF de uma engine obtida com autorização. Verificar arquitetura AArch64 e símbolos exportados. Isto é triagem estática, não prova de ABI, interfaces, renderização ou execução.

A etapa posterior é carregar módulos com dlopen no Android, consultar CreateInterface com versões exatas e validar ABI e comportamento com testes isolados. Não chamar métodos virtuais sem validar layout. Sem runtime compatível e autorização, o gate da engine permanece bloqueado.

Contato técnico: https://developer.reactivedrop.com/faq.html e sourceengine@valvesoftware.com (nenhuma mensagem enviada).

## Parallel compatibility experiment (not native)

Official developer FAQ explicitly identifies the 2010 engine branch as non-public: https://developer.reactivedrop.com/faq.html. Public game modules alone do not solve this dependency. The same FAQ describes Wine/Proton for Windows dedicated server binaries on Linux, not guaranteed client compatibility on Android.

A separate local compatibility test is worth investigating: upstream https://github.com/brunodev85/winlator (Wine, Box86/Box64, Mesa). The A50 reports Android 11 and arm64-v8a plus armeabi-v7a. Start with an official release, verify provenance, use a graphics backend suited to Mali (e.g. VirGL/WineD3D where supported), low resolution and normal Steam installation/login. Confirm an ordinary offline/single-player launch and measure performance before any integration decision. Do not bypass Steam, anti-cheat or ranked-server restrictions. A compatibility-layer solution is not a native ARM64 Source port. Not installed or tested: current MCP tools are scoped to the project APK and cannot install/manage an unrelated app or transfer the full game. Batch any necessary authorization and manual setup later. No unofficial GPU driver installation or device modifications planned.

## Decisão posterior do usuário
Experimento Winlator arquivado e fora da fila ativa. O projeto seguirá exclusivamente a rota Android ARM64 nativa, sem Wine ou tradução x86. Preservar documentação histórica somente como referência. Engine Source original permanece indisponível; continuar runtime próprio independente.
