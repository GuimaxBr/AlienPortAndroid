# AlienPortAndroid

Pesquisa independente de viabilidade de um port Android ARM64 de Alien Swarm: Reactive Drop. Não é um port funcional nem um projeto oficial da Valve ou Reactive Drop Team.

## Estado
Fase 0: auditoria de dependências e prova de compilação Android NDK. O SDK público gera client.dll, server.dll e missionchooser.dll; não fornece uma engine Android completa.

## Estratégia
1. Reproduzir build Windows original e fixar revisão upstream.
2. Inventariar interfaces e bibliotecas necessárias.
3. Verificar disponibilidade legal de uma engine compatível.
4. Validar ABI ARM64 e carregamento de módulos; só então investigar renderização, entrada e rede.

Veja [plano técnico](docs/PORTING.md) e [ferramenta de auditoria](tools/audit_sdk.py). O diretório android-probe é um teste NDK independente, não o jogo.

## Upstream
https://github.com/ReactiveDrop/reactivedrop_public_src

O README upstream informa que a licença do Alien Swarm SDK não foi explicitamente especificada pela Valve. Não redistribuímos código, assets ou binários upstream neste repositório enquanto os direitos não forem esclarecidos. Não usar em servidores ranqueados nem contornar anticheat.

## APK com mapa original (uso local)
Veja [guia de compilação pessoal](docs/PERSONAL-APK.md). A CI pública não incorpora arquivos do jogo.
