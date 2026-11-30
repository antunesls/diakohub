# Patrimônio dos Ministérios — Plano de implementação

> **For Claude:** REQUIRED SUB-SKILL: Use subagent-driven-development para executar este plano por tarefa, com revisão de requisitos e qualidade.

**Objetivo:** controlar bens individuais, empréstimos e conservação por ministério, com acessos explícitos de Gestão/Consulta e visão global autorizada.

**Arquitetura:** módulo independente do Bazar, no painel existente. Serviço Dart aplica autorização por proprietário em toda leitura/escrita; persistência JSON pelo Store, fotos privadas e documentos gerados somente após autorização. Cada bem concentra seu estado e histórico; operações serializadas evitam dois empréstimos simultâneos.

**Tecnologias:** Dart/Shelf, Store JSON, JavaScript sem framework, HTML/CSS do painel, package:pdf e QR já existentes.

## Escopo aprovado
- Bem individual com código imutável, nome, categoria, série, foto, origem, aquisição/valor opcionais, conservação, local habitual/atual e responsável.
- Proprietário: ministério cadastrado ou `igreja` (Igreja / Uso geral). Sem vínculo automático com os perfis de Bazar ou com integrantes de ministérios.
- Por usuário/proprietário: `gestao` ou `consulta`; administrador e permissão `patrimonioGeral` têm visão e gestão global. Só estes concedem acessos locais. A atribuição do perfil global continua na administração de usuários.
- Consulta não altera registros, inclusive conferência. Dados recebidos em empréstimo têm projeção reduzida (sem valores, histórico privado ou outros bens do proprietário).
- Empréstimo para membro ou ministério, responsável membro e data prevista obrigatórios. Origem registra saída e retorno; devolução parcial por bem; avarias ficam no histórico.
- Manutenção simples, custo em centavos, baixa com justificativa e histórico permanente.
- Conferência por proprietário/local, com lista/QR, resultados presente/faltante/avariado. QR abre o painel autenticado, nunca acesso público aos bens.
- Valores sem depreciação e sem impacto na arrecadação/estoque do Bazar.

## Mapa de contexto
| Arquivos | Alteração/padrão |
|---|---|
| `server/lib/patrimonio.dart`, `server/test/patrimonio_test.dart` | Domínio, autorização, validação, estados e concorrência |
| `server/lib/store.dart`, `server/lib/ministerios.dart` | Coleções novas e bloqueio de exclusão de proprietário referenciado |
| `server/lib/permissoes.dart`, `server/lib/app.dart` | Entrada do módulo, perfil global, API e capacidades por escopo |
| `server/lib/patrimonio_pdf.dart`, `server/lib/backup.dart` | Etiquetas/relatório filtrados, fotos e restauração segura sem conceder acessos |
| `server/web/patrimonio.js`, `patrimonio.css`, `painel.html`, `menu-lateral.js`, `painel.js` | Telas no padrão existente, filtros, formulários, ações e atualização ao vivo |
| `server/test/patrimonio_api_test.dart`, `patrimonio_web_test.js` | Matriz de segurança, endpoints, apresentação e navegação |
| `README.md`, `server/web/ajuda-patrimonio.html` | Guia e regras de acesso |

**Referências:** `bazar.dart`, `bazar_pdf.dart`, `bazar.js`, `gestao-casa.js`, `anexos_casa.dart`, `ministerios.dart`, testes de API do Bazar, componentes `el`, `botao`, `mensagem`, `api` e tokens CSS existentes.

**Riscos e decisões:** autorização deve cobrir IDs, fotos, PDF/CSV e QR; revogação imediata; não restaurar concessões de acesso a partir de backup comum; não expor ficha completa de membros; não excluir ministério com patrimônio; manter dados e funções já existentes. Não publicar nem fazer deploy nesta tarefa sem novo pedido.

## Tarefa 1 — Domínio e persistência
1. Escrever testes de falha para isolamento, acessos locais/globais, identificação, valores, empréstimos, devoluções parciais, avarias, manutenção, baixa, conferência e corrida concorrente.
2. Executar `dart test test/patrimonio_test.dart` em `server` e confirmar RED.
3. Criar `Patrimonio(Store, {agora})`, com autorização central por `Conta`, registros sem exclusão física, validação estrita e operações serializadas. Adicionar coleções e impedir exclusão de ministério referenciado.
4. Reexecutar testes e `dart analyze`; revisar requisitos e qualidade antes da próxima tarefa.

## Tarefa 2 — API, documentos e backup
1. Testes RED em `patrimonio_api_test.dart`: 401 sem sessão, nenhum acesso implícito, 403 entre escopos/consulta, concessão/revogação, projeção de empréstimos recebidos, foto privada e documentos filtrados.
2. Adicionar permissões `patrimonio`, `patrimonioGeral` e perfil global. Rotas `/api/patrimonio/...` exigem sessão e autorização de recurso no domínio; `/api/eu` inclui entrada do módulo quando houver concessões.
3. Rotas para contexto/listagem, bens, movimentações, empréstimos, devoluções, manutenção, baixa, conferências, acessos, seleção mínima de pessoas/usuários, foto e etiquetas/relatório PDF/CSV.
4. Incluir fotos em backup/restauração e validar integridade; concessões ficam fora do backup comum como contas/perfis.
5. Executar os testes novos e regressões de permissões/backup.

## Tarefa 3 — Interface e documentação
1. Testes RED para menu, seção e ações conforme capacidade. Usar os mesmos tokens, cabeçalhos, cards, tabelas, diálogos e botões do painel, sem redesenhar a identidade.
2. Criar aba Patrimônio: escopo, busca, situações, cartões de resumo e bens; ficha com foto/histórico; empréstimos enviados/recebidos; conferências; acessos (somente global).
3. Formulários com validação, erro acessível, bloqueio de envio duplicado, confirmação de baixa, retorno parcial e estados vazios. Leitura de QR com câmera quando suportada e alternativa por código/leitor.
4. Incluir ajuda e integração no menu/atualização ao vivo. Verificar layout mobile e desktop com evidência disponível.

## Tarefa 4 — Validação final
1. `dart analyze` e `dart test` em `server` e `packages/diako_core`.
2. `node --check` nos JS alterados e `node --test` em todos os testes JS.
3. Revisão independente de requisitos; depois revisão de segurança/qualidade, corrigindo apontamentos.
4. `git diff --check`; comparar item a item o escopo aprovado com o entregue, registrar limites honestamente e apresentar resultado ao usuário.

## Progresso
- [x] Escopo aprovado e mapa de contexto; worktree isolada `feat/patrimonio-ministerios`, baseada no Bazar completo.
- [x] Domínio e persistência (48 testes do domínio; empréstimos embutidos nos bens, em vez de coleção separada, para atomicidade).
- [x] API, documentos e backup (snapshot JSON+fotos, upload/remoção e restauração compartilham trava reentrante por pasta).
- [x] Interface e documentação; teste real em Edge/Playwright cobrindo cadastro, empréstimo, edição durante uso, devolução, conferência e manutenção com custo preservado.
- [x] Validação funcional completa; revisões independentes de aderência e qualidade aprovadas, sem pendências importantes/críticas.

## Revisão funcional e correções
- Histórico passou a exibir os detalhes preservados de avarias, custos e justificativas.
- Edição de metadados durante empréstimo/manutenção não reenvia campos exclusivos do retorno.
- Conclusão de manutenção preserva o custo anterior quando o valor fica vazio.
- Empréstimos recebidos incluem somente identificação mínima do destino e indicação de atraso.
- Devolução usa os itens pendentes do empréstimo específico, não apenas o estado atual do bem.
- Rótulo da conferência alinhado ao filtro por local atual.
- Restauração: validar estrutura interna e compartilhar fila patrimonial antes da entrega final.
- Sessão encerrada fecha diálogos e invalida respostas pendentes; teste de corrida real assegura que uma resposta já autorizada não reabra a ficha após logout.
- Upload também revalida a sessão depois da recarga, com regressão funcional automatizada usando o handler real.
- Backup deve proteger o intervalo completo entre leitura dos JSON e das fotos contra substituição/remoção concorrente.

## Rastreabilidade do escopo aprovado
| Requisito | Situação / evidência |
|---|---|
| Identidade visual existente, desktop e celular | ✅ Tokens de `estilo.css`, componentes do painel e screenshots/testes reais Edge/Playwright; sem transbordamento da página móvel |
| Bens individuais, código, categoria, série, foto e QR | ✅ Domínio, API privada e ficha; etiquetas PDF com link autenticado |
| Ministério proprietário ou Igreja / Uso geral | ✅ Escopos explícitos; bloqueio de exclusão de ministério referenciado |
| Gestão e Consulta por usuário e ministério | ✅ Matriz de testes de domínio/API; Consulta não escreve nem confere |
| Administrador e gestor geral com visão global | ✅ Permissão/perfil próprios; concessões locais apenas por globais |
| Sem acesso automático por Bazar ou integrantes | ✅ Testes de negação e permissões independentes |
| Local habitual/atual, responsável e movimentação | ✅ Cadastro, ficha, movimentação e histórico |
| Empréstimo para membro/ministério com responsável e prazo | ✅ Validação estrita e bloqueio de bens indisponíveis/concorrência |
| Origem registra, retorno parcial e avarias | ✅ Agregado por empréstimo e retorno por item; destinatário separado do responsável |
| Destino vê somente os recebidos | ✅ Projeção mínima sem foto privada, valores ou histórico da origem |
| Aquisição/valor opcionais e manutenção simples com custo | ✅ Centavos inteiros; custo anterior preservado quando não alterado |
| Baixa justificada e histórico permanente | ✅ Sem exclusão física de bens; detalhes de serviços/avarias/justificativas visíveis |
| Conferência por local, lista e QR | ✅ Snapshot congelado, resultados por item e fechamento imutável; não conferidos são explicitamente informados como faltantes |
| Relatórios PDF/CSV, etiquetas e fotos com autorização | ✅ Testes entre ministérios, CSV neutraliza fórmulas e fotos não são públicas |
| Backup/restauração sem importar concessões | ✅ Validação completa antes da alteração, fila compartilhada e snapshot protegido contra troca física de fotos |
| Encerramento de sessão seguro | ✅ Diálogos fechados, estado/blobs limpos e respostas antigas invalidadas, incluindo troca A→B durante upload |

**Limites deliberados:** sem depreciação contábil, sem solicitação/aprovação de empréstimos e sem agenda de manutenção preventiva, conforme decisões aprovadas. Câmera QR depende de suporte do navegador e HTTPS; código digitado/leitor físico e abertura pela câmera nativa são alternativas. A câmera física não foi validada neste ambiente; foram validados a interface e os fluxos por código/lista.

## Evidências finais
- `server`: `dart analyze` sem problemas; `dart test` **717 aprovados**.
- `packages/diako_core`: `dart analyze` sem problemas; `dart test` **118 aprovados**.
- JavaScript: sintaxe dos três scripts alterados válida; suíte completa `node --test` **197 aprovados**.
- **Total: 1.032 testes automatizados aprovados**, além dos fluxos reais de navegador.
- Edge/Playwright, com dados temporários e servidor em loopback: login, consulta, cadastro, localização por código, empréstimo, edição em uso, retorno parcial suportado pelo domínio/API, devolução, conferência, manutenção com custo preservado, detalhes do histórico e layout desktop/mobile sem transbordamento.
- Teste de corrida no navegador: resposta já autorizada antes do logout não reabre ficha depois dele.
- Teste de permissões no navegador: Consulta sem escrita, isolamento por ministério, QR negado preserva a listagem autorizada e revogação limpa os dados.
- Revisão independente de aderência: domínio, API, UI e backup aprovados, incluindo concorrência JSON/fotos.
- Revisão independente de qualidade: escopo completo aprovado; reexecução de 163 testes patrimoniais pelo revisor sem falhas.
- Servidor temporário de validação encerrado. Nenhum dado de produção foi usado ou alterado; sem push/deploy nesta tarefa.

**Limite operacional da trava:** coordena operações dentro do mesmo isolate do servidor. Não pretende sincronizar processos independentes, edições manuais ou caminhos equivalentes por links simbólicos; o serviço deve manter seu modelo atual de uma instância por pasta de dados.

## Decisão de finalização
O usuário escolheu **Integrar na main**: fazer commit e integrar localmente, preservando o Bazar completo. Push e deploy não fazem parte desta autorização. Reexecutar a validação na main após a integração.
