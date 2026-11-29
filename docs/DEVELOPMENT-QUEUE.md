# Continuous development queue

Updated 2026-11-28. Work independently where possible; if a task is blocked, record the exact missing dependency and continue independent tasks. Batch requests for user intervention. Do not bypass permissions, licensing or destructive-action approval.

## Verified baseline
- Android ARM64 native diagnostic; private APK install/launch on A50.
- BSP map preview, static brush clipping, tactical camera, texture atlas, static MDL/VVD/VTX models, GPU instancing with proximity selection.
- asi-jac1-landingbay_01: all 3030 static placements represented, 138 model types decoded; 445 applied texture tiles. Frame cap 200000 model triangles, plus world geometry. See ASSET-PREVIEW.md.
- Eighteen automated test methods passed (including nested JVM fixtures, PE inventory, skeletal metadata/RLE and skinning fixtures).
- Original Drone @Run playback verified on A50; 7444 triangles, 29 bones, 24 baked samples. GPU placement transform and sample-based upload optimization measured 45.96 FPS in short zoomed benchmark.
- Spatial grid and three quality budgets implemented. See ASSET-PREVIEW.md.
- HDR lightmaps, frustum culling, displacement rendering and initial entity prop placements validated on A50. Landing Bay benchmark 40.28 FPS before displacement support; Forest Entrance 55.65 FPS with displacement/prop support. See ASSET-PREVIEW.md.
- Windows runtime inventory: 16/16 scanned modules PE32 x86; original native gameplay remains blocked.

## Independent next stages
1. Quality budgets and spatial indexing implemented; validate on larger maps, measure sustained navigation and peak memory.
2. Improve original lightmap atlas packing and HDR exposure, support transparency/material flags, displacement collision and stitching. Basic LDR/HDR lightmaps and displacement rendering implemented.
3. Better tactical floor/roof visibility, spawn selection, camera controls and collision validation on multiple maps.
4. Initial prop transforms, skin/bodygroups, skeletal metadata, local RLE/packed quaternion sampling, original Drone baked playback implemented. Next: external/sectioned/delta clips, sequence blending, marine animation fidelity and multi-clip transitions, brush/parent transforms, more complete actor collision and animated GPU skinning. Do not represent approximations as original gameplay.
5. Separate local asset cache and map selection; verify memory/size limits and malformed input behavior.
6. Update public CI test discovery and add coverage; keep all original assets private.
7. Native engine gate remains. Parallel official compatibility-layer proof of concept (see ENGINE-CANDIDATES.md) may test original Windows executable without changing gameplay code; requires separate authorized setup. Continue independent native prototype tasks. Then bootstrap offline gameplay, physics, AI, audio, input; networking last.

## Deferred / user-only approvals
- No action required from user to continue the independent work.
- Original gameplay gate: a legally available and technically compatible Source runtime for Android ARM64 has not been identified. Any authorization requests, private engine access or license negotiations must be handled explicitly; do not use leaked code or bypass restrictions.
- One packed quaternion test edit was rejected by the tool; keep that coverage pending, do not bypass the block. Existing local animation and skinning tests passed.
- Compatibility-layer setup requires a separate app/install and game transfer; no changes made to unrelated apps.
- Public git commit/push and distribution are not authorized yet. Local changes remain in the workspace; request permission together when appropriate.
- Build warnings: JDK 21 targeting Java 8, manifest extractNativeLibs vs Gradle packaging. Build succeeded; cleanup later.

## Controllable actor checkpoint

- Actor floor queries, independent motion, basic gravity, optional follow camera and model selector implemented and exercised on A50 with original Drone and Marine.
- Marine a_RunN included-model retargeting matched 56/66 bones. 14 tests passed. Refine pose/orientation, add proper idle and directional run/walk clips and verify animation fidelity before claiming original behavior.
- Next independent tasks: full multi-clip cache and GPU skeletal interpolation, improved capsule/step collision, camera follow smoothing, diagnostic actor movement across more levels, source sound events and surface properties. Continuous touch, fullscreen and initial sound playback implemented. Continue native runtime investigation separately; do not equate experimental movement with original gameplay.

## Immersive checkpoint
- Marine upright orientation corrected by using included local transforms, original single idle pose and 160 ms vertex transitions added.
- Joystick continuous input, fullscreen tactical view and return to diagnostics validated on A50; six original footstep WAVs loaded and playback calls verified. 17 tests passed.
- Next: landscape-safe UI lifecycle, sustained fullscreen FPS/memory, walk and directional animations, original NPC entity spawn definitions, experimental local entity simulation separate from original runtime, surface-aware sounds and spatial audio. No audible output verification over current MCP. Native engine gate remains unchanged.

## Dual-stick / NPC checkpoint

- Independent aim orientation and landscape fullscreen lifecycle implemented; Android visual/multitouch/rotation testing deferred until ADB device reconnects.
- 40 and 61 original NPC spawn definitions parsed in Forest Entrance and Landing Bay respectively (latter includes 3 direct Drones). At initial spawn, none passed current authored-spawn criteria; four navigation-point fallback Drones per map validated by 180 offline simulation steps. Preserve explicit distinction from actual Source spawner behavior.
- Next independent work: experimental enemy navigation and separation, simple combat/health and HUD fixtures, original map trigger/alien-class inventory, directional animations and rendering efficiency. Validate all new UI and NPC rendering on device before treating as playable on Android.
- Final personal build succeeded; 18 tests passed. Single manual dependency now: reconnect Android USB/ADB and authorize debugging if requested. Do not reinstall or launch unrelated applications.

- USB reconnected: latest APK installed, landscape and NPC rendering verified on A50. Prior reconnection blocker resolved. Next priority: NPC separation, independent aim verification, combat/health and HUD; simultaneous multitouch still pending.

## Combat and navigation checkpoint

- Implemented experimental life/ammo/reload/damage, fire button, tracer, HUD, reset, enemy repulsion and bounded local navigation graph. 18 test methods passed (including Java combat, wall obstruction, detour, and real-map separation checks); final personal APK compiled and verified. Android device is offline, so installation and visual validation of these new features are pending.
- Next: reconnect ADB and install final APK; test HUD/aim/shot/reload/death/reset, enemy separation and navigation performance in fullscreen. Independently continue original weapon asset inventory, proper animation states and map I/O definitions, improve navigation performance, collision and camera/visibility. Original Source ARM64 runtime remains unresolved. Do not represent diagnostic combat as original gameplay.
- No Git commit/push or unrelated installations performed.

- ADB recovered: final APK installed. A50 screenshots verified HUD, ammo consumption, reload, four visibly separated Drones, contact damage, zero-life state and reset. Device kill/tracer and multitouch/navigation performance validation remain pending; no USB intervention currently required.

## Combat audio and attachment checkpoint
- Original combat WAV events and hold-to-fire implemented; A50 confirmed all eleven sample loads, repeated firing, manual reload and Drone attack playback calls. 19 tests passed. Verify automatic reload, kill/death sound, multitouch and audible output later.
- Original assault-rifle rest mesh decoded (5806 triangles), Marine right-hand and weapon attachment metadata identified. Next: confirm actual weapon-to-hand transform/bonemerge from authorized public game code and assets, implement bounded animated attachment preview, add original attack/idle/death clips, and validate on A50. Do not claim weapon model is already rendered.
- Original runtime gate unchanged; all gameplay rules remain a diagnostic prototype. No commit/push.

## Prioridade revisada: execução original
- Priorizar prova de compatibilidade local (Winlator oficial), antes de reconstruir novos sistemas de gameplay. Ver COMPATIBILITY-EXPERIMENT.md.
- Preflight local: 8125 arquivos, 7163698094 bytes, 16 PE32 x86, módulos essenciais verificados presentes; 21 testes passaram. APK diagnóstico preservado.
- Bloqueio: setup de aplicativo externo e Steam não permitido pelas ferramentas atuais. Não contornar escopo por scripts. Aguardar setup manual inicial; não solicitar credenciais. Continuar investigação nativa somente com fontes legítimas e autorização aplicável.

## Checkpoint de compatibilidade — verificação reforçada
- Preflight de caminhos exatos, PE inválido e arquitetura de 16 módulos implementado. Instalação Steam local aprovada nessa verificação; 22 testes passaram. APK pessoal anterior preservado e A50 conectado.
- Confirmação adicional de fontes primárias sobre restrições de acesso à engine Strata/Source e limites do SDK público em COMPATIBILITY-EXPERIMENT.md.
- Próximo gate decisivo: setup oficial Winlator no A50, Steam normal e teste solo. Dependência externa continua fora do escopo do MCP. Não investir em novos sistemas de gameplay até obter resultado do experimento ou decisão explícita de retomar protótipo nativo. Sem commit/push.

## Checkpoint — dependências indiretas
- 56 binários examinados; 55 PE x86 reconhecidos, 79 dependências com candidato local da mesma arquitetura. binkw32.dll rejeitado pelo parser (PE import text); não concluir que está corrompido. 24 testes passaram após inclusão de fixtures de dependência indireta e ambiguidade de nomes.
- Próxima investigação independente: comparar metadados PE de binkw32.dll com leitor independente, sem alterar o original. Gate externo permanece: execução real via ambiente autorizado. Sem commit/push.

## Checkpoint — leitura parcial PE e Bink
- Falha anterior localizada no diretório 13 (delay imports), descritor 0, name RVA 0x22020. Parser agora reporta falhas por tabela, preserva cabeçalho e importações válidas; modo estrito mantido e terminador nulo conforme especificação Microsoft PE (https://learn.microsoft.com/en-us/windows/win32/debug/pe-format).
- Nova execução local: 56 PE x86, 82 arestas locais compatíveis em arquitetura, zero erros de cabeçalho e zero tabelas incompletas reportadas. Causa da divergência com a leitura anterior não comprovada; comparação independente do arquivo Bink ainda pendente. Não declarar compatibilidade de execução.
- 26 testes passaram, incluindo tabela delay inválida e diagnóstico de RVA. APK e arquivos originais não modificados. Próximo gate de maior valor: teste real no Winlator oficial, fora do escopo MCP atual. Sem commit/push.

## Checkpoint — triagem de execução
- Ferramenta offline compat_log_triage.py e quatro testes implementados; 30 testes passaram. Roteiro único de intervenção em COMPATIBILITY-EXPERIMENT.md.
- Sem log real de execução, sem alteração de APK ou assets, sem commit/push. Próximo passo de maior valor é obter resultado real do container; não repetir inventários estáticos indefinidamente.

## Prioridade definitiva — Android nativo
- Decisão explícita do usuário: não utilizar Winlator, Wine, emulação ou tradução x86. Arquivar experimento de compatibilidade; nenhuma intervenção externa necessária para essa rota.
- Retomado runtime próprio Android ARM64. BspMetadata preserva outputs repetidos e lê conexões I/O com separadores ESC/virgula, atrasos e limites de disparo; diagnóstico em MainActivity. Forest Entrance: 56 classes, 61 outputs; Landing Bay: 81 classes, 173 outputs. 30 testes passaram, incluindo fixtures Java. Outputs ainda não executados.
- Próximo: fila de eventos determinística, resolução por targetname, suporte inicial a relay/trigger, portas e objetivos, integração com simulação; depois animações e otimização. Não confundir runtime próprio com engine Source original. Engine original ARM64 autorizada ainda indisponível. Sem commit/push.

## Native checkpoint — map event runtime
- Entity definitions indexed by ID/name and initial disabled state; bounded event queue supports map-start outputs, relay trigger/enable/disable/toggle, delays, finite firing counts, explicit trigger_once/multiple calls and reset. Integrated with play loop and diagnostic HUD. Unsupported inputs and unresolved targets counted; no physical door or trigger collision yet.
- JVM fixtures passed (delay/reset/loop/once); full suite 30/30. Forest Entrance personal APK compiled successfully (ARM64), 12592501 bytes, SHA256 9e877598b16d438201998aaab2a68671d86dbd56a96f4a34847aad68dc3fd67f. JDK 21/Java 8 and packaging warnings remain. Device validation pending. Next: brush trigger volumes and door state/geometry/collision integration. No Winlator, commit or push.

## Native checkpoint — brush trigger volumes
- Previous ARM64 personal APK installed successfully via ADB on A50; original Forest Entrance loaded with 11942 BSP triangles, 140 textures and 319 props, collision enabled. Fullscreen accessibility inspection returned XML syntax error; no visual or event HUD validation claimed.
- BspMetadata now reads unrotated/unparented trigger_once and trigger_multiple brush-model AABBs (model lump plus entity origin). 8 volumes in Forest Entrance and 28 in Landing Bay. MapEventRuntime tracks Marine entry/exit, once/repeat and resets; integrated with play loop and HUD. Approximation only: precise brush hulls, filters, wait/cooldown, rotated/parented models remain pending.
- 30/30 tests passed, including synthetic translated volume entry/exit/re-entry. Next: build/install updated APK, validate physical map coordinates and trigger activations on device; then door state/geometry/collision and authored spawners. No Winlator, no Git commit/push.

## Native checkpoint — door requests and submodel reader
- BspMetadata indexes door definitions and model references; SourceFiles exposes bounded BSP submodel mesh extraction. Forest Entrance: 10 asw_door; Landing Bay: 14 asw_door + 1 func_door. No visible door submodel decoded in these tests; investigate original MDL props and brush face flags next.
- MapEventRuntime records Open/Close/Toggle (known requested state only), Lock/Unlock and blocked commands, resets state; no physical completion outputs emitted. Initial real door state, ASW-specific semantics, movement, rendering and collision remain unimplemented. 30/30 automated tests passed.
- Personal Forest Entrance ARM64 APK built successfully (12592501 bytes, SHA256 e52af73d645d434ee7e9ca5339fc4432e054d19420914eb53de20b75d93909f4), installed and opened on A50. Device details confirmed 11942 triangles, 140 textures, 319 props, 61 I/O, 8 volumes, 10 doors. Physical trigger activation and door animation not validated on device. Java target and packaging warnings remain.
- Next: identify original asw_door MDL/bodygroups/animation and entity transforms, associate door instance with map events, then implement rendering and dynamic collision with tests. No Winlator, no Git commit/push.

## Native checkpoint — original door rest meshes
- Verified 24 asw_door definitions reference three original MDL paths: models/props/doors/heavy_doors/doorleft.mdl, doorright.mdl in same directory, and models/props/doors/door001a_256/door001a_256.mdl. Landing Bay also has one func_door brush *6. Official developer documentation https://developer.reactivedrop.com/door.html confirms whole-entity translation for opening/closing and separate fall sequences/bodygroups for destruction.
- collect_preview_models.py now includes unparented asw_door with explicit MDL references in rest-pose instance extraction; synthetic test passed. Forest Entrance build: 329 instances (+10), 90 decoded model variants (+3), 154716 unique triangles, zero extraction errors. 31/31 tests passed. APK SHA256 d5ec95dfdf1871d4acbf194e9ebcb040e01aa300c8863d619cb495d699868b46, 12592641 bytes. Installed/launched on A50; diagnostic confirmed 329 objects, 141 textures and 11942 world triangles. No individual door screenshot/animation or dynamic collision validated.
- Next: preserve entity ID in instance format (backwards-compatible reader), associate placements with DoorDef and original motion parameters, update dynamic render transforms and spatial/collision state; do not infer open positions or declare original behavior without validation. No Winlator or commit/push.

## Native checkpoint — entity-linked placements APM4
- APM4 adds signed BSP entity ordinal to each placement, -1 for static props; APM3 remains readable. Python extraction and Java reader index placement by entity; duplicate IDs rejected, map SHA256 still checked. Base origin retained for subsequent dynamic transforms. MainActivity exposes linked-door count.
- 31/31 tests passed including Python APM4 staging, legacy Java fixture and duplicate ID rejection. Forest Entrance: 329 props, 29 entity-linked placements, 90 model variants, zero extraction errors. APK built and installed on A50, SHA256 e00765c7e288350c3352d7c8997c0cb7c6539916bf7e16fd5490bf49b6099ae7, 12592641 bytes. Device UI confirms 10/10 door IDs linked, 141 textures and 11942 BSP triangles.
- Door linkage currently verified by matching ordinal, not independent model/pose comparison. No door movement or dynamic collision yet. Next: verify model/pose and actual authored travel parameters, implement per-door translation with dynamic culling, then collision and actual completion outputs. Developer docs https://developer.reactivedrop.com/door.html confirms movement by entire entity, not skeleton. No Winlator, commit or push.

## Prioridade ativa — migração Godot 4
- Decisão do usuário: Godot 4 Compatibility como novo runtime nativo; Android Java/OpenGL ES existente congelado como referência, não excluir. Winlator permanece descartado.
- tools/godot_export.py e tools/godot_project_template.py convertem o APK pessoal para projeto local Godot/GLB, preservando IDs APM4 e texturas. Teste de conversão real em pasta temporária: Forest Entrance 11942 triângulos BSP, zero displacement faces omitidas, 329 props, 29 entidades vinculadas, 154716 triângulos únicos de props, 136 materiais texturizados. Não implica renderização Godot comprovada.
- Novo roteiro em docs/GODOT-MIGRATION.md. MCP bloqueou criação direta fora das pastas aprovadas; não dispõe de ação Godot CLI. O gerador deve ser executado localmente e o projeto importado no editor quando houver acesso. Próxima etapa técnica: dados de entidades/colisões e lightmaps, preparando exportação ARM64; teste real Godot e benchmark no A50 pendentes. Sem publicação de assets/commit/push.
