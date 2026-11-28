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
