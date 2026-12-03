# Cantores e compositores: layout Mestre-Detalhe — plano de implementação

**Goal:** Substituir a lista longa de cartões expandidos do cadastro central de **Cantores e compositores** pelo layout **Mestre-Detalhe** (Proposta 1 aprovada no artefato), com busca, filtros por papel/pendência, leitura limpa de perfil + músicas vinculadas à direita e edição no próprio painel, sem alterar API, modelo de dados nem o vínculo de artistas dentro da ficha da música.

**Proposta aprovada em:** artefato `art_23c0425fb001a1Jt4GAeJOWirv` — Proposta 1 (`Mestre-Detalhe`).

**Architecture:** As mudanças ficam restritas à camada web do painel:
- `server/web/repertorio.js`: desacoplar o cadastro central (`cadastroArtistasRepertorio()`) de `artistasDaMusica(d)` (que continua exclusiva da ficha da música), compartilhando apenas helpers puros e o formulário de perfil.
- `server/web/repertorio.css`: adicionar os estilos do layout Mestre-Detalhe (`.rep-art-md`, coluna de lista com rolagem própria, painel lateral fixo, badges de papel/pendência, links oficiais em pílulas, lista de músicas vinculadas e comportamento responsivo em coluna única no celular).
- `server/web/painel.html`: atualizar as versões de cache (`repertorio.css?v=7` e `repertorio.js?v=19`).
- `server/test/repertorio_painel_test.js`: manter 100% dos testes atuais passando e adicionar testes específicos do fluxo Mestre-Detalhe (filtros, seleção, músicas vinculadas, criação/edição/exclusão e navegação no celular).
- `README.md`: atualizar brevemente a descrição da tela **Cantores e compositores** na seção *Artistas do repertório (interno)*.

O backend (`/api/repertorio/artistas*` em `server/lib/app.dart` e `server/lib/repertorio.dart`) **não muda**.

**Tech Stack:** JavaScript sem framework (`el()`, `botao()`, `api()`, `mensagem()`, `normalizarBusca()`), CSS puro usando tokens de `estilo.css` / `repertorio.css`, testes Node (`node --test`) com DOM falso em `server/test/repertorio_painel_test.js`.

---

## Diagnóstico da tela atual

| # | Problema | Causa no código (`server/web/repertorio.js`) |
|---|---|---|
| D1 | A lista central mostra a biografia inteira e todos os links de cada artista abertos simultaneamente, dificultando percorrer dezenas de cadastros | `cadastroArtistasRepertorio()` reutiliza `artistasDaMusica({}, { cadastro: true })` com `cartaoArtista()` expandido |
| D2 | Clicar em **Novo artista** ou **Editar perfil** abre o formulário no final da página, abaixo de toda a lista | `editor` é apensado após `lista` na mesma coluna vertical (`repertorio.js:510`) |
| D3 | Não há visão de quais papéis cada artista exerce (Intérprete / Compositor / Sem vínculo) nem de quantas/quais músicas estão vinculadas | A tela central não cruza `artistas` com `repertorioMusicas` (`cantorIds` / `compositorIds`) |
| D4 | Não há filtros rápidos para achar artistas **sem biografia**, **intérpretes**, **compositores** ou **sem músicas** | Apenas input de busca textual simples (`busca`) |
| D5 | Ao excluir um artista na tela central, `repertorioMusicas` em memória mantém o `id` antigo em `cantorIds`/`compositorIds` até recarregar a página | `excluirArtista()` limpa apenas `d` (que é `{}` no modo cadastro), sem limpar `repertorioMusicas` |

---

## Escopo

**Dentro:**
- Nova interface **Mestre-Detalhe** em `cadastroArtistasRepertorio()` (computador em 2 colunas; celular alternando lista ↔ detalhe com botão `‹ Lista`).
- Filtros por chip com contagem em tempo real: `Todos`, `Intérpretes`, `Compositores`, `Sem bio` (tracejado de pendência) e `Sem músicas`.
- Busca instantânea por nome artístico, nome completo ou origem (`normalizarBusca`), mantendo foco e posição do cursor.
- Painel direito em modo leitura: foto segura (`https://`) ou avatar com iniciais (verde-petróleo por padrão; âmbar quando for apenas compositor), nome artístico, nome completo, origem, badges de papel e status da biografia, texto da biografia (ou caixa de pendência com atalho **Preencher agora**), links oficiais em pílulas (`target="_blank" rel="noopener noreferrer"`), bloco **Participação no repertório** separado por **Como intérprete** e **Como compositor** (com tom da música e atalho para abrir a ficha da música) e bloco **Administração** com **Excluir perfil** (somente `pode('admin')`).
- Painel direito em modo edição/criação: mesmo formulário (`nome`, `nomeCompleto`, `origem`, `foto`, `biografia`, `links`) com os IDs preservados (`rep-artista-*`), botões **Salvar artista** e **Cancelar**, sem sair do contexto da lista.
- Sincronização de `repertorioMusicas` em memória ao excluir um artista.
- Estado de erro no carregamento com botão **Tentar carregar artistas novamente**.

**Fora:**
- Mudanças na API ou validação do servidor (`/api/repertorio/artistas*`).
- Alteração no componente de vínculo dentro da ficha da música (`artistasDaMusica(d)` continua operando com busca única + elenco compacto).
- Fluxo "Completar biografias" (pertence à Proposta 2; pode ser avaliado futuramente se desejado).
- Alteração na migração de biografias antigas (`Biografias antigas · aguardando revisão` na ficha da música).

---

## Compatibilidade com contratos e testes existentes

Para preservar acessibilidade, legibilidade e a suíte `server/test/repertorio_painel_test.js` sem regressões:
- Manter IDs: `rep-artistas-busca`, `rep-artista-nome`, `rep-artista-nomeCompleto`, `rep-artista-origem`, `rep-artista-foto`, `rep-artista-biografia`, `rep-artista-links`.
- Manter textos de botões: `‹ Repertório`, `Novo artista`, `Editar perfil`, `Salvar artista`, `Cancelar edição do artista` (ou `Cancelar`), `Excluir perfil`, `Tentar carregar artistas novamente`.
- Selecionar automaticamente o primeiro artista visível (em ordem alfabética `pt-BR`) ao carregar a tela no computador, garantindo que o painel de detalhe já abra populado (inclusive preservando a asserção imediata de leitura da biografia no teste).
- Evitar colisões no escopo global (verificado por `server/test/globais_scripts_test.js`): manter helpers novos com escopo local ou prefixo/sufixo específico de repertório (`urlSeguraArtistaRep`, `iniciaisArtistaRep`, `musicasDoArtistaRep`).

---

## Tarefas

Cada tarefa segue a ordem: ajustar/criar teste → ver falhar → implementar → ver passar.
Comando de teste em `server/`: `node --test test/repertorio_painel_test.js`.

### T1. Extrair helpers compartilhados de artistas em `repertorio.js`

**`server/web/repertorio.js`:**
- Extrair para funções auxiliares reutilizáveis (com nomes únicos no escopo de `repertorio.js`):
  - `urlSeguraArtistaRep(url)` — validação `https:` sem credenciais (hoje interna a `artistasDaMusica`).
  - `iniciaisArtistaRep(nome)` — 1 ou 2 iniciais em maiúsculo.
  - `hostCurtoArtistaRep(url)` — formatação amigável de links oficiais (`hostname` sem `www.` + caminho).
  - `musicasDoArtistaRep(id)` — cruza `repertorioMusicas` retornando `{ comoCantor, comoComp, total }` (sem duplicar música quando a mesma pessoa é intérprete e compositora).
  - `formularioArtistaRep(artista, { dica, aoSalvar, aoCancelar })` — monta o formulário com os 6 campos (`rep-artista-*`), validação de nome obrigatório, envio `POST`/`PUT /api/repertorio/artistas`, desabilitação do botão durante o envio e tratamento de erro inline.
- Simplificar `artistasDaMusica(d)` removendo o parâmetro `{ cadastro = false }` e todo código morto de `cartaoArtista`, mantendo intacto o comportamento da ficha da música.

**Verificação:**
- Rodar `node --test test/repertorio_painel_test.js` (os testes da ficha da música devem continuar passando; os do cadastro central serão ligados na T2).
- Rodar `node --test test/globais_scripts_test.js`.

### T2. Implementar estrutura Mestre-Detalhe em `cadastroArtistasRepertorio()`

**`server/web/repertorio.js`:**
- Manter guarda `if (!pode('escalaLouvor')) { rep.tela = 'lista'; return listaRepertorio(); }`.
- Estado local da tela de artistas:
  - `artistas` (array carregado via `GET /api/repertorio/artistas`)
  - `carregando` (boolean)
  - `buscaTexto` (`''`), `filtro` (`'todos' | 'cantor' | 'compositor' | 'sem-bio' | 'sem-musicas'`)
  - `selecionadoId` (id do artista aberto no painel direito)
  - `modo` (`'ver' | 'editar' | 'novo'`)
  - `detalheMobileAberto` (boolean para alternar lista ↔ detalhe em telas estreitas)
- Cabeçalho da página (`.barra`):
  - `‹ Repertório` (volta para `rep.tela = 'lista'`), `h1` `Cantores e compositores`, `.espaco` e botão principal `Novo artista`.
  - Subtítulo `.dica`: *"Perfis compartilhados e internos do louvor. Clique em um nome para ler a biografia e ver em quais músicas ele participa."*
- **Coluna esquerda (`.rep-art-md-lista`):**
  - Rótulo acessível (`for="rep-artistas-busca"`) + `<input id="rep-artistas-busca" type="search" placeholder="Buscar por nome ou origem">`.
  - Barra de chips (`.rep-chips`, `role="group"`, `aria-label="Filtrar artistas"`):
    - `Todos (N)`
    - `Intérpretes (N)`
    - `Compositores (N)`
    - `Sem bio (N)` (classe `.rep-chip-falta`)
    - `Sem músicas (N)`
  - Lista rolável (`.rep-art-md-itens`, `role="listbox"`): cada item é um `<button type="button" class="rep-art-md-item" role="option" aria-selected="...">` com avatar/foto (`sm`), nome artístico, contagem compacta (`N mús.`), origem (ou nome completo / *"Origem não informada"*), badges de papel (`Intérprete` / `Compositor` / `Sem vínculo`) e tag pontilhada `sem bio` quando a biografia estiver vazia.
  - Estado vazio amigável quando o filtro/busca não retorna resultados (com atalho para cadastrar quando não houver nenhum artista).
  - IMPORTANTE: atualizar somente a lista e o painel de detalhe ao digitar na busca (sem recriar o `<input id="rep-artistas-busca">`), evitando perda de foco durante a digitação.

**Testes:**
- Validar que `Cantores e compositores` carrega via `GET /api/repertorio/artistas`, exibe busca, chips com contagens corretas e filtra por papel (`Intérpretes`, `Compositores`, `Sem bio`, `Sem músicas`) e por texto.

### T3. Painel de detalhe (leitura, participação no repertório, edição e exclusão)

**`server/web/repertorio.js`:**
- **Modo leitura (`modo === 'ver'`):**
  - Botão `‹ Lista` (visível apenas no celular via CSS) para retornar à lista.
  - Cabeçalho do perfil (`.rep-art-md-hero`): avatar grande (`68×68`, foto HTTPS com `loading="lazy"` e `referrerpolicy="no-referrer"`, ou iniciais), `h2` com nome artístico, subtítulo com nome completo e origem, badges de papel + selo `biografia preenchida` ou `biografia pendente`, e botão `Editar perfil`.
  - Seção **Biografia**: texto preservando quebras de linha (`.rep-art-md-bio`); quando vazia, caixa tracejada de pendência com botão `Preencher agora` (que entra no modo edição e foca `#rep-artista-biografia`).
  - Seção **Links oficiais**: pílulas clicáveis (`↗ dominio/caminho`) somente para URLs válidas `https://`, ou aviso discreto quando não houver links.
  - Seção **Participação no repertório (N)**:
    - Grupos **Como intérprete** e **Como compositor** listando cada música (título, cantor exibido na escala, selo do tom Diakonia se houver) com botão discreto `Abrir música` que navega diretamente para a ficha da música (`rep.aberta = m.id; rep.tela = 'ficha'; desenharRepertorio()`).
    - Mensagem orientativa quando não houver músicas vinculadas (*"Nenhuma música vinculada ainda. Para vincular, abra a ficha de uma música no Repertório."*).
  - Seção **Administração** (`.rep-bloco.rep-perigo`, renderizada apenas se `pode('admin')`):
    - Texto contextual informando quantas músicas terão o vínculo removido e que o nome cantado na escala é preservado.
    - Botão `Excluir perfil` (`.botao.perigo`): pede `confirm(...)`, chama `DELETE /api/repertorio/artistas/:id`, remove de `artistas`, limpa o `id` de `m.cantorIds` e `m.compositorIds` em `repertorioMusicas`, seleciona o próximo artista visível (ou `null`) e exibe feedback em região `role="status"`.
- **Modo edição/criação (`modo === 'editar' | 'novo'`):**
  - Renderiza `formularioArtistaRep` diretamente no painel direito (no celular, abre o painel direito com botão `‹ Lista`).
  - Ao salvar: atualiza `artistas`, seleciona o artista salvo (`selecionadoId = salvo.id`), volta para `modo = 'ver'`, redesenha lista + detalhe e exibe feedback discreto de sucesso (*"Perfil salvo."*).
  - Ao cancelar: volta para `modo = 'ver'` mantendo o artista selecionado (ou fecha o painel mobile se estava criando do zero).
- **Falha de carregamento:**
  - Exibe mensagem de erro (`role="alert"`) e botão `Tentar carregar artistas novamente` sem quebrar a tela.

**Testes:**
- Garantir que os testes existentes de `repertorio_painel_test.js` (linhas 103–133 e 227–246) passam integralmente.
- Adicionar testes novos cobrindo:
  1. Filtros por papel (`Intérpretes`, `Compositores`, `Sem bio`, `Sem músicas`) e suas contagens.
  2. Seleção de outro artista na lista alterna o painel de detalhe e exibe as músicas vinculadas separadas por função.
  3. Clicar em `Abrir música` na lista de participação abre a ficha da música correspondente.
  4. `Preencher agora` em perfil sem biografia abre o formulário com foco em `#rep-artista-biografia`.
  5. Excluir artista remove também o `id` de `repertorioMusicas[i].cantorIds` e `compositorIds` em memória.
  6. Falha ao carregar artistas no cadastro central oferece `Tentar carregar artistas novamente`.

### T4. Estilos Mestre-Detalhe e responsividade em `repertorio.css`

**`server/web/repertorio.css`:**
- Definir tokens locais para compositor (`--comp: #8a6427`, `--comp-suave: #f7eedd`, `--comp-borda: #dfc89e`) consistentes com `.rep-art-papel.compositor` já existente (linha 207).
- Grade principal `.rep-art-md`: `grid-template-columns: 350px minmax(0, 1fr); gap: 18px; align-items: start`.
- Coluna esquerda `.rep-art-md-lista`: cartão com `max-height: calc(100vh - 230px)`, topo fixo com busca + chips compactos e lista `.rep-art-md-itens` com `overflow-y: auto`.
- Item selecionado `.rep-art-md-item[aria-selected="true"]`: fundo `var(--primaria-suave)` e barra esquerda `inset 3px 0 0 var(--primaria)`.
- Coluna direita `.rep-art-md-detalhe`: `position: sticky; top: 12px; display: grid; gap: 14px`.
- Avatares `.rep-art-avatar` (`sm` 36×36, `lg` 68×68) com variação `.comp-only` em âmbar quando o artista atua somente como compositor; `object-fit: cover` para fotos.
- Pílulas de papel (`.rep-art-tag.cantor`, `.compositor`, `.neutro`), pílulas de links oficiais (`.rep-art-link-pill`), lista de músicas vinculadas (`.rep-art-musica`) e caixa de biografia vazia (`.rep-art-bio-vazia`).
- Foco acessível `:focus-visible` com `outline: 3px solid var(--primaria-suave)` em todos os itens clicáveis.
- Responsividade (`@media (max-width: 860px)`):
  - `.rep-art-md` vira coluna única (`minmax(0, 1fr)`), `.rep-art-md-lista` sem `max-height` fixo, `.rep-art-md-detalhe` com `position: static`.
  - Classe `.rep-art-md.mobile-detalhe` esconde a lista e mostra o detalhe (com botão `.rep-art-md-voltar` visível apenas nessa faixa); sem a classe, mostra a lista e esconde o detalhe.
- Remover ou limpar seletores legados `.rep-artista` / `.rep-artista-link` se não forem mais usados (manter `.rep-artista-bio`, que ainda é usada em *Biografias antigas · aguardando revisão* na ficha da música, linha 640–641 de `repertorio.js`!).

### T5. Cache-busting e documentação

- `server/web/painel.html`:
  - Atualizar `/repertorio.css?v=6` → `/repertorio.css?v=7`.
  - Atualizar `/repertorio.js?v=18` → `/repertorio.js?v=19`.
- `README.md` (seção *Artistas do repertório (interno)*):
  - Atualizar uma frase descrevendo o cadastro central em formato lista + ficha lateral (filtros por papel/pendência e lista de músicas vinculadas).

---

## Critérios de aceite

1. No computador (`≥ 861px`), a tela **Cantores e compositores** exibe lista à esquerda e perfil completo à direita; clicar em outro artista troca o detalhe sem perder a posição da lista nem o filtro ativo.
2. Os chips exibem contagens exatas de `Todos`, `Intérpretes`, `Compositores`, `Sem bio` e `Sem músicas`, combinando com a busca textual (ignorando acentos).
3. **Editar perfil** e **Novo artista** abrem o formulário no próprio painel direito; **Salvar artista** persiste via API e retorna ao perfil atualizado imediatamente.
4. O bloco **Participação no repertório** lista separadamente músicas como **Intérprete** e como **Compositor**, com atalho funcional para abrir a ficha da música.
5. **Excluir perfil** aparece apenas para `pode('admin')`, exige confirmação, remove o perfil e limpa os vínculos das músicas em memória.
6. No celular (`≤ 860px`), a navegação alterna entre lista e painel de detalhe com o botão `‹ Lista`, sem rolagem horizontal indevida.
7. A seção **Artistas e biografias · interno** dentro da ficha da música (`fichaRepertorio`) e o bloco **Biografias antigas · aguardando revisão** continuam funcionando sem nenhuma regressão.
8. Nenhum conflito de escopo global entre scripts de `painel.html`.

---

## Verificação

1. Em `server/`:
   - `node --test test/repertorio_painel_test.js`
   - `node --test test/globais_scripts_test.js`
   - `node --test test/cache_scripts_test.js`
   - `node --test test/*test.js` (suíte JS completa)
   - `dart test` (garantir integridade da API e testes do servidor)
2. Na raiz: `git diff --check`.
3. Inspeção visual no navegador (1280×800 e 390×844):
   - Lista vazia, lista com 1 artista e lista com vários artistas (com e sem biografia, intérprete, compositor, ambos, sem vínculo).
   - Fluxos: buscar → filtrar → selecionar → editar → cancelar → salvar → criar novo → abrir música vinculada → excluir perfil (Admin vs não-Admin).
   - Navegação por teclado (`Tab`, `Enter`) e foco preservado ao digitar na busca.

---

## Ordem sugerida e esforço

**T1 → T2 → T3 → T4 → T5.**
Estimativa enxuta: ~220 linhas em `server/web/repertorio.js` (incluindo limpeza do antigo código duplicado), ~110 linhas em `server/web/repertorio.css`, 2 linhas em `server/web/painel.html`, ~90 linhas de novos testes em `server/test/repertorio_painel_test.js` e 1 ajuste breve no `README.md`. Nenhum arquivo Dart do servidor precisa ser alterado.
