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

O APK pessoal inclui um BSP original byte a byte, tiles RGBA de 64×64 derivados de VTFs e meshes estáticos extraídos de MDL/VVD/VTX locais. O formato APM3 guarda modelos únicos e posições das instâncias, com hash do BSP. O renderer seleciona instâncias próximas com orçamento de 200 mil triângulos de modelos por quadro. O mapa asi-jac1-landingbay_01.bsp foi validado no Galaxy A50 (Android API 30): 3030 instâncias disponíveis, 138 tipos de modelo, 445 texturas aplicadas. O processo limita e verifica os recursos e o APK; não inclui a engine nem o jogo original executável. Não publique APKs com recursos originais sem autorização. A CI pública continua gerando somente o APK sem assets; as builds locais são separadas e os arquivos privados ignorados pelo Git. O download SteamCMD permanece não testado.
