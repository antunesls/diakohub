# Imagens na Palavra

Data: 2026-12-20

Depende de [`2026-10-30-palavra-do-pastor.md`](2026-10-30-palavra-do-pastor.md).

## Objetivo

Hoje o pastor projeta no telão, durante a Palavra, os **versículos** citados e as **frases de destaque**. Com este plano, ele também projeta **imagens**: mapas, fotos, gráficos, ilustrações e capas de série. Ele as prepara no painel, junto do texto. No culto, cada imagem aparece no tablet como um botão no trecho em que foi colocada, e **um toque a projeta no telão**, como já acontece com o versículo.

## Como fica para o pastor

**No painel (preparação):**

1. No editor da Palavra, um novo quadro **Imagens** recebe as imagens por **Enviar imagem**, arrastando o arquivo ou colando com Ctrl+V. Cada imagem tem uma **legenda** curta, como "Mapa de Israel".
2. Com o cursor no texto, **Inserir no texto** escreve a marca `[Imagem: Mapa de Israel]` naquele ponto. A marca pode ser digitada à mão.
3. A prévia dos trechos mostra a miniatura no lugar da marca. A contagem passa a dizer, por exemplo, "12 trechos · 6 versículos · 2 imagens".
4. Uma marca sem imagem com aquela legenda aparece como **Imagem não encontrada**, no mesmo estilo de "Incompleto" dos versículos. Uma imagem enviada que não está no texto aparece como **Não usada**.

**No tablet (culto):**

- No trecho, a imagem vira um botão com a miniatura e a legenda, ao lado dos botões de destaque.
- Um toque projeta a imagem no telão. O quadro "Telão · a igreja vê" mostra a miniatura.
- **Tirar** volta à tela preta da pregação, como hoje.
- **A marca não vai para a TV do palco:** o pastor lê o texto sem `[Imagem: …]`.

## Decisões

### Marca no texto: `[Imagem: legenda]`

- **Por que uma marca legível:** é texto simples e segue o modelo de `**destaque**` e `# tópico (10 min)`. Ela sobrevive a copiar e colar, ao histórico de versões e à importação. Um id interno, como `img:3f2a…`, seria ilegível para o pastor.
- **Legenda única na Palavra:** a comparação ignora maiúsculas e acentos.
- **Imagem no meio de um parágrafo:** fica ligada àquele trecho.
- **Parágrafo só com a marca:** não vira trecho; liga a imagem ao trecho anterior do mesmo tópico, ou ao seguinte se for o primeiro do tópico. Assim, "Próximo trecho" não manda uma tela vazia para o palco.
- **Uma implementação só:** a leitura das marcas fica no `diako_core`, junto de `extrairDestaques`. Painel (via servidor) e tablet usam a mesma.

### Onde a imagem fica guardada

- **Holyrics:** o `ShowImage` só projeta arquivos da pasta de imagens do Holyrics. As imagens da Palavra vão para uma subpasta própria, `DiakoHub/palavras/`, ao lado dos cartazes:
  - não aparecem na lista de cartazes do tablet nem do painel, porque `Cartazes.listar` não entra em subpastas;
  - o caminho no Holyrics fica `DiakoHub/palavras/<arquivo>.jpg`.
- **Tratamento:** o mesmo da galeria (`processarFoto`). A imagem fica de pé, é reduzida a no máximo 1920 px e regravada em JPEG sem EXIF, que pode trazer a localização GPS. Junto, é gerada uma miniatura de 480 px para o painel e o tablet.
- **Nomes gerados pelo servidor:** `<hex>.jpg` e `<hex>-m.jpg`, como na galeria. O nome não vem do usuário.
- **Limites:** até 10 MB por arquivo e até 20 imagens por Palavra; aceita JPG e PNG.
- **Dados na Palavra:** cada imagem é guardada como `imagens: [{id, legenda, legendaNoTelao, arquivo, miniatura, largura, altura}]`, no próprio documento da coleção `palavras`.
- **Servidor na internet:** o agente do PC da igreja sincroniza `DiakoHub/palavras/` com o mesmo `SincronizadorCartazes`, por uma rota nova do agente. O pedido de sincronização vale também para mudanças nas imagens da Palavra.
- **Servidor no próprio PC do Holyrics:** grava direto na subpasta.
- **Servidor sem pasta do Holyrics configurada** (`cartazesNoHolyrics` falso): o painel avisa que as imagens não poderão ser projetadas, e o tablet mostra o botão desativado com o motivo.

### Permissões e ciclo de vida

- Quem pode editar a Palavra pode enviar, renomear e excluir as imagens dela: é a mesma checagem de `_palavraVisivel`.
- **Palavra nova:** a primeira imagem enviada salva antes a Palavra como rascunho, porque as imagens dependem do id dela.
- **Excluir a Palavra** apaga as imagens dela.
- **Excluir uma imagem** deixa as marcas no texto como "Imagem não encontrada". Versões antigas que citam a imagem são tratadas da mesma forma.
- **Duplicar Palavra** (se existir no futuro): copia os arquivos.

### Projeção

- **Novo comando:** `ModoCulto.projetarImagem(imagem)`, com o mesmo padrão de `projetarVersiculo` e `projetarDestaque`:
  - antes de projetar, tira a tela preta e a tela vazia;
  - chama `client.mostrarImagem('DiakoHub/palavras/<arquivo>')`;
  - com **Mostrar legenda no telão** marcado na imagem, monta antes a imagem com a legenda por cima usando `cartazComTextoNoServidor`, o mesmo dos cartazes dos recados, e projeta o resultado.
- **Estado no ar:** `_imagem` passa a ser exclusivo com `_versiculo` e `_destaque`; projetar uma coisa limpa as outras.
- **Tirar:** `tirarVersiculo` continua usando a tela preta (F10), que também esconde imagens. Não pode ser trocada pelo F9, que deixa imagens no telão (ver `telaVazia`).
- **App reaberto no meio do culto:** a restauração do progresso (que hoje refaz versículo e destaque) também volta a imagem que estava no ar.
- **Legenda no telão, escolhida por imagem:** sem a opção marcada (o padrão), vai só a imagem, em tela cheia. Com ela marcada, vai a imagem com a legenda, como nos cartazes dos recados. Se a montagem falhar, o telão não muda.

## Nesta execução

1. **`diako_core` (`palavra.dart`)**
   - `ImagemPalavra` (id, legenda, legendaNoTelao, arquivo, miniatura, largura, altura) e `Palavra.imagens`, em `toJson`/`fromJson`.
   - `extrairImagens(texto)`, no mesmo molde de `extrairDestaques`: tira as marcas e devolve as legendas.
   - `TrechoAnalisado.imagens`: lista de `{legenda, imagemId?}`; null quando a legenda não existe.
   - `analisarPalavra` recebe as imagens da Palavra. Parágrafos só com marcas não viram trecho e ligam a imagem ao trecho vizinho, conforme as decisões acima.
   - **Testes:** marca no meio do parágrafo; parágrafo só com marca, no início e no meio de um tópico; legenda com acento e maiúsculas; legenda inexistente; marca junto de destaque e de versículo no mesmo trecho; versões antigas sem `imagens`.
2. **Servidor**
   - **`imagens_palavra.dart`:** salva na subpasta (`<pastaCartazes>/palavras` ou `data/cartazes/palavras`) com `processarFoto`, lista e exclui. Reaproveita `Cartazes.tipoImagem` e `imagemPrincipalJpeg`.
   - **Rotas:**
     - `POST /api/palavras/<id>/imagens?legenda=…` (corpo: o arquivo): devolve a imagem criada;
     - `PUT /api/palavras/<id>/imagens/<imgId>` `{legenda, legendaNoTelao}`: renomeia (e, opcionalmente, troca as marcas no texto) ou liga e desliga a legenda no telão;
     - `DELETE /api/palavras/<id>/imagens/<imgId>`;
     - `GET /api/palavras/<id>/imagens/<arquivo>`: miniatura e imagem para o painel e o tablet, com login;
     - `GET /agente/palavras-imagens` e `GET /agente/palavras-imagens/<arquivo>`: para o agente.
   - `POST /api/palavras/analisar` e `/resumo` recebem a lista de imagens. No resumo do WhatsApp, a imagem aparece como "🖼 legenda" ou é omitida.
   - `_excluirPalavra` apaga os arquivos.
   - **`/api/palavras/hoje` e `/prontas`:** levam `imagens` com o caminho do Holyrics e a URL da miniatura.
   - **`/api/estado`:** diz se as imagens da Palavra podem ir ao telão (mesma regra de `cartazesNoHolyrics`).
   - **Backup:** inclui e restaura `cartazes/palavras/`.
   - **Testes:**
     - envio de arquivo válido e inválido, como PDF ou acima de 10 MB;
     - limite de 20 imagens;
     - acesso só do autor ou de quem tem `palavrasTodas`;
     - exclusão em cascata;
     - backup e restauração;
     - lista do agente.
3. **Agente**
   - Segundo `SincronizadorCartazes` para `DiakoHub/palavras/`.
   - Sincroniza quando o servidor avisar mudança nas imagens da Palavra.
   - Teste do sincronizador com a subpasta.
4. **Painel (`palavras.js`, `painel.html`)**
   - **Quadro Imagens no editor:**
     - grade de miniaturas, com envio por botão, arrastar ou colar;
     - para cada imagem, legenda editável, a caixa **Mostrar legenda no telão** e os botões Inserir no texto e Excluir;
     - marca de "Não usada" na imagem que não está no texto.
   - **Prévia:** miniatura no trecho; marca sem imagem destacada como "Imagem não encontrada"; contagem de imagens.
   - **Ensaiar** (`palavras-ensaio-tela.js`) mostra a miniatura no trecho; **PDF** (`palavras-pdf.js`) imprime a miniatura ou "[Imagem: legenda]".
   - **Aviso** quando o servidor não tem pasta do Holyrics.
   - **Testes** em `server/test` (palavras e PDF).
5. **App (tablet)**
   - **`PalavraRepo`:** guarda as imagens junto da Palavra do dia e baixa as miniaturas para o cache, para funcionar sem internet. A projeção não depende do tablet: o arquivo já está no PC do Holyrics.
   - **`ModoCulto`:** `projetarImagem`, estado `imagem`, restauração e limpeza ao sair do momento e ao trocar de trecho (igual ao destaque).
   - **`modo_culto_page.dart`:** `_BotaoImagem` (miniatura e legenda) no trecho, e a prévia do telão com a miniatura.
   - **Testes de widget:** o toque projeta, o botão fica marcado no ar, Tirar limpa, e o botão fica desativado sem a pasta do Holyrics.
6. **README:** item "Imagens" em [Palavras](../../README.md#palavras) e na linha **Palavra** do Modo Culto.

## Depois

- **Importar Word com imagens:** ler `word/media/*` e a posição de cada `<w:drawing>` no `.docx`, enviar as imagens e escrever as marcas sozinho. A legenda viria do texto alternativo da imagem ou seria "Imagem 1", "Imagem 2"…
- **Google Docs com imagens:** mesma ideia, exportando em `.docx` em vez de texto.
- **Biblioteca de imagens:** reaproveitar uma imagem em outras Palavras, como a capa de uma série, sem enviar de novo.
- **Imagem fora de trecho:** botão "Imagens desta Palavra" no tablet, para projetar qualquer imagem a qualquer momento.

## Decidido com a igreja (2026-12-20)

1. **Marca no texto:** `[Imagem: legenda]`.
2. **No telão:** escolhido por imagem. O padrão é só a imagem; a caixa **Mostrar legenda no telão** projeta com a legenda.
3. **Limites:** até 20 imagens por Palavra e 10 MB por arquivo, em JPG ou PNG. Sem vídeo e sem GIF.
4. **Word com imagens:** fica para depois. A primeira entrega cobre só o envio manual.
5. **A imagem vai só ao telão;** a TV do palco continua só com o texto.

## Verificação

- `dart test` em `packages/diako_core` e em `server`; `node --test server/test`.
- `flutter analyze` e `flutter test`.
- **Na igreja:**
  - enviar uma imagem no painel e conferir que ela chegou em `DiakoHub/palavras/` no PC do Holyrics;
  - no Modo Culto, projetar a imagem, depois um versículo e depois Tirar, conferindo que a imagem some do telão;
  - fechar e reabrir o app com a imagem no ar.

## Resultado (2026-12-20)

Feito conforme o plano, com estes ajustes:

- **Legenda das imagens enviadas:** vem do nome do arquivo ("mapa-de-israel.jpg" vira "mapa de israel"). Imagem colada, ou com nome genérico como "IMG_2034", recebe "Imagem N".
- **Renomear uma imagem:** as marcas do texto são trocadas no próprio editor. O texto só vai para o servidor quando o pregador salva, como o resto da edição.
- **Editor aberto:** enviar uma imagem também salva a Palavra no servidor. Por isso, a atualização ao vivo do painel não fecha mais um editor aberto (antes, voltava para a lista e o texto não salvo se perdia).
- **Legenda no telão:** a imagem com a legenda é montada no tablet e enviada como cartaz (`palavra-legenda.png`), igual aos recados com cartaz. Cada imagem é montada uma vez por sessão.
- **Miniaturas no tablet:** são baixadas do servidor com o login. Sem conexão, aparece um ícone no lugar. A projeção continua funcionando, porque o arquivo já está no PC do Holyrics.
- **PDF da Palavra:** não houve mudança, porque o PDF serve só para importar texto.

**Verificação:**

- `dart test` em `packages/diako_core` (125 testes) e em `server` (todos passando);
- `node --test server/test/*.js` (303 testes);
- `flutter test` (90 testes);
- o editor do painel foi conferido no Chromium: envio pelo botão e pela área de imagens, marca inserida no cursor, aviso de imagem não encontrada, legenda no telão e renomeação.

**Falta testar na igreja:** o agente copiando `DiakoHub/palavras` e o Holyrics abrindo a imagem pela subpasta com `ShowImage`.

