# Auditoria de relatórios e documentos

**Data:** 01/12/2026

**Baseline da auditoria inicial:** commit `1b1d662`, versão publicada 1.83.0.

**Revisão de adequação:** implementação de 01/12/2026; publicação em produção é uma etapa separada.

**Referência:** [Padrão de relatórios v1.0](PADRAO-RELATORIOS.md).

> **Situação atual:** as adequações de código, integrações e testes foram implementadas. Consulte a [seção 10](#10-revisão-após-a-adequação) para a matriz atual e as limitações de homologação. As seções 1–9 preservam o diagnóstico histórico anterior à implementação.

## 1. Resultado executivo da auditoria inicial

**Não, todas as saídas ainda não seguem um padrão único.** Escalas e atas são as referências mais próximas para PDFs; Bazar, Patrimônio e impressão de membros usam estruturas diferentes.

O padrão v1.0 foi definido nesta documentação. As divergências abaixo são diferenças em relação ao **padrão-alvo**, não uma afirmação de que existia anteriormente uma norma formal ignorada pelo sistema.

- **7 saídas operacionais avaliadas:** 4 parcialmente aderentes e 3 não aderentes à moldura-alvo.
- **4 saídas específicas:** certificado, termo LGPD e duas famílias de etiquetas, avaliadas conforme suas exceções.
- **5 exportações CSV:** todas inventariadas; há proteção contra fórmulas incompleta ou ausente em parte delas.
- **9 famílias de e-mail:** 5 com identidade institucional, 1 fora da identidade e 3 avisos técnicos em texto simples, permitidos como exceção.
- Modelo CSV de membros e diagnóstico TXT do agente registrados separadamente como auxiliares.

“Parcial” não significa que o relatório falhou ao gerar; significa que faltam requisitos da norma. Nenhum dos 7 relatórios operacionais foi classificado como integralmente aderente a todos os requisitos novos.

## 2. Método e limites

Foi feita busca nos geradores Dart, rotas da API, downloads/impressões JavaScript, estilos de impressão e no app Flutter. A inspeção encontrou cinco arquivos geradores de PDF: `escala_pdf.dart`, `ata_pdf.dart`, `bazar_pdf.dart`, `patrimonio_pdf.dart` e `certificado_pdf.dart`.

As quatro escalas (pastoral, louvor, infantil e recepção) compartilham o mesmo gerador. Para a matriz, foram agrupadas nos dois layouts: paisagem e retrato. Variantes de confirmação/lista de espera/promoção de inscrição compartilham uma família de e-mail.

O app do tablet baixa o certificado da API; não mantém outro gerador independente (`lib/ui/gestao/certificado_dialog.dart:142–165`). Importação de PDF em Palavras não é geração de relatório (`server/web/palavras-pdf.js:1–3`). Telas de consulta, artes e arquivos enviados pelo usuário não foram confundidos com relatórios.

**Limite da evidência:** revisão de código e execução dos testes existentes, sem inspeção visual de todos os PDFs renderizados, impressão física ou envio real por SMTP. Quebras, contraste, corte e leitura de QR na impressão exigem homologação visual posterior. A revisão não é um teste de invasão nem certificação jurídica/LGPD.

## 3. Relatórios operacionais

| Saída | Cabeçalho atual | Rodapé/páginas | Avaliação e lacunas |
|---|---|---|---|
| Escala mensal, A4 paisagem | Logo opcional, igreja, título e mês; compacto nas demais páginas | Igreja, título, mês, total de cultos e “Página X de Y” | **Parcial.** Boa referência estrutural. Faltam emissão/fuso, identificação DiakoHub e classificação; paleta PDF não é idêntica à do site |
| Escala por cartões, A4 retrato | Mesmo padrão, com tamanho e margens próprios | Mesmo rodapé da escala mensal | **Parcial.** Mesmas lacunas; continuidade de cartões longos precisa homologação visual |
| Ata de reunião, A4 retrato | Logo opcional, igreja e título; compacto nas demais páginas; dados e situação no corpo | Igreja ou “Documento sigiloso”, mais “Página X de Y” | **Parcial.** Faltam emissão/fuso, identificação DiakoHub e rodapé completo com origem mesmo no modo sigiloso |
| Relatório financeiro do Bazar | Igreja, edição, período e local no início do corpo; não há parâmetro de logo | Apenas `X/Y` | **Parcial.** Sem moldura institucional repetida, logo, emissão/fuso, classificação e rodapé com igreja/sistema |
| Inventário do Patrimônio | Igreja, título e quantidade no corpo; sem logo | Sem callback de rodapé/paginação próprio | **Não aderente.** Faltam moldura repetida, contexto completo dos filtros, emissão, rodapé e paginação |
| Conferência do Patrimônio | Igreja, ministério/local, abertura/conclusão e resumo no corpo; sem logo | Sem callback de rodapé/paginação próprio; tem assinaturas no final | **Não aderente.** Data da conferência não substitui emissão. Faltam moldura, rodapé/paginação e identificação de continuidade |
| Listagem impressa de membros | Título com filtros, data e quantidade; sem logo/nome da igreja no bloco impresso | Depende de opções do navegador; sem rodapé institucional próprio | **Não aderente.** Faltam origem, moldura, emissão completa, classificação e paginação controlada |

### Evidências dos geradores

- **Escalas:** [`escala_pdf.dart`](../server/lib/escala_pdf.dart), `gerarEscalaPdf` e funções `_cabecalho`, `_cabecalhoCompacto`, `_rodape` (linhas 94–179). Logo é fornecido pela API em `app.dart:4614–4637`.
- **Atas:** [`ata_pdf.dart`](../server/lib/ata_pdf.dart), `gerarAtaPdf` (linhas 23–90); seções e assinaturas em 91–155. Logo é fornecido em `app.dart:2067–2069`.
- **Bazar:** [`bazar_pdf.dart`](../server/lib/bazar_pdf.dart), `gerarRelatorioBazarPdf` (linhas 89–135). Seu contrato recebe dados e igreja, mas não logo nem emissão.
- **Patrimônio:** [`patrimonio_pdf.dart`](../server/lib/patrimonio_pdf.dart), `gerarRelatorioPatrimonio` (38–58) e `gerarConferenciaPatrimonio` (64–105). Ambos usam `MultiPage` sem `header`/`footer` próprios.
- **Membros:** [`painel.js`](../server/web/painel.js), evento `imprimir-membros` (2406–2435), e [`painel.html`](../server/web/painel.html), `@media print` (463–475).

### Filtros do Patrimônio: diferença funcional encontrada

O PDF e o CSV recebem apenas `ministerioId` por `ptQueryEscopo` (`server/web/patrimonio.js:912–918`). A busca e a situação são filtros locais da tela; `_bensRelatorio` usa o ministério autorizado (`server/lib/patrimonio_api.dart:117–121`).

**Consequência:** o arquivo pode conter mais bens que a lista filtrada visível, embora ainda dentro do escopo de acesso. É necessário exportar os mesmos filtros ou informar claramente “Todos os bens do ministério selecionado”. Não foi constatado, por esse fato, acesso a ministério não autorizado.

## 4. Documentos específicos e etiquetas

| Saída | Evidência | Avaliação segundo a exceção |
|---|---|---|
| Certificado de batismo | `certificado_pdf.dart:93–109, 137–223, 235–256`; API em `app.dart:3130–3157` | **Modelo específico existente, parcialmente aderente.** Tem logo, moldura clássica, emissão/local e assinaturas/carimbo opcionais. Quando falta logo, não há nome da igreja visível no corpo: o nome é usado no autor do PDF, enquanto o texto diz apenas “nesta igreja” |
| Termo LGPD impresso | `painel.js:1815–1839`; estilos em `painel.html:463–475` | **Parcial.** Igreja, versão, texto e assinaturas presentes; falta logo, identificação de continuidade e controle de impressão multipágina. Não modificar cláusulas para adequar o visual |
| Etiquetas do Bazar | `bazar_pdf.dart:29–83`; chamada em `app.dart:1863–1877` | **Estrutura especializada compatível.** Grade A4 3 × 8, QR/código, descrição, preço e rodapé por etiqueta com edição ou “Bazar”. Não exigir rodapé de página. Leitura do QR e corte não homologados nesta auditoria |
| Etiquetas do Patrimônio | `patrimonio_pdf.dart:13–35` | **Estrutura especializada compatível.** Grade de 24, QR, código, nome e marca “DiakoHub - Patrimonio”. Identificação da igreja pode ser acrescentada sem alterar a grade; não exigir o cabeçalho de relatório. QR/escala física não homologados |

## 5. Exportações CSV

Não é defeito um CSV não ter logo ou rodapé. A avaliação é do contrato de dados, segurança das células e coerência com o filtro.

| Exportação | Implementação | Resultado |
|---|---|---|
| Membros | `app.dart:2940–3010` | BOM, `;`, cabeçalhos e escape de aspas/delimitadores. **Parcial:** sem neutralização explícita de fórmulas em texto. Exporta CPF e contatos: revisar finalidade/colunas, sem presumir ausência de autorização da rota |
| Estoque do Bazar | `server/web/bazar.js:293–303` | BOM, `;`, dados filtrados, aspas e preço decimal. **Parcial:** colocar aspas não neutraliza fórmulas; falta tratamento específico |
| Vendas do Bazar | `bazar.dart:894–918` | BOM, `;`, dados da edição, valores e situação/cancelamento. **Parcial:** escape de aspas sem neutralização de fórmulas |
| Patrimônio | `patrimonio_pdf.dart:108–119` | BOM, `;`, unidade explícita em centavos e neutralização de prefixos perigosos, inclusive após espaços. **Contrato bem alinhado**, mas falta resolver/explicitar a diferença entre escopo exportado e filtros locais da tela |
| Repertório | `server/web/repertorio.js:504–531` | BOM, vírgula, colunas compatíveis e escape. **Parcial:** a proteção cobre `=`, `+`, `@`, tabulação e retorno no início; não contempla explicitamente `-` nem normalização geral de espaços antes de prefixo perigoso. Vírgula é exceção intencional, não defeito de padronização |

**Auxiliar:** `modelo-membros.csv`, em `painel.js:2378–2388`, contém cabeçalhos/exemplo para importação. Não aplicar moldura, paginação ou rodapé de relatório.

## 6. E-mails: conferência complementar da identidade

Como a solicitação surgiu após a padronização do e-mail de Casais, a identidade das demais famílias também foi conferida. E-mails não entram na contagem dos relatórios operacionais.

| Família | Identidade atual | Resultado |
|---|---|---|
| Aviso de cadastro de membro | `email_mensagens.dart:120–225` | **Aderente à identidade.** Logo CID, fallback textual, paleta/fontes, faixa de rodapé e versão texto; moldura ainda duplicada |
| Envio de ata | `email_mensagens.dart:264–334` | **Aderente à identidade.** Logo CID, fallback, rodapé, texto e PDF anexo; destinatários ocultos |
| Devocional | `email_devocionais.dart:45–111, 178–234` | **Aderente à identidade.** Moldura compartilhada, logo, fallback e texto; cancelamento apenas no contexto de assinatura |
| Confirmação de assinatura de devocional | `email_devocionais.dart:114–141` | **Aderente à identidade.** Usa a mesma moldura; confirmação explícita |
| Parabéns de casamento | `email_casais.dart`, `montarEmailCasais`/`enviarEmailCasais`; `app.dart:140–148` | **Aderente à identidade.** Moldura compartilhada, logo CID, versão sem logo, rodapé e texto personalizado; prévia no painel troca o CID por `/logo.png` |
| Inscrição em encontro: confirmação, espera e promoção | `email_inscricao.dart:21–75` | **Não aderente à identidade visual.** HTML simples com Arial, sem cabeçalho com logo nem moldura/rodapé institucional; usa apenas o transporte de devocionais |
| Aviso de nova mensagem | `email_mensagens.dart:19–34` | **Exceção técnica em texto simples.** Não contém o teor privado da mensagem |
| Teste SMTP | `email_mensagens.dart:36–45` | **Exceção técnica em texto simples** |
| Falha de backup | `email_mensagens.dart:47–59` | **Exceção técnica em texto simples**, sem detalhar erro ou caminhos no corpo |

Não confundir reutilizar o transporte SMTP com reutilizar o layout: Inscrições usa o mesmo transporte, mas seu HTML continua próprio. O bom visual do e-mail de atas também não garante que o PDF anexo cumpra todos os requisitos novos.

**Outro auxiliar:** o monitor do agente baixa `diako-monitor.txt` (`server/lib/agente/monitor.dart:238–252`), com estado/eventos em texto simples; sem requisito de logo ou paginação.

## 7. Pendências priorizadas

Prioridades abaixo são recomendações para uma implementação posterior, não alterações já realizadas.

| Prioridade | Pendência | Critério de aceite |
|---|---|---|
| Alta | CSV de membros e Bazar: neutralizar texto interpretável como fórmula | Casos `=`, `+`, `-`, `@`, espaços/controles testados; números legítimos e importação preservados |
| Alta | Completar proteção de fórmula no Repertório | Mesmos casos testados, sem alterar separador/colunas ou quebrar a importação |
| Alta | Explicitar ou corrigir filtros exportados do Patrimônio | PDF/CSV e tela coerentes ou escopo de exportação claramente informado; autorização mantida |
| Média | Criar moldura compartilhada para PDFs e impressão oficial | Logo/fallback, igreja, referência, emissão/fuso, rodapé e paginação validados em uma e várias páginas |
| Média | Adequar inventário e conferência do Patrimônio | Moldura aplicada; tabelas, quantidades, valores, observações e assinaturas preservados |
| Média | Adequar relatório do Bazar e listagem de membros | Mesmo padrão; todos os indicadores/colunas autorizadas preservados |
| Média | Completar escalas e atas | Acrescentar emissão e rodapé institucional sem perder a estrutura já existente, sigilo ou formatos |
| Média | Padronizar e-mail de Inscrições | Logo/fallback, moldura e rodapé; preservar situações, contato e link privado de cancelamento |
| Média | Identificar igreja no certificado sem logo | Nome visível em alternativa textual, preservando o modelo clássico |
| Média | Adequar impressão do termo LGPD | Logo/fallback e continuidade, sem alterar texto aprovado nem áreas de assinatura |
| Baixa | Centralizar os modelos de e-mail ainda duplicados | Mesma identidade e conteúdo, sem mudança indevida de destinatários ou consentimentos |
| Baixa | Homologar etiquetas e tipografia dos PDFs | Impressão física/QR, nomes longos, acentos e caracteres necessários conferidos |

## 8. Verificações executadas

Em `server/`:

```powershell
dart test test/escala_pdf_test.dart test/atas_test.dart test/bazar_test.dart test/patrimonio_pdf_test.dart test/certificado_test.dart test/email_casais_test.dart test/email_devocionais_test.dart test/email_cadastro_test.dart test/email_ata_test.dart
node --test test/repertorio_painel_test.js test/patrimonio_web_test.js test/escala_layouts_test.js
```

**Resultado:** 66 testes Dart e 30 testes JavaScript aprovados. Os testes selecionados incluem regras de negócio e geração/contratos; não representam 96 testes exclusivos de conformidade visual. Foram emitidos avisos de suporte Unicode das fontes padrão do PDF, sem falhas dos testes.

Os testes existentes de PDF verificam principalmente geração, assinatura `%PDF-`, tamanho, entradas inválidas e alguns cenários específicos. Eles **não certificam** logo, emissão e rodapé corretos em todas as páginas. Exemplos: `escala_pdf_test.dart:26–55`, `patrimonio_pdf_test.dart:11–26`, `atas_test.dart:115–120` e `bazar_test.dart:422–427`.

Para uma homologação completa, ainda é necessário gerar amostras sem logo, vazias, com nomes longos, tabelas multipágina e caracteres especiais; conferir o arquivo renderizado e imprimir etiquetas. Validar também o acesso negado, escopo e correspondência entre filtros/arquivo nos testes de API.

## 9. O que a entrega inicial de documentação alterou

Somente documentação e sua referência no README. **Nenhum gerador, relatório, exportador, e-mail, configuração, dado ou deploy foi alterado por esta auditoria.** As pendências permanecem explícitas para a próxima etapa.

## 10. Revisão após a adequação

**Escopo:** implementação posterior solicitada pelo usuário. O diagnóstico acima foi preservado para rastreabilidade; não representa mais o estado dos geradores modificados nesta revisão.

### 10.1 Matriz de implementação

| Saída/pendência | Estado atual | Evidência principal |
|---|---|---|
| Escalas, dois layouts e quatro tipos | Moldura comum com logo/fallback, mês, contexto, emissão UTC, origem/classificação e “Página X de Y”; colunas repetidas e observações/músicas preservadas | `relatorio_pdf.dart`, `escala_pdf.dart`, `relatorios_operacionais_pdf_test.dart` |
| Atas | Moldura comum; continuidade, sigilo, dados da reunião, deliberações, retificações e assinaturas preservados | `ata_pdf.dart`, testes operacionais e testes de atas |
| Relatório do Bazar | Logo integrado pela API; moldura, emissão e paginação; todas as seções financeiras preservadas | `bazar_pdf.dart`, `app.dart`, `bazar_test.dart` |
| Inventário do Patrimônio | Cabeçalho/rodapé repetidos, emissão, filtros explícitos, unidades e alinhamento numérico | `patrimonio_pdf.dart`, `patrimonio_api.dart` |
| Conferência do Patrimônio | Moldura, referência, emissão, resultados/pendências, responsáveis e assinaturas | `gerarConferenciaPatrimonio`, testes operacionais |
| Membros | Listagem oficial em PDF paisagem; mesmas oito colunas da impressão anterior, sem CPF; contexto, emissão e paginação. Data completa mantida quando conhecida | `membros_pdf.dart`, `app.dart`, `membros_pdf_test.dart`, `membros_test.dart` |
| Termo LGPD | PDF individual com igreja/logo, versão do termo, emissão, continuidade, texto vigente e assinaturas; CPF apenas neste documento individual; responsável legal quando necessário | `gerarTermoMembroPdf`, nova rota privada e testes de membros |
| Certificado sem logo | Nome da igreja visível; modelo clássico e assinatura/carimbo mantidos | `certificado_pdf.dart`, testes operacionais/certificado |
| Etiquetas | Grade e QR preservados; igreja integrada de forma compacta, sem rodapé operacional de página | `bazar_pdf.dart`, `patrimonio_pdf.dart`, rotas e testes de 24/25 etiquetas |
| CSV de membros e vendas do Bazar | Escape comum com neutralização de texto perigoso, inclusive após espaços/controles; números legítimos preservados | `csv.dart`, `membros_test.dart`, `bazar_test.dart`, `csv_seguro_test.dart` |
| CSV de estoque do Bazar e Repertório | Proteção completada, com colunas numéricas explícitas; BOM, CRLF, separador e importação mantidos | `bazar_painel_test.js`, `repertorio_painel_test.js` |
| CSV do Patrimônio | Proteção existente mantida; exportação recebe os filtros efetivos da tela | `patrimonio_api_test.dart`, `relatorios_painel_test.js` |
| Filtros do Patrimônio | Busca, situação e categoria enviados ao servidor e aplicados **depois** da autorização do ministério; situação padrão da tela exclui baixados explicitamente | `ptQueryEscopo`, `_bensRelatorio`, testes de isolamento/filtros |
| E-mail de Inscrições | Mesma moldura institucional, logo CID, fallback e rodapé; estados, texto simples e cancelamento preservados | `email_inscricao.dart`, `email_inscricao_identidade_test.dart`, chamada em `app.dart` |
| Entrega dos arquivos privados | Novos PDFs e CSVs/relatórios ajustados com `private, no-store`; sem ampliação de permissões | Rotas de membros/Patrimônio e testes 401/403/200 |

Os CSVs continuam sendo contratos de dados, sem logo ou linhas institucionais extras. O de Repertório continua separado por vírgula; os demais mantêm ponto e vírgula. Avisos técnicos em texto simples e o TXT do monitor continuam como exceções documentadas.

### 10.2 Mudança de uso no painel

- **Membros → Baixar PDF:** baixa a listagem oficial com os filtros selecionados. A impressão é feita pelo leitor de PDF.
- **Ficha → PDF do termo:** baixa o termo vigente individual para imprimir, assinar e anexar. Não registra autorização nem altera a ficha ao baixar.
- Rotas novas: `GET /api/membros/relatorio.pdf` e `GET /api/membros/<id>/termo-lgpd.pdf`, protegidas pela permissão de Membros.
- Busca, situação, categoria e ministério do Patrimônio passam a acompanhar o PDF/CSV. Acesso por ministério continua sendo validado no servidor.
- Emitir arquivos não envia e-mail nem registra contato, assinatura, aprovação ou aceite automaticamente.

### 10.3 Homologação e limites

Foram acrescentados testes do conteúdo real dos streams PDF, contexto de emissão determinístico, continuidade, última linha, cabeçalho repetido, certificado sem logo, filtros, escape CSV e acesso privado. O transporte do e-mail de Inscrições foi testado contra SMTP local com TLS, com arquivo de logo presente/ausente/omitido, sem enviar mensagens reais.

A revisão independente também levou a regressões específicas para NUL/SOH/DEL nos CSVs e observações/encaminhamentos com muitas quebras de linha. Textos extensos de escalas, conferência e encaminhamentos da ata passam a uma seção de continuação, referenciada na tabela/cartão, sem perda do último trecho nem das assinaturas. As células/observações curtas continuam no seu local original.

**Validação final antes do commit:** `dart analyze` sem problemas; **779 testes Dart e 228 testes JavaScript aprovados** nas suítes completas do servidor/painel. Esta verificação inclui a integração sobre o commit `4bc018a` de Gestão da Casa, preservado durante a adequação.

Foram geradas **12 amostras sintéticas, totalizando 54 páginas**, incluindo relatórios longos, documento vazio sem logo, termo, certificado sem logo e folhas com 25 etiquetas. A validação externa com PyMuPDF conferiu, em cada página aplicável, igreja, sistema, emissão/filtros na primeira página, paginação, logo e limites físicos do texto, além do último trecho das observações extensas. As primeiras/últimas páginas e a folha de contato foram renderizadas e usadas na revisão visual.

**Ainda não substitui:** impressão física em preto e branco, calibragem de corte das etiquetas, leitura óptica de QR em papel, homologação do usuário e conferência em todos os clientes de e-mail. Nenhum dado real da igreja é usado nas amostras.

**Limitação de fontes mantida:** os PDFs operacionais usam fontes padrão offline, com acentos Latin-1 e normalização de pontuação. Caracteres fora desse repertório ainda exigem fonte incorporada apropriada para garantia integral; não se declara suporte universal Unicode. O certificado pode usar as fontes já empacotadas no projeto.

### 10.4 Como reproduzir as amostras

Em `server/`, escolhendo uma pasta nova (o gerador não sobrescreve amostras):

```powershell
$pasta = Join-Path "$env:LOCALAPPDATA\Temp\opencode" ("diako-amostras-" + (Get-Date -Format yyyyMMdd-HHmmss))
dart run tool/amostras_relatorios.dart $pasta
uv run --with pymupdf --with pillow python tool/conferir_amostras_relatorios.py $pasta
```

O comando opcional Python produz `verificacao.json`, `contato.png` e prévias das páginas na pasta escolhida; PyMuPDF/Pillow não são dependências do servidor em produção.

### 10.5 Estado de publicação

Esta revisão altera geradores, integrações e testes, além da documentação. O baseline da auditoria é a versão 1.83.0; consulte o histórico Git para identificar os commits de adequação. **Commit e push não equivalem a deploy**: a publicação em produção precisa seguir o fluxo de implantação e suas verificações.
