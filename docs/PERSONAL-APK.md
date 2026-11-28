# APK local com mapa original

Requisitos: Python 3, JDK 17, Gradle 8.9, SDK Android 35, build-tools 35.0.0, NDK 27.2.12479018, CMake 3.22.1. Configure ANDROID_HOME e PATH localmente. O jogo gratuito tem App ID 563560; a disponibilidade via SteamCMD anônimo não foi verificada.

## Windows — jogo instalado
Na raiz do projeto:
    python tools/build_personal_apk.py --personal-use
Caso o jogo esteja em outra biblioteca:
    python tools/build_personal_apk.py --personal-use --game-dir "D:\SteamLibrary\steamapps\common\Alien Swarm Reactive Drop"

## SteamCMD (opcional)
Instale SteamCMD conforme https://developer.valvesoftware.com/wiki/SteamCMD e execute:
    python tools/build_personal_apk.py --personal-use --steamcmd "C:\steamcmd\steamcmd.exe"
O script usa uma instalação existente quando localizada; caso contrário tenta app_update 563560 validate com login anonymous. Se a Steam exigir conta/licença, instale normalmente pelo cliente Steam e use --game-dir. Não forneça credenciais ao script.

## Resultado
.private-assets/AlienPort-personal.apk
O script escolhe o menor BSP compatível encontrado em reactivedrop/maps, ou use --map NOME.bsp. Verifica cabeçalho, índices, tamanho e hash SHA-256 do arquivo dentro do APK. No Android abra o botão Abrir mapa original incluído.

Apenas um mapa BSP é incluído, byte a byte, para visualização wireframe. Não inclui todos os arquivos do jogo, nem texturas ou engine. Não publique APKs com recursos originais sem autorização. A CI pública continua gerando somente o APK sem assets; as builds locais são separadas e os arquivos privados ignorados pelo Git. O download SteamCMD e o APK com um mapa real ainda precisam ser testados.
