# Conformidade dos relatórios — plano de implementação

> **For Claude:** REQUIRED SUB-SKILL: Use executing-plans to implement this plan task-by-task.

**Goal:** Adequar as saídas existentes ao padrão `docs/PADRAO-RELATORIOS.md`, preservando conteúdo, contratos e permissões.

**Architecture:** Uma moldura PDF compartilhada cuida de origem, contexto, emissão UTC e paginação. Geradores mantêm seu conteúdo específico; APIs fornecem logo, instante e filtros autorizados. CSV mantém seu contrato tabular; e-mails reutilizam a moldura institucional existente.

**Tech Stack:** Dart/shelf/pdf, JavaScript sem framework, testes Dart e Node.

## Mapa de contexto e unidades independentes

1. **Moldura e PDFs:** `server/lib/relatorio_pdf.dart`, `escala_pdf.dart`, `ata_pdf.dart`, `bazar_pdf.dart`, `patrimonio_pdf.dart`, `certificado_pdf.dart`; respectivos testes. Aplicar cabeçalhos, filtros, emissão, rodapé e paginação; preservar certificados/etiquetas como exceções.
2. **CSV JavaScript:** `server/web/bazar.js`, `repertorio.js`; testes de texto hostil, delimitador e número negativo. Não alterar layout ou importação.
3. **Inscrições:** `server/lib/email_inscricao.dart` e testes; logo CID, fallback e moldura compartilhada, sem alterar os estados e links privados.
4. **Integração e documentos de membros:** `server/lib/app.dart`, `membros_pdf.dart`, `csv.dart`, `bazar.dart`, `patrimonio_api.dart`, `server/web/painel.js`, `patrimonio.js`, `painel.html`. Rotas PDF privadas para membros e termo, filtros coerentes e proteção de CSV.
5. **Verificação e auditoria:** executar suítes completas, revisar saídas sintéticas (sem dados reais), atualizar a auditoria e explicitar limites de homologação física.

## Sequência verificável

Para cada unidade: escrever teste de regressão; executar e observar a falha; implementar a menor mudança compatível; executar novamente. Integrar alterações em arquivos compartilhados apenas pela sessão principal. Sem commit/deploy automático nesta solicitação.

### Contrato da moldura

`MolduraRelatorioPdf(igreja:, titulo:, referencia: '', filtros: 'Todos os registros autorizados', emissao:, logo:, sigiloso: false)` expõe `cabecalho(pw.Context)` e `rodape(pw.Context)`. Capturar a emissão uma única vez, convertida a UTC e rotulada explicitamente. Nome da igreja sempre legível, mesmo sem logo.

### Critérios de aceite

- PDFs operacionais: origem/contexto/emissão/rodapé/páginas; tabela multipágina com títulos repetidos.
- Membros e LGPD: PDF oficial via API autorizada, filtros e texto vigente preservados; sem dependência dos rodapés do navegador.
- Patrimônio: busca, situação e categoria exportadas iguais à tela, após autorização do ministério.
- CSV: BOM/CRLF/colunas/separador preservados; texto hostil neutralizado sem danificar negativos numéricos.
- Inscrições: moldura/logo/fallback com o mesmo cancelamento e situações.
- Certificado sem logo: igreja visível. Etiquetas: grade preservada.
- Auditoria distingue implementação/testes de homologação física de impressora/QR e de envio real por SMTP.

## Comandos de verificação

Em `server/`: `dart analyze`, `dart test`, `node --test test/*test.js`. Na raiz: `git diff --check`. Conferir HTTP sem login (401) e perfil negado (403) nos testes das novas rotas; gerar dados sintéticos para casos vazio, longo, multipágina e sem logo.

## Resultado da execução

- Moldura e PDFs integrados; membros e LGPD com saída oficial privada pelo servidor.
- CSV seguro e filtros de Patrimônio corrigidos; e-mail de Inscrições com a identidade institucional.
- Casos de borda reproduzidos/corrigidos: controles ASCII em CSV, data de nascimento completa, observações e encaminhamentos com muitas quebras de linha.
- Revisão independente sem bloqueadores após as correções.
- Suítes completas antes do commit, incluindo a base `4bc018a`: 779 testes Dart, 228 JavaScript; análise estática limpa.
- 12 amostras sintéticas/54 páginas verificadas e renderizadas. Homologação física de impressão/QR e Unicode fora de Latin-1 continuam explicitadas na auditoria.
- Commit/push somente mediante solicitação explícita; deploy continua sendo uma etapa separada.
