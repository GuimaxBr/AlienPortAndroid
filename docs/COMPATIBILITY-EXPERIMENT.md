# Experimento de compatibilidade — 2026-11-28

## Objetivo e decisão
Priorizar a execução local do cliente Windows original antes de investir mais na reprodução de gameplay. Não confundir compatibilidade Windows-on-ARM com port Android nativo. O APK de diagnóstico atual permanece independente e preservado.

## Evidência atual
- PC: instalação Steam original completa quanto ao conjunto de sete módulos centrais verificados, 8125 arquivos, 7163698094 bytes. 16 módulos PE32 x86 inspecionados, nenhum ARM64.
- Quatro módulos importam steam_api.dll: bin/engine.dll, bin/launcher.dll, reactivedrop/bin/client.dll, reactivedrop/bin/server.dll. Importação não prova que todas as funções sejam indispensáveis ao modo offline; usar Steam normalmente.
- Dependências externas incluem D3D9, DirectSound, Win32, Winsock e Microsoft C runtime. Inventário não cobre todas as dependências dinâmicas.
- Galaxy A50 SM-A505GT, Android 11 API 30, arm64-v8a e armeabi-v7a. Mali-G72: não presumir suporte Turnip (Adreno).
- 21 testes Python passaram incluindo os fixtures Java e preflight local; tools/compat_preflight.py é somente leitura. APK anterior preservado com SHA256 6fbe08bd91219182b9a18f2e20101fae97ff734caacb8d97decefc70027312fb.

## Teste A: ambiente oficial, separado
Fontes:
- https://github.com/brunodev85/winlator/releases/tag/v11.2.0
- https://github.com/brunodev85/winlator
- https://developer.reactivedrop.com/faq.html
- https://github.com/ReactiveDrop/reactivedrop_public_src

Winlator 11.2 é a release oficial mais recente verificada. Notas incluem melhorias de memória para jogos Steam. Isto não comprova execução no A50.
1. Verificar espaço livre no aparelho. A instalação PC ocupa 7,16 GB decimais; recomendar 15–20 GB livres para jogo, ambiente e temporários, estimativa não medida.
2. Instalar APK do repositório oficial, sem root, mantendo o APK AlienPort intacto. Abrir e preparar o container. Não usar APKs modificados de origem desconhecida.
3. Configuração inicial se disponível: 800x600, VirGL (ou backend OpenGL compatível com Mali oferecido pela versão), WineD3D, preset de tradução Compatibility. Não forçar Turnip. Registrar versões e opções efetivamente disponíveis.
4. Validar primeiro desktop do container e aplicativo simples; depois instalar/iniciar Steam por método normal suportado. Usuário realiza login/Steam Guard pessoalmente; não solicitar senha.
5. Instalar Alien Swarm Reactive Drop (AppID 563560) normalmente pela Steam. Se o aplicativo oferecer importação legítima de instalação existente, usar verificação Steam dos arquivos. Não distribuir/copiar credenciais, não alterar DRM, anti-cheat ou binários.
6. Verificar menu, missão solo e áudio/controle; configurações gráficas mínimas, resolução baixa. Medir FPS/tempo de quadro por 5 minutos e registrar falhas. Não testar ranked/crossplay em cliente modificado.
7. Se falhar, classificar: instalação/container, tradução x86, Steam, D3D9, áudio, memória ou desempenho. Alterar uma variável por tentativa. Limitar a rodada inicial a dois backends/presets compatíveis; não investir em empacotamento próprio sem um lançamento funcional.

## Critério de decisão
A: menu + missão solo real por 5 minutos, sem travamento, >= 25 FPS médios como alvo inicial (não garantia de jogabilidade). Se alcançado, estudar integração de launcher/controles conforme licenças. Se falhar, continuar diagnóstico e avaliar hardware mais capaz ou Steam Link como alternativa de uso remoto, não port.
B: port nativo somente após prova de runtime legítimo, compatibilidade ABI/versões e possibilidade de compilar módulos originais. SDK público documenta geração de DLLs Windows; licença de reutilização fora do ecossistema Steam precisa ser esclarecida antes de incorporar código. Não usar leaks. Não representar protótipo atual como jogo original.
C: streaming Steam Link é alternativa de jogar com PC ligado, não resolve execução independente.

## Bloqueio operacional
MCP atual é restrito a arquivos do projeto e APK próprio, sem instalação, controle ou diagnóstico de apps externos. Não usar scripts de testes/build como caminho indireto para ampliar esse escopo. Usuário precisa instalar/abrir Winlator e conduzir setup/login; nenhum app externo instalado nesta execução. Não pedir atualização do MCP agora: primeiro validar ambiente de compatibilidade manualmente. Sem commit/push, sem publicação de arquivos originais.

## Verificação adicional do runtime
- Preflight agora valida caminhos exatos de 16 módulos, arquivos PE inválidos e arquitetura PE32 x86, em vez de depender apenas dos nomes de arquivos. Instalação local: 16/16 no caminho esperado, nenhum PE inválido, nenhuma arquitetura inesperada, nenhum arquivo ignorado na contagem.
- APK pessoal preservado: 12592501 bytes, SHA256 inalterado. ADB conectado ao SM-A505GT (Android 11).
- Fonte primária adicional: https://steamcommunity.com/app/563560/discussions/2/601914224408682728/ — em 5 de setembro de 2025, o desenvolvedor Ben Lubar explicou que Strata pode carregar os formatos de arquivos da branch, mas requer acesso à engine sob NDA com Valve e alterações no código do jogo. Não é uma alternativa nativa disponível imediatamente.
- README oficial confirma que a compilação pública produz client.dll, missionchooser.dll e server.dll, não a engine completa: https://github.com/ReactiveDrop/reactivedrop_public_src . A conclusão permanece: priorizar o teste do cliente Windows original, sem modificar DRM ou substituir DLLs.
- Preflight não verifica execução, integridade criptográfica de todos os assets, espaço livre no telefone ou compatibilidade do backend gráfico. Usar a verificação oficial Steam para os assets. Nenhum app externo instalado ou controlado.

## Dependências indiretas do cliente Windows
- Inventário ampliado para todos os PE DLL/EXE nos quatro diretórios conhecidos, com limites de quantidade e tamanho, exclusão de links/reparse points e relatório de dependências por módulo. A resolução de nomes é apenas estática: não simula a ordem de busca do loader Windows, Wine ou carregamento dinâmico.
- Resultado local: 56 binários candidatos, 55 PE x86 reconhecidos, 79 arestas de dependência com candidato local da mesma arquitetura, nenhum nome local ambíguo. O leitor rejeitou bin/binkw32.dll com erro PE import text; engine.dll e valve_avi.dll importam esse nome. Isso não prova corrupção da DLL: manter como não verificada até comparar com parser PE independente ou observar execução normal.
- Dependências externas incluem APIs Win32, Direct3D 9/10, DirectSound, runtime Visual C++ e outras bibliotecas. Nem todas são necessárias para missão solo; o inventário inclui ferramentas e servidor dedicado. Não instalar DLLs avulsas de fontes desconhecidas nem substituir componentes originais.
- Nenhuma alteração no APK, assets, Steam ou aplicativos Android externos. O teste real do cliente continua dependendo do ambiente de compatibilidade autorizado.

## Checkpoint — leitura parcial PE e Bink
- Falha anterior localizada no diretório 13 (delay imports), descritor 0, name RVA 0x22020. Parser agora reporta falhas por tabela, preserva cabeçalho e importações válidas; modo estrito mantido e terminador nulo conforme especificação Microsoft PE (https://learn.microsoft.com/en-us/windows/win32/debug/pe-format).
- Nova execução local: 56 PE x86, 82 arestas locais compatíveis em arquitetura, zero erros de cabeçalho e zero tabelas incompletas reportadas. Causa da divergência com a leitura anterior não comprovada; comparação independente do arquivo Bink ainda pendente. Não declarar compatibilidade de execução.
- 26 testes passaram, incluindo tabela delay inválida e diagnóstico de RVA. APK e arquivos originais não modificados. Próximo gate de maior valor: teste real no Winlator oficial, fora do escopo MCP atual. Sem commit/push.

## Roteiro único de teste e triagem

A intervenção manual continua concentrada em uma sessão. Antes de começar, anotar espaço livre e versão do Winlator oficial, sem fornecer dados de conta. Preservar APK AlienPort e instalação Windows.

| Fase | Evidência mínima | Se falhar |
|---|---|---|
| Container | Desktop abre e responde | Registrar mensagem e backend disponível; não iniciar Steam ainda |
| Steam | Cliente oficial inicia e jogo aparece instalado | Verificar configuração normal da Steam e espaço; login só pelo usuário |
| Menu | Reactive Drop abre e menu responde | Registrar erro/log de inicialização; não trocar DLLs aleatoriamente |
| Missão solo | Mapa original, Marine controlável, inimigos e áudio | Registrar mapa, resolução, FPS e erro observado |
| Estabilidade | 5 minutos de missão, FPS médio e travamentos | Comparar uma mudança de resolução ou backend por vez |

O novo tools/compat_log_triage.py analisa somente um arquivo de log texto fornecido explicitamente, sem acessar ADB, Steam ou Winlator. Uso local: python tools/compat_log_triage.py caminho_do_log.txt. O resultado JSON contém categorias, contagem de ocorrências e primeiras linhas, sem reproduzir conteúdo do log. Sinais reconhecidos: módulo ausente, arquitetura, gráficos, Steam, memória, armazenamento, áudio e exceção. Não é prova de causa raiz; ausência de sinais não comprova funcionamento. Limite 2 MiB. Não compartilhar credenciais ou logs integrais desnecessariamente.

Se não houver acesso a log, registrar mensagem visível e fase atingida. Nenhum log real de Winlator foi analisado até agora. Não exigir instalação de ferramentas adicionais só para esta triagem. 30 testes passaram, incluindo quatro fixtures de triagem.

## Decisão posterior do usuário
Experimento Winlator arquivado e fora da fila ativa. O projeto seguirá exclusivamente a rota Android ARM64 nativa, sem Wine ou tradução x86. Preservar documentação histórica somente como referência. Engine Source original permanece indisponível; continuar runtime próprio independente.
