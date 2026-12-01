# Padrão de relatórios e documentos do DiakoHub

**Versão:** 1.0 · **Data:** 01/12/2026

**Base visual:** identidade da igreja utilizada no site e nos e-mails institucionais.

**Situação:** padrão de referência implementado nos geradores e fluxos descritos na [auditoria de conformidade](AUDITORIA-RELATORIOS.md#10-revisão-após-a-adequação). A auditoria distingue verificação de código/testes, amostras renderizadas e homologação física ainda pendente.

## 1. Objetivo e abrangência

Garantir que uma pessoa reconheça a origem, entenda o conteúdo e consiga conferir o contexto de qualquer relatório, mesmo depois de baixado, impresso ou encaminhado.

O padrão cobre:

- Relatórios operacionais: escalas, atas, Bazar, Patrimônio e listagem de membros.
- Documentos específicos: certificado de batismo e termo LGPD.
- Etiquetas do Bazar e do Patrimônio.
- Exportações CSV e seus modelos de importação.
- Identidade dos e-mails que acompanham documentos ou comunicações institucionais.

**Não são relatórios impressos:** telas de consulta, JSON da API, backups, anexos enviados pelo usuário, importações de Word/PDF, slides, cartazes, fundos de projeção e QR avulso. O diagnóstico técnico em TXT tem exceção própria (§ 9). Não criar cabeçalho visual dentro desses formatos.

## 2. Identidade visual

Fonte de referência: [`server/web/estilo.css`](../server/web/estilo.css), variáveis de `:root`. Não inventar uma paleta por módulo.

| Elemento | Padrão |
|---|---|
| Marca | Logo da igreja: `server/web/logo.png`; proporção original, sem corte ou distorção |
| Identificação | Nome da igreja vindo da configuração; nunca fixar o nome de uma instalação no gerador |
| Verde institucional | `#1f5f5b` |
| Verde escuro | `#16443f` |
| Fundo de destaque | `#dceae7` |
| Texto | `#2e2d2a` |
| Texto secundário | `#5f5c55` |
| Linhas discretas | `#e4e0d6` |
| Papel de relatório | Branco; reservar o creme `#f7f5f0` para comunicação digital e áreas discretas |
| Títulos | Fraunces quando disponível; alternativa serifada compatível |
| Corpo e tabelas | Inter quando disponível; alternativa sem serifa compatível |

**PDF offline:** não depender de Google Fonts, CDN ou de rede para gerar ou abrir o arquivo. Incorporar fontes disponíveis no projeto ou usar fontes locais/padrão compatíveis. Preservar acentos e símbolos necessários ao conteúdo. Não basta declarar o nome de uma fonte que não foi incorporada.

O uso de Helvetica/Times como alternativa é aceitável quando mantém legibilidade e conteúdo. Avisos de fonte nos testes exigem conferência de caracteres; não são, por si só, prova de texto corrompido.

O dourado fica reservado ao certificado clássico aprovado, não ao cabeçalho de relatórios operacionais. Emojis não substituem o logo e não devem ser essenciais à leitura de um PDF.

## 3. Estrutura obrigatória dos relatórios operacionais

```text
┌──────────────────────────────────────────────────────────────┐
│ [Logo]  Nome da igreja                                       │
│         Título do relatório                                  │
│         Ministério / período / edição ou referência           │
├──────────────────────────────────────────────────────────────┤
│ Filtros: ...                                                 │
│ Emitido em: DD/MM/AAAA HH:mm — fuso informado                  │
│ Situação: rascunho / finalizado / aprovado, quando aplicável   │
│                                                              │
│ Resumo e totais → tabelas/seções → observações/assinaturas     │
│                                                              │
├──────────────────────────────────────────────────────────────┤
│ Nome da igreja · DiakoHub · Uso interno       Página X de Y    │
└──────────────────────────────────────────────────────────────┘
```

### 3.1 Cabeçalho

- **REL-01 — Origem:** logo e nome da igreja na primeira página. Na ausência do arquivo, manter o nome em destaque, sem ícone de imagem quebrada.
- **REL-02 — Identificação:** título explícito e referência: mês da escala, número/data da ata, edição do Bazar, ministério ou conferência do Patrimônio.
- **REL-03 — Contexto:** registrar os filtros realmente aplicados e o escopo dos dados. Sem filtro, escrever “Todos os registros autorizados” ou equivalente preciso. Não dizer “todos” quando o acesso é limitado a um ministério.
- **REL-04 — Emissão:** data e hora de geração, com fuso identificado. A data da reunião, do casamento ou da edição não substitui a emissão. Usar um único instante por documento, preferencialmente recebido pelo gerador para permitir testes determinísticos. Não presumir que o relógio do navegador e o do servidor estão no mesmo fuso.
- **REL-05 — Continuidade:** nas páginas seguintes, cabeçalho compacto com igreja, título e referência. O logo grande não precisa se repetir.

### 3.2 Conteúdo

- **REL-06 — Hierarquia:** título de 18–24 pt; seção de 11–13 pt; corpo de 10–11 pt; tabelas de 9–10 pt; notas e rodapé de 8–9 pt. Tabelas muito densas podem usar 8 pt, com justificativa e inspeção visual.
- **REL-07 — Tabelas:** cabeçalho legível e repetido nas quebras; texto à esquerda, valores e quantidades à direita; unidade no rótulo; contraste suficiente em preto e branco. Não depender apenas de cor para indicar estado.
- **REL-08 — Integridade:** preservar nomes completos quando necessários, acentos, casas decimais, sinais e totais. Não cortar silenciosamente observações ou linhas. Exibir estado vazio em vez de uma página aparentemente quebrada.
- **REL-09 — Estado e validade:** informar rascunho, aprovação, cancelamento ou conferência em aberto quando o módulo fornecer esse estado. Não inventar aprovação ou assinatura; imagens de assinatura não equivalem a uma assinatura digital certificada.

### 3.3 Rodapé

- **REL-10 — Rodapé fixo:** em todas as páginas, identificação da igreja e do DiakoHub à esquerda e “Página X de Y” à direita, separados do conteúdo por linha discreta.
- **REL-11 — Classificação:** relatório interno deve indicar “Uso interno”; documento restrito, “Documento sigiloso”. Isso não substitui a autorização de acesso. Documento destinado a divulgação usa classificação correspondente, nunca dados privados por padrão.
- A referência pode acompanhar o rodapé quando necessária para identificar uma folha solta. Emissão pode ficar no bloco de contexto, sem repetição obrigatória no rodapé.
- Deixar área reservada para o rodapé: nunca sobrepor tabelas, assinaturas ou número de página.

### 3.4 Papel, margens e impressão

- **REL-12 — Geometria:** A4 retrato como padrão; A4 paisagem para quadro mensal ou tabela larga. Margens de referência de 14 mm; variações entre 12 e 17 mm são permitidas quando documentadas e sem cortes.
- Repetir o cabeçalho de tabelas longas; não deixar título isolado no fim da página. Quebrar textos extensos entre páginas de forma legível.
- Não encolher uma tabela inteira até ficar ilegível: ajustar orientação, larguras ou divisão em seções.
- Em HTML impresso, declarar regras de impressão, margens e repetição de cabeçalho. O cabeçalho/rodapé automático do navegador não garante o padrão, pois depende da configuração de quem imprime.
- Se o motor de impressão não garantir paginação e rodapé, documentar a limitação e preferir PDF gerado pelo servidor para a saída oficial.

## 4. Dados, acesso e nomes de arquivo

- **REL-13 — Segurança:** autorização e escopo devem ser aplicados antes da geração. Não ampliar acesso ao trocar o formato da saída. Arquivo baixado ou encaminhado não deve carregar tokens, senhas, links administrativos secretos ou dados além da finalidade.
- **REL-14 — Formatação:** datas em `DD/MM/AAAA`; data/hora em `DD/MM/AAAA HH:mm`, com fuso quando relevante; moeda em `R$ 1.234,56`; ausência de valor não vira zero. Códigos, CPF e telefone são texto, preservando zeros à esquerda. Não usar centavos como se fossem reais.
- **REL-15 — Identificação técnica:** nome previsível, sem caracteres perigosos, por exemplo `escala-louvor-2026-12-paisagem.pdf`, `bazar-2026-12-01.pdf` ou `patrimonio-infantil-2026-12-01.pdf`. Metadados do PDF devem informar título e igreja como autora; o sistema pode constar como produtor.
- Arquivos privados entregues pela API devem evitar cache compartilhado. Confirmar `Content-Type` e `Content-Disposition` corretos.
- CPF, contatos pessoais, dados de menores e observações internas exigem revisão explícita de finalidade e perfil. Não imprimir CPF em listagens gerais por conveniência.

## 5. Conteúdo obrigatório por módulo

| Saída | Contexto e conteúdo que não podem se perder na padronização |
|---|---|
| Escalas | Tipo, mês/ano, dia/hora do culto, funções e pessoas; observações; músicas, tom e primeira nota quando existentes; manter as variantes quadro e cartões |
| Atas | Número/tipo/data, ministério, local/horários, situação, presença, pauta, deliberações, encaminhamentos, retificações e assinaturas; preservar sigilo |
| Bazar | Edição/período/local, arrecadação, vendas/cancelamentos, ticket médio, descontos, meios de pagamento, categorias, vendedores, caixas, baixas e comparativos |
| Patrimônio | Ministério/escopo, filtros, código, equipamento, quantidade, local, situação e valor com unidade; contagem coerente com os dados |
| Conferência patrimonial | Referência da conferência, ministério/local, abertura/conclusão, responsáveis, presentes/faltantes/avariados/pendentes, observações e assinaturas |
| Membros | Filtros, total, nome, aniversário e demais colunas autorizadas; finalidade e uso interno; não confundir data de nascimento incompleta com data conhecida |

Não exigir totais sem significado: quantidade de pessoas é útil em membros; somar CPF ou códigos não é.

## 6. CSV: padrão de dados, não de papel

CSV **não recebe logo, cabeçalho institucional extra, rodapé, paginação ou linhas de totais misturadas aos registros**. Esses elementos quebrariam a leitura por planilhas e importadores.

Requisitos próprios:

1. UTF-8 com BOM para as exportações destinadas ao Excel; primeira linha com os nomes das colunas.
2. Ponto e vírgula para novos contratos voltados ao Excel brasileiro. **Exceção de compatibilidade:** o Repertório usa vírgula para interoperar com a importação existente; não trocar esse separador silenciosamente.
3. Escapar delimitadores, aspas e quebras de linha; registros separados por CRLF.
4. Tratar texto que possa ser interpretado como fórmula, inclusive prefixos perigosos após espaços/caracteres de controle: `=`, `+`, `-`, `@`, tabulação e retorno de carro. Não transformar números negativos legítimos em texto sem avaliar o tipo da coluna.
5. Indicar unidade no cabeçalho. Campo em centavos é permitido se identificado como tal, por exemplo `Aquisição (centavos)`.
6. Preservar filtros/escopo e autorizações. Se a exportação não refletir a busca da tela, informar isso claramente antes do download ou adequar o comportamento.
7. Manter contrato de importação estável; mudanças de colunas, nomes, separador ou tipos exigem revisão dos consumidores e testes de ida e volta.

O arquivo-modelo de membros é um artefato auxiliar de importação, não um relatório preenchido. Não aplicar a ele a moldura de impressão.

## 7. Exceções para documentos específicos

### Certificado de batismo

Manter o modelo clássico já aprovado: A4 paisagem, moldura verde/dourada, logo, título cerimonial, nome do batizado, data de batismo, local/emissão, assinatura e carimbo opcionais. Não impor tabela, cabeçalho compacto ou rodapé de relatório a uma peça cerimonial de uma página.

**Verificação necessária:** a igreja deve continuar identificável quando o logo estiver ausente. Só o autor nos metadados não substitui o nome visível no certificado.

### Termo LGPD

Cabeçalho com igreja, título e versão do termo; logo quando disponível. Preservar o texto aprovado, a identificação necessária, o local/data e as assinaturas, inclusive responsável legal quando aplicável. A emissão e a versão do texto são dados diferentes. Documento de mais de uma página precisa identificar sua continuidade sem alterar cláusulas.

### Etiquetas

Não aplicar margens, cabeçalho ou rodapé de página que alterem a grade de corte. Identificação compacta do módulo, código legível e QR funcional são prioritários. Logo é opcional quando o espaço não permite; marca/igreja pode aparecer em texto compacto. Preço é obrigatório no Bazar quando previsto na etiqueta; informação privada não vai dentro do QR.

Testar folha cheia, última folha parcial e impressão a 100%, sem “ajustar à página”.

## 8. E-mails institucionais

E-mail não tem rodapé paginado. Deve manter a mesma identidade:

- Logo incorporado por CID `logo@diakohub`, com alternativa textual do nome da igreja se o arquivo faltar.
- Fundo claro, cartão branco central, verde institucional, título serifado e corpo sem serifa. Largura entre 560 e 600 px, compatível com os modelos existentes.
- CSS inline e tabelas de apresentação; texto alternativo no logo; parágrafos curtos; texto simples acompanhando o HTML.
- Rodapé com igreja e DiakoHub. “Aviso automático” é permitido quando realmente automático.
- Conteúdo digitado deve ser escapado; assunto não aceita quebras de linha. Não incluir dados privados na prévia da caixa de entrada sem necessidade.
- Botão apenas quando houver ação real. E-mail de parabéns não precisa de botão nem de link de cancelamento de devocionais.
- Consentimentos, destinatários, cópia oculta e confirmação de envio continuam seguindo as regras de cada módulo.

Implementação de referência: `montarMolduraEmailIgreja` em [`server/lib/email_devocionais.dart`](../server/lib/email_devocionais.dart), compartilhada com Casais. Cadastro e atas têm molduras equivalentes ainda duplicadas em `email_mensagens.dart`.

## 9. Exceções técnicas

Avisos de falha de backup, teste SMTP e notificação de nova mensagem podem permanecer em texto simples: entrega, privacidade e legibilidade têm prioridade sobre decoração. Se passarem a HTML, devem seguir a moldura institucional.

O diagnóstico do agente (`diako-monitor.txt`) permanece em texto simples, sem logo ou paginação. Deve priorizar estado, datas/eventos, legibilidade e remoção de credenciais. Esta auditoria não certifica todas as regras de redação de segredos do monitor.

## 10. Checklist para aprovar uma saída

- [ ] Formato classificado: relatório operacional, documento específico, etiqueta, CSV ou comunicação.
- [ ] Origem e igreja identificáveis, inclusive sem logo.
- [ ] Título, referência, filtros/escopo e situação corretos.
- [ ] Emissão e fuso informados quando exigidos.
- [ ] Cabeçalho e rodapé presentes em todas as páginas aplicáveis.
- [ ] Paginação “Página X de Y” correta; tabelas continuam com cabeçalho.
- [ ] Documento vazio, longo e multipágina verificados; nomes longos não cortados.
- [ ] Acentos, símbolos, zeros à esquerda e valores testados.
- [ ] Permissões e filtros preservados; dados privados minimizados.
- [ ] Fontes e imagens funcionam sem acesso à rede.
- [ ] CSV abre no consumidor previsto e não executa fórmulas originadas de texto.
- [ ] Comparação visual de amostras e impressão em preto e branco realizadas.
- [ ] Exceção documentada, com motivo; testes aprovados não substituem inspeção visual.

## 11. Manutenção

Toda nova saída deve entrar no inventário da [auditoria](AUDITORIA-RELATORIOS.md), com gerador, contrato e testes. Mudança de identidade deve atualizar esta norma e os testes correspondentes.

A moldura PDF e o contexto de emissão estão em `server/lib/relatorio_pdf.dart`; o escape CSV comum do servidor está em `server/lib/csv.dart`. Membros e termo LGPD usam PDFs privados do servidor, sem depender dos rodapés do navegador. Os exportadores JavaScript mantêm o mesmo contrato de proteção com testes de regressão.

A adequação não pode remover conteúdo, filtros ou regras específicas de um módulo. A consolidação das molduras equivalentes de e-mail que ainda estão duplicadas é uma melhoria de manutenção, não uma licença para mudar destinatários ou consentimentos.
