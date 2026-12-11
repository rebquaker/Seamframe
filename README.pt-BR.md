<p align="center"><img src="assets/seamframe.svg" width="128" height="128" alt="Ícone do Seamframe"></p>

<h1 align="center">Seamframe</h1>

[English](README.md) · **Português (Brasil)** · [Site](https://rebquaker.github.io/Seamframe/) · [Download](https://github.com/rebquaker/Seamframe/releases/latest)

Visualizador open-source de placa de captura (testado para Fifine / qualquer placa UVC) feito em **Rust + QML**.
A ideia é usar o PC como tela de um console (ex.: Xbox): o programa mostra o vídeo e toca o áudio da
placa em tela cheia, gera quadros intermediários para passar de 30 fps para 60/120/144 fps e aplica
upscale e filtros na GPU.

## Recursos

- **Captura de vídeo** via Media Foundation (MJPG, YUY2, NV12, RGB32), com detecção automática da placa
  e escolha manual de dispositivo e formato.
- **Áudio** da placa repassado para a saída escolhida, com buffer que corrige o drift entre os relógios
  dos dois dispositivos, volume, mudo e atraso ajustável para acertar com o vídeo.
- **Geração de quadros (framegen)** na GPU:
  - *Interpolação por movimento*: fluxo óptico próprio (block matching hierárquico em 3 níveis,
    bidirecional, com refinamento de meio pixel), escolha do melhor vetor por pixel, preferência
    por "sem movimento" para manter o HUD estável e fallback para um só lado em oclusões.
  - *Mistura de quadros* (blend) como modo mais simples.
  - Ritmo dos quadros baseado nos timestamps do dispositivo, o que absorve o jitter do USB.
- **Upscaling**: AMD FSR 1.0 EASU (port do código de referência), bicúbico Catmull-Rom ou bilinear.
- **Nitidez**: AMD FSR 1.0 RCAS.
- **Filtros**: redução de ruído e de artefatos de MJPEG (bilateral), deband, brilho, contraste,
  saturação, vibrance e gama.
- **Tela**: modos ajustar, esticar, preencher e escala inteira; VSync, Mailbox ou Imediato; limite de FPS.
- **Interface** em QML: painel com navegação lateral, predefinições rápidas (Latência mínima,
  Equilibrado, Qualidade, Leve), OSD em faixa no topo, aviso de "sem sinal", toasts confirmando os atalhos e
  rótulos no comparador. As configurações são salvas automaticamente.
- **Atualizações**: aviso discreto quando sai uma versão nova e atualização com um clique.
- **Idiomas**: português, inglês e espanhol, com detecção automática pelo sistema. Para adicionar um
  idioma, inclua uma tabela em [qml/I18n.qml](qml/I18n.qml).

### Sobre DLSS / FSR 2-3 / framegen dos drivers

DLSS, FSR 2/3 e o frame generation do DLSS 3 precisam de dados que só o motor do jogo tem
(vetores de movimento, profundidade, jitter de câmera). Um sinal HDMI capturado não traz nada disso,
então essas tecnologias não podem ser integradas aqui. Por isso o projeto usa:

- fluxo óptico próprio para gerar os quadros;
- FSR 1.0 (EASU + RCAS), que é espacial e funciona em qualquer imagem.

Alternativas que funcionam em nível de driver, fora deste programa: **AMD Fluid Motion Frames (AFMF)**,
**NVIDIA RTX Video Super Resolution** e o **Lossless Scaling**.

## Download

1. Baixe o `Seamframe-v<versão>-windows-x64.zip` da
   [versão mais recente](https://github.com/rebquaker/Seamframe/releases/latest).
2. Extraia numa pasta com permissão de escrita, como `Documentos\Seamframe`.
3. Abra o `seamframe.exe`.

Requer Windows 10/11 x64 e GPU com DirectX 12 ou Vulkan. O zip já inclui o Qt e o runtime do
Visual C++.

### Atualizações

O Seamframe procura uma versão nova no GitHub alguns segundos depois de abrir e depois a cada 6 horas.
Dá para desligar isso em **Geral › Atualizações**. Quando há versão nova, aparece um aviso curto e o
cabeçalho do painel mostra uma pequena etiqueta de "disponível".

**Atualizar e reiniciar** baixa o novo zip, confere o SHA-256 publicado, substitui os arquivos e abre a
nova versão. As configurações são mantidas, porque ficam em `%APPDATA%`. Isso funciona em cópias
extraídas do zip da release numa pasta com permissão de escrita. Um build de desenvolvimento, ou uma
cópia numa pasta somente leitura, mostra o aviso e um link para baixar.

## Compilar a partir do código

### Requisitos


- Windows 10/11 x64
- Rust stable (MSVC) — testado com 1.100
- Qt 6 para MSVC (testado com 6.10.3 em `C:\Qt\6.10.3\msvc2022_64`), com os módulos Qt Quick e
  Qt Quick Controls
- Visual Studio 2022 Build Tools (C++)
- GPU com DirectX 12 ou Vulkan

O `qmake` do Qt precisa estar no `PATH`, ou a variável `QMAKE` precisa apontar para ele:

```powershell
$env:PATH = "C:\Qt\6.10.3\msvc2022_64\bin;$env:PATH"
```

### Compilar e rodar

```powershell
cargo build --release
cargo run --release
```

Para executar o `.exe` fora do `cargo`, as DLLs do Qt precisam estar no `PATH` (ou copiadas para perto
do executável). Para gerar uma pasta distribuível:

```powershell
mkdir dist; copy target\release\seamframe.exe dist\
windeployqt --release --qmldir qml dist\seamframe.exe
```

Os logs vão para o console nos builds de debug. O nível de log pode ser mudado com
`$env:RUST_LOG="debug"`.

## Uso

1. Ligue o console na placa e a placa no PC (de preferência numa porta USB 3).
2. Abra o programa. Ele detecta a placa sozinho: procura nomes com "fifine", "capture", "hdmi" e
   similares, tanto para o vídeo quanto para o áudio.
3. Abra o painel com **Esc** ou **F1** (ou botão direito) para ajustar.

| Atalho | Ação |
|---|---|
| Esc / F1 / Tab / botão direito | Abre e fecha o painel |
| F11 / Alt+Enter / duplo clique | Tela cheia |
| F2 | OSD |
| F3 | Liga e desliga o framegen |
| F4 | Mostra os vetores de movimento (debug) |
| C | Comparador lado a lado: esquerda RAW (sem processamento), direita processado |
| M | Mudo |

### Dicas

- **Formato**: placas USB 2.0 normalmente só entregam 1080p60 em MJPG. Com uma fonte de 30 fps, o
  framegen leva a saída para a taxa do monitor.
- **Preto acinzentado ou sombras esmagadas**: troque a *Faixa de cor* (Limitada ou Completa) para
  combinar com a configuração de vídeo do Xbox.
- **Engasgos com framegen**: aumente o *Buffer de ritmo*. Para menos latência, diminua o buffer ou
  desligue o framegen (F3).
- **Áudio adiantado em relação ao vídeo**: aumente o *Atraso do áudio*. O framegen adiciona cerca de
  1 quadro da fonte de atraso (~33 ms a 30 fps) mais o buffer de ritmo.
- **Artefatos de compressão**: aumente a *Redução de ruído* um pouco antes de usar mais nitidez.

Configurações: `%APPDATA%\Seamframe\settings.json` (apague o arquivo para voltar aos padrões). Configurações da versão
antiga (`%APPDATA%\CapCardFrameGen`) são copiadas automaticamente na primeira execução.

## Arquitetura

```
Captura (Media Foundation) ──► fila ──► Render (wgpu, DX12/Vulkan) ──► janela nativa filha
                                          upload → YUV→RGB → pré-filtros → pirâmide de luma
                                          → estimativa de movimento → interpolação
                                          → FSR1 EASU → RCAS → apresentação
Áudio (cpal / WASAPI): entrada da placa ──► ring buffer com ressampling ──► saída
QML (cxx-qt): janela principal, painel e OSD ◄── JSON de configurações e estatísticas
```

| Arquivo | Função |
|---|---|
| [src/main.rs](src/main.rs) | Inicializa o Qt e carrega o QML |
| [src/controller.rs](src/controller.rs) | QObject `AppController` (ponte cxx-qt com o QML) |
| [src/engine.rs](src/engine.rs) | Estado compartilhado, threads e fila de quadros |
| [src/capture.rs](src/capture.rs) | Captura de vídeo via Media Foundation |
| [src/audio.rs](src/audio.rs) | Passthrough de áudio com controle de drift |
| [src/render.rs](src/render.rs) | Pipeline de GPU e ritmo dos quadros |
| [src/video_window.rs](src/video_window.rs) | HWND filha onde o wgpu desenha |
| [src/settings.rs](src/settings.rs) | Configurações persistentes |
| [src/shaders/](src/shaders/) | Shaders WGSL (conversão, filtros, movimento, interpolação, FSR1) |
| [qml/](qml/) | Interface |

O vídeo é desenhado por Rust/wgpu numa janela Win32 filha que cobre a janela QML. Ela é transparente
para o mouse, então cliques e teclas continuam indo para o QML. O painel e o OSD são janelas QML
separadas que ficam por cima.

## Versões

O [workflow de Release](.github/workflows/release.yml) compila para Windows x64 a cada push na `main`.
Cada build fica guardado como artefato do workflow por 14 dias. Para publicar uma versão:

1. Aumente a `version` no [Cargo.toml](Cargo.toml) e rode `cargo build`, para o `Cargo.lock`
   acompanhar.
2. Crie `release-notes/v<versão>.md`. Ele vira a descrição da release.
3. Faça push na `main`. Se a tag `v<versão>` ainda não existe, o workflow cria a tag e publica a
   release com o zip e o `.sha256`.

O [site](https://rebquaker.github.io/Seamframe/) fica em [site/](site/) e é publicado pelo
[workflow de Pages](.github/workflows/pages.yml). Para funcionar, é preciso definir uma vez
**Settings › Pages › Source** como **GitHub Actions** no repositório.

## Licença

Seamframe é software livre: você pode redistribuí-lo e/ou modificá-lo sob os termos da
**GNU General Public License, versão 2 ou (a seu critério) qualquer versão posterior**, conforme
publicada pela Free Software Foundation. Veja [LICENSE](LICENSE).

Este programa é distribuído na esperança de que seja útil, mas SEM QUALQUER GARANTIA; sem mesmo a
garantia implícita de COMERCIABILIDADE ou ADEQUAÇÃO A UM PROPÓSITO ESPECÍFICO.

`SPDX-License-Identifier: GPL-2.0-or-later`

Componentes de terceiros:
- `src/shaders/rcas.wgsl` e a parte EASU de `src/shaders/upscale.wgsl` são ports do AMD FidelityFX
  Super Resolution 1.0, sob licença MIT, © 2021 Advanced Micro Devices, Inc.
- As bibliotecas usadas (Qt, cxx-qt, wgpu, cpal e outras) têm licenças próprias.

Os detalhes estão em [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Como o Qt é LGPL-3.0 e o cpal é
Apache-2.0, binários distribuídos com essas bibliotecas seguem os termos da GPL-3.0, permitidos pelo
"ou posterior".
