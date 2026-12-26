import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:diako_core/diako_core.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'agenda.dart';
import 'agenda_google_api.dart';
import 'anexos_casa.dart';
import 'agente_hub.dart';
import 'ata_pdf.dart';
import 'csv.dart';
import 'membros_pdf.dart';
import 'atas.dart';
import 'auditoria.dart';
import 'auth.dart';
import 'backup.dart';
import 'bazar.dart';
import 'bazar_pdf.dart';
import 'patrimonio.dart';
import 'patrimonio_api.dart';
import 'backup_cifrado.dart';
import 'cadastro_publico.dart';
import 'cartazes.dart';
import 'certificado_pdf.dart';
import 'config.dart';
import 'configuracoes.dart';
import 'conversa_pastor.dart';
import 'escala_pdf.dart';
import 'historico.dart';
import 'imagens_palavra.dart';
import 'holyrics.dart';
import 'email_mensagens.dart';
import 'fotos_membros.dart';
import 'artes_qr.dart';
import 'fundos_tv.dart';
import 'galeria.dart';
import 'momentos.dart';
import 'gestao_casa.dart';
import 'casa_patrimonio.dart';
import 'imagens_certificado.dart';
import 'lgpd.dart';
import 'limpeza_escalas.dart';
import 'mensagem_acesso.dart';
import 'ministerios.dart';
import 'pagina_inicial.dart';
import 'perfis.dart';
import 'palavras.dart';
import 'casais_ministerio.dart';
import 'encontros.dart';
import 'materiais.dart';
import 'email_casais.dart';
import 'modelos_casais.dart';
import 'email_inscricao.dart';
import 'inscricao_link.dart';
import 'devocionais.dart';
import 'email_devocionais.dart';
import 'permissoes.dart';
import 'repertorio.dart';
import 'migracao_biografias.dart';
import 'usuarios.dart';
import 'qr_oracao.dart';
import 'store.dart';
import 'tablets_locais.dart';
import 'youtube_info.dart';

/// Monta todas as rotas do servidor.
class Servidor {
  Servidor({
    required this.store,
    required this.auth,
    required this.holyrics,
    required this.cartazes,
    required this.backup,
    required this.pastaWeb,
    required String urlOracao,
    required this.cartazesNoHolyrics,
    required this.historico,
    this.versao = 'dev',
    this.agente,
    Auditoria? auditoria,
    String chaveAgente = '',
    String chaveMural = '',
    this.confiarProxy = false,
    this.cfg,
    this.restauracao,
    this.agenda,
    this.clienteAgenda,
    this.clienteYoutube,
    this.enviarAvisoMensagem,
    this.enviarAvisoCadastro,
    this.enviarAvisoSugestaoLouvor,
    this.enviarRetornoSugestaoLouvor,
    this.enviarAta,
    this.enviarDevocional,
    this.enviarEmailCasal,
    this.enviarInscricao,
    this.senhaMinima = 6,
    DateTime Function()? relogio,
    LimiteTaxa? limitePedidos,
    Galeria? galeria,
    FotosMembros? fotosMembros,
    TermosAssinados? termosAssinados,
    TabletsLocais? tabletsLocais,
    SenhaBackup? senhaBackup,
  })  : auditoria = auditoria ?? Auditoria(store.pasta),
        galeria = galeria ?? Galeria(store.pasta),
        senhaBackup = senhaBackup ?? SenhaBackup(backup.pastaDados),
        fotosMembros = fotosMembros ?? FotosMembros(store.pasta),
        termosAssinados = termosAssinados ?? TermosAssinados(store.pasta),
        tabletsLocais = tabletsLocais ?? TabletsLocais(store.pasta),
        _urlOracaoFixa = urlOracao,
        _chaveAgenteFixa = chaveAgente,
        _chaveMuralFixa = chaveMural,
        _agora = relogio ?? DateTime.now,
         _limitePedidos = limitePedidos ?? LimiteTaxa(maximo: 5, janela: const Duration(minutes: 10)) {
    // No modo agente, cada mudança nos cartazes é copiada para o PC da igreja.
    if (agente != null) {
      store.mudancas.where((t) => t == 'cartazes' || t == 'imagensPalavra').listen((_) => agente!.pedirSincronizacao());
      agente!
        ..tablets = _tabletsParaAgente
        ..aoReceberHistorico = _historicoDoAgente
        ..aoCopiarBackup = backup.registrarCopiaPc;
      // Cada backup gravado também vai para o PC da igreja (fora do servidor).
      backup.aoGravar = (_) => agente!.pedirCopiaBackup();
    }
  }

  /// Tablets pareados com o agente da rede local (data/tablets-locais.json).
  final TabletsLocais tabletsLocais;

  /// Senha da cópia cifrada do backup no PC da igreja (sem ela, a cópia fica desligada).
  final SenhaBackup senhaBackup;

  final Historico historico;

  /// Trilha de quem alterou escalas, repertório, músicas, roteiros e indisponibilidades.
  final Auditoria auditoria;
  final String versao;
  final Store store;
  late final InscricoesPeloLink inscricoesLink = InscricoesPeloLink(store, agora: _agora);
  late final MinisterioCasais ministerioCasais = MinisterioCasais(store, agora: _agora,
      igreja: () => nomeIgreja,
      modelos: () => (
            whatsapp: cfg?.modeloCasaisWhatsapp ?? modeloCasaisWhatsappPadrao,
            email: cfg?.modeloCasaisEmail ?? modeloCasaisEmailPadrao
          ),
      enviar: (email) async {
        if (enviarEmailCasal != null) return enviarEmailCasal!(email);
        final configuracao = cfg;
        if (configuracao == null || !configuracao.smtpConfigurado) {
          throw StateError('Configure o SMTP antes de enviar parabéns.');
        }
        await enviarEmailCasais(configuracao, email, arquivoLogo: p.join(pastaWeb, 'logo.png'));
      });
  late final Encontros encontros = Encontros(store, agora: _agora,
      responsavelValido: (id) => _responsaveisEncontros().any((u) => u['id'] == id));
  late final Materiais materiais = Materiais(store, agora: _agora);
  late final GestaoCasa casa = GestaoCasa(store, agora: _agora);
  late final Bazar bazar = Bazar(store, agora: _agora);
  late final Patrimonio patrimonio = Patrimonio(store, agora: _agora);
  late final Future<void> _patrimonioPronto = patrimonio.carregar();
  late final CasaPatrimonio casaPatrimonio = CasaPatrimonio(casa: casa, patrimonio: patrimonio);
  late final PatrimonioApi _apiPatrimonio = PatrimonioApi(patrimonio: patrimonio, pronto: _patrimonioPronto,
    store: store, auth: auth, urlBase: () => _urlBase, igreja: () => nomeIgreja,
    logo: () => _logoRelatorios, agora: _agora, casa: casaPatrimonio);
  late final AnexosCasa fotosBazar = AnexosCasa.bazar(store.pasta);
  late final AnexosCasa anexosCasa = AnexosCasa(store.pasta);
  late final Atas atas = Atas(store, agora: _agora);
  late final Devocionais devocionais = Devocionais(store,
    urlBase: () => _urlBase, igreja: () => nomeIgreja, agora: _agora, ip: _ip,
    enviar: (email) async {
      final transporte = enviarDevocional;
      if (transporte != null) return transporte(email);
      final configuracao = cfg;
      if (configuracao == null || !configuracao.smtpConfigurado) {
        throw StateError('Configure o SMTP na administração antes de enviar devocionais.');
      }
      await enviarEmailDevocional(configuracao, email, arquivoLogo: p.join(pastaWeb, 'logo.png'));
    },
  );
  late final AnexosCasa anexosAtas = AnexosCasa.atas(store.pasta);
  final Auth auth;
  final PonteHolyrics holyrics;

  /// Presente no modo agente (servidor na internet).
  final HolyricsViaAgente? agente;
  final bool confiarProxy;
  final Cartazes cartazes;

  /// Fotos do carrossel da página inicial (data/galeria).
  final Galeria galeria;

  /// Imagens das Palavras, na subpasta "palavras" dos cartazes (DiakoHub/palavras no Holyrics).
  late final ImagensPalavra imagensPalavra = ImagensPalavra(cartazes.pasta);

  /// Fotos e vídeos dos eventos na faixa "Momentos" da página inicial (data/momentos).
  late final Momentos momentos = Momentos(store.pasta);

  /// Conversa da equipe com o tablet do pastor durante o culto.
  late final ConversaPastor conversaPastor = ConversaPastor(store, _agora);

  /// Imagens de fundo das TVs do mural e de boas-vindas (data/fundos-tv).
  late final FundosTv fundosTv = FundosTv(store.pasta);
  late final ArtesQr artesQr = ArtesQr(store.pasta);

  /// Assinatura e carimbo do certificado de batismo (data/imagens-certificado) — nunca públicos.
  late final ImagensCertificado imagensCertificado = ImagensCertificado(store.pasta);

  /// Fontes do certificado (web/fontes-certificado), lidas na primeira vez que precisa.
  late final FontesCertificado? fontesCertificado =
      FontesCertificado.carregar(p.join(pastaWeb, 'fontes-certificado'));

  /// Fotos do cadastro de membros (data/fotos-membros) — nunca públicas.
  final FotosMembros fotosMembros;

  /// Termos da LGPD assinados em papel (data/termos-lgpd) — nunca públicos.
  final TermosAssinados termosAssinados;
  final Backup backup;
  final String pastaWeb;

  /// Configurações editáveis pela página /admin. Sem elas, valem os valores fixos do construtor.
  final Configuracoes? cfg;
  final Restauracao? restauracao;

  /// Agenda do Google (endereço iCal); null desativa.
  final AgendaGoogle? agenda;

  /// Cliente HTTP do teste de endereço da agenda (substituível nos testes).
  final http.Client? clienteAgenda;

  /// Cliente HTTP da leitura de título e canal no YouTube (substituível nos testes).
  final http.Client? clienteYoutube;
  final Future<void> Function(Mensagem mensagem, String urlPainel)? enviarAvisoMensagem;

  /// Envia o aviso de ficha nova do cadastro público (substituível nos testes).
  final Future<void> Function(ResumoCadastro resumo, String urlRevisar)? enviarAvisoCadastro;
  final Future<void> Function(Map<String, dynamic> resumo, List<String> destinatarios, String urlRevisar)? enviarAvisoSugestaoLouvor;
  /// Retorno individual ao autor; o resumo nunca contém observações internas.
  final Future<void> Function(Map<String, dynamic> resumo, String destinatario, String urlAcompanhar)? enviarRetornoSugestaoLouvor;
  final _limiteSugestoesLouvor = LimiteTaxa(maximo: 5, janela: const Duration(minutes: 10));
  /// Consultas ao oEmbed disparam rede; limitadas por conta, separadas do envio.
  final _limiteYoutubeSugestao = LimiteTaxa(maximo: 20, janela: const Duration(minutes: 10));

  /// Envia uma ata por e-mail (substituível nos testes; sem ele, usa o SMTP do /admin).
  final Future<void> Function(EmailAta email)? enviarAta;
  final Future<void> Function(EmailDevocional email)? enviarDevocional;
  final Future<void> Function(EmailCasais email)? enviarEmailCasal;

  /// E-mails das inscrições pelo link (substituível nos testes; sem ele, usa o SMTP do /admin).
  final Future<void> Function(EmailInscricao email)? enviarInscricao;

  /// Tamanho mínimo da senha ao trocar pelo painel (10 quando o servidor está na internet).
  final int senhaMinima;

  final String _urlOracaoFixa;
  final String _chaveAgenteFixa;
  final String _chaveMuralFixa;

  String get urlOracao => cfg?.urlOracao ?? _urlOracaoFixa;
  String get chaveAgente => cfg?.chaveAgente ?? _chaveAgenteFixa;
  String get chaveMural => cfg?.chaveMural ?? _chaveMuralFixa;
  String get nomeIgreja => cfg?.nomeIgreja ?? Configuracoes.nomeIgrejaPadrao;
  String get _urlMensagens => cfg?.urlMensagens ?? urlOracao.replaceFirst(RegExp(r'/oracao$'), '/mensagens');

  /// false quando "pastaImagensHolyrics" não foi configurada (cartazes ficam em data/cartazes).
  final bool cartazesNoHolyrics;
  final DateTime Function() _agora;
  final LimiteTaxa _limitePedidos;
  final LimiteTaxa _limiteMensagens = LimiteTaxa(maximo: 5, janela: const Duration(minutes: 10));
  final LimiteTaxa _limiteLgpd = LimiteTaxa(maximo: 20, janela: const Duration(minutes: 10));
  final LimiteTaxa _limiteVisitantes = LimiteTaxa(maximo: 5, janela: const Duration(minutes: 10));
  final LimiteTaxa _limiteCadastros = LimiteTaxa(maximo: 5, janela: const Duration(minutes: 10));
  final LimiteTaxa _limiteInscricoes = LimiteTaxa(maximo: 5, janela: const Duration(minutes: 10));
  final LimiteTaxa _limiteConsultaInscricao = LimiteTaxa(maximo: 20, janela: const Duration(minutes: 10));
  final Set<String> _aprovacoesEmCurso = {};
  List<Map<String, String>> _temasCache = [];
  static const maximoTemas = 500;
  DateTime? _temasAtualizados;

  /// Caminho do QR para o ShowImage do Holyrics.
  static const qrHolyrics = '${Config.subpastaHolyrics}/$arquivoQr';

  Handler get handler {
    final r = Router()
      // Página inicial pública (desligada no /admin: vai direto ao painel, como antes).
      ..get('/', _paginaInicial)
      ..get('/api/public/inicio', _inicio)
      ..get('/api/public/eventos/<arquivo>', _icsEvento)
      ..get('/agenda.ics', _icsAgenda)
      ..get('/ajuda/agenda-celular', (Request _) => _pagina('ajuda-agenda-celular.html'))
      // Endereço curto do QR da agenda: a mesma página, que já mostra o botão do aparelho.
      ..get('/agenda', (Request _) => _pagina('ajuda-agenda-celular.html'))
      ..get('/pix.png', _pngPix)
      ..get('/oracao', (Request _) => _pagina('oracao.html'))
      ..get('/mensagens', (Request _) => _pagina('mensagens.html'))
      // LGPD: autorização pelo link (token no #, nunca na URL) e cadastro de visitante pelo QR.
      ..get('/autorizar', (Request _) => _pagina('autorizar.html'))
      ..get('/minha-escala', (Request _) => _pagina('minha-escala.html'))
      // Convidado escalado pelo nome: link temporário (token no #, nunca na URL).
      ..get('/convidado', (Request _) => _pagina('convidado.html'))
      ..post('/api/public/convidado', _escalaDoConvidado)
      ..get('/recepcao', (Request _) => _pagina('recepcao.html'))
      ..get('/bazar/pdv', (Request _) => _pagina('bazar-pdv.html'))
      // Vitrine pública do Bazar: página, dados, fotos dos destaques e o QR que a TV mostra.
      ..get('/bazar', (Request _) => _pagina('bazar.html'))
      ..get('/api/public/bazar', (Request _) => _json({'edicao': bazar.vitrine()}))
      ..get('/bazar/foto/<nome>', (Request _, String nome) async {
        final f = fotosBazar.arquivo(nome);
        if (f == null || !bazar.fotoPublica(nome) || !await f.exists()) return Response.notFound('Foto não encontrada.');
        return Response.ok(f.openRead(), headers: {'content-type': 'image/jpeg', 'cache-control': 'public, max-age=3600'});
      })
      ..get('/bazar/qr.png', (Request _) => Response.ok(gerarPngQrQuadrado('$_urlBase/bazar'),
          headers: {'content-type': 'image/png', 'cache-control': 'no-cache'}))
      ..get('/ajuda/bazar', (Request _) => _pagina('ajuda-bazar.html'))
      ..get('/visitante', (Request _) => cfg?.visitanteQrAtivo == false ? _paginaDesligada() : _pagina('visitante.html'))
      ..get('/cadastro', (Request _) => _pagina('cadastro.html'))
      ..get('/devocional', _paginaDevocional)
      ..get('/devocional/<id>/previa.jpg', _imagemPreviaDevocional)
      ..get('/previa.jpg', _imagemPreviaPadrao)
      // Inscrição em encontro pelo link público. "cancelar" vem antes de <codigo>.
      ..get('/inscricao/cancelar', (Request _) => _pagina('inscricao.html'))
      ..get('/inscricao/<codigo>/qr.png', _qrInscricao)
      ..get('/inscricao/<codigo>', _paginaInscricao)
      ..get('/api/public/inscricao/<codigo>', (Request _, String codigo) =>
          _operacaoCasais(() => inscricoesLink.info(codigo)))
      ..post('/api/public/inscricao/<codigo>', _inscreverPeloLink)
      ..post('/api/public/inscricoes/consultar', (Request req) => _tokenInscricao(req, cancelar: false))
      ..post('/api/public/inscricoes/cancelar', (Request req) => _tokenInscricao(req, cancelar: true))
      ..get('/qr-visitante.png', _qrVisitante)
      ..get('/qr-minha-escala.png', (Request _) => Response.ok(gerarPngQr('$_urlBase/minha-escala', rotulo: 'MINHA ESCALA'),
          headers: {'content-type': 'image/png', 'cache-control': 'no-cache'}))
      ..get('/manifest.webmanifest',
          (Request _) => _arquivo(File(p.join(pastaWeb, 'manifest.webmanifest')), tipo: 'application/manifest+json'))
      ..post('/api/public/autorizacao', _verAutorizacao)
      ..post('/api/public/autorizacao/aceitar', _aceitarAutorizacao)
      ..get('/api/public/visitante', _infoVisitante)
      ..get('/api/public/termo-lgpd', (Request _) => _json({'versao': _termo.versao, 'texto': _termo.texto, 'igreja': _termo.igreja}))
      ..post('/api/public/visitante', _novoVisitantePublico)
      ..post('/api/public/cadastro', _novoCadastroPublico)
      ..post('/api/public/cadastro/<id>/foto', _fotoCadastroPublico)
      ..get(ajudaAgenda, (Request _) => _pagina('ajuda-agenda.html'))
      ..get('/ajuda/usuarios', (Request _) => _pagina('ajuda-usuarios.html'))
      ..get('/ajuda/rede-local', (Request _) => _pagina('ajuda-rede-local.html'))
      ..get('/ajuda/visitantes', (Request _) => _pagina('ajuda-visitantes.html'))
      ..get('/ajuda/falar-com-o-pastor', (Request _) => _pagina('ajuda-pastor.html'))
      ..get('/ajuda/atas', (Request _) => _pagina('ajuda-atas.html'))
      // Perfis e permissões (só a descrição da matriz, para a página de ajuda).
      // Público (página de ajuda): só nome, descrição e permissões, sem quantas contas usam cada perfil.
      ..get('/api/public/perfis', (Request _) => _json({
            'perfis': [for (final p in _perfis) p.toJson()],
            'permissoes': _catalogoPermissoes(),
          }))
      ..get('/painel', (Request _) => _pagina('painel.html'))
      ..get('/mural', (Request req) => _chaveMuralOk(req) ? _pagina('mural.html') : _semChaveMural())
      ..get('/api/public/mural', (Request req) => _chaveMuralOk(req) ? _mural(req) : _semChaveMural())
      // Agente do PC da igreja (modo agente)
      ..get('/agente/ws', _agenteWs)
      ..get('/agente/cartazes', _agenteListarCartazes)
      ..get('/agente/cartazes/<nome>', _agenteBaixarCartaz)
      ..get('/agente/palavras-imagens', _agenteListarImagensPalavra)
      ..get('/agente/palavras-imagens/<nome>', _agenteBaixarImagemPalavra)
      ..get('/agente/backups', _agenteListarBackups)
      ..get('/agente/backups/<nome>', _agenteBaixarBackup)
      ..get('/qr-oracao.png', (Request _) => _arquivo(File(p.join(cartazes.pasta, arquivoQr))))
      ..get('/qr-mensagens.png', (Request _) => _arquivo(File(p.join(cartazes.pasta, arquivoQrMensagens))))
      // Mural da recepção: QR quadrado e simples. A arte do telão é larga e o mural a cortaria.
      ..get('/mural/qr-oracao.png', (Request _) => Response.ok(gerarPngQrQuadrado(urlOracao),
          headers: {'content-type': 'image/png', 'cache-control': 'no-cache'}))
      ..get('/mural/qr-mensagens.png', (Request _) => Response.ok(gerarPngQrQuadrado(_urlMensagens),
          headers: {'content-type': 'image/png', 'cache-control': 'no-cache'}))
      // O mesmo que vai ao telão (com a arte escolhida em Administração); sem o arquivo, o QR simples.
      ..get('/qr-devocional.png', (Request _) {
        final projetado = File(p.join(cartazes.pasta, arquivoQrDevocional));
        if (projetado.existsSync()) return _arquivo(projetado);
        return Response.ok(gerarPngQr('$_urlBase/devocional', rotulo: 'DEVOCIONAIS'),
            headers: {'content-type': 'image/png', 'cache-control': 'no-cache'});
      })
      ..get('/qr-agenda.png', (Request _) {
        final projetado = File(p.join(cartazes.pasta, arquivoQrAgenda));
        if (projetado.existsSync()) return _arquivo(projetado);
        return Response.ok(gerarPngQr('$_urlBase/agenda', rotulo: 'AGENDA DA IGREJA'),
            headers: {'content-type': 'image/png', 'cache-control': 'no-cache'});
      })
      ..get('/cartazes/<nome>', (Request _, String nome) => _arquivo(cartazes.arquivo(nome)))
      ..get('/galeria/<arquivo>', _fotoGaleria)
      ..get('/momentos/<id>/previa.jpg', _imagemPreviaMomento)
      ..get('/momentos/<arquivo>', _arquivoMomento)
      ..get('/fundo-tv/<arquivo>', _imagemFundoTv)
      ..post('/api/login', _login)
      ..post('/api/logout', _logout)
      ..get('/api/eu', _eu)
      ..mount('/api/patrimonio', _apiPatrimonio.handler)
      ..get('/ajuda/patrimonio', (Request _) => _pagina('ajuda-patrimonio.html'))
      ..get('/patrimonio/celular', (Request _) => _pagina('patrimonio-celular.html'))
      ..post('/api/eu/senha', _minhaSenha)
      ..get('/api/admin/usuarios', _listarUsuarios)
      ..post('/api/admin/usuarios', _criarUsuario)
      ..put('/api/admin/usuarios/<id>', _atualizarUsuario)
      ..post('/api/admin/usuarios/<id>/senha', _redefinirSenhaUsuario)
      ..delete('/api/admin/usuarios/<id>', _excluirUsuario)
      ..get('/api/admin/perfis', _listarPerfis)
      ..post('/api/admin/perfis', _criarPerfil)
      ..put('/api/admin/perfis/<id>', _atualizarPerfil)
      ..post('/api/admin/perfis/<id>/restaurar', _restaurarPerfil)
      ..delete('/api/admin/perfis/<id>', _excluirPerfil)
      ..get('/api/acessos-escala', _listarAcessosEscala)
      ..get('/api/acessos-escala/painel', _painelAcessosEscala)
      ..post('/api/acessos-escala', _criarAcessoEscala)
      ..post('/api/acessos-escala/vincular', _vincularAcessoEscala)
      ..post('/api/acessos-escala/<id>/senha', _senhaAcessoEscala)
      ..post('/api/public/pedidos', _novoPedido)
      ..post('/api/public/mensagens', _novaMensagem)
      ..get('/api/estado', _estado)
      // O QR como vai ao telão (com a arte), para a prévia do Modo Culto no tablet.
      ..get('/api/qr-projetado', _previaArteQr)
      ..get('/api/mensagens', _listarMensagens)
      ..put('/api/mensagens/<id>', _atualizarMensagem)
      ..post('/api/mensagens/<id>/avisar', _reenviarAviso)
      ..get('/api/conversa-pastor', (Request _) => _json(conversaPastor.estado()))
      ..post('/api/conversa-pastor', _enviarAoPastor)
      ..post('/api/conversa-pastor/recebidas', _recebidasPeloPastor)
      ..put('/api/conversa-pastor/frases', _frasesDoPastor)
      ..post('/api/conversa-pastor/<id>/vista', (Request _, String id) => _comPastor(() => conversaPastor.marcarVista(id)))
      // Recados
      ..get('/api/casais', _consultarCasais)
      ..post('/api/casais/parabens/previa', (Request req) => _operacaoCasais(() async =>
          ministerioCasais.previaParabens(await _corpo(req), conta: Auth.contaDa(req)!)))
      ..post('/api/casais/parabens/email', _enviarParabensCasais)
      // Textos padrão: o líder de Casais (gestão) edita na própria área; a Administração usa as mesmas rotas.
      ..get('/api/casais/modelos', (Request req) => _operacaoCasais(_modelosCasais))
      ..put('/api/casais/modelos', _salvarModelosCasais)
      ..get('/api/casais/contatos', (Request req) => _operacaoCasais(() =>
          ministerioCasais.listarContatos(mes: _numeroCasais(req, 'mes', _agora().month),
              ano: _numeroCasais(req, 'ano', _agora().year), conta: Auth.contaDa(req)!)))
      ..post('/api/casais/contatos', (Request req) => _operacaoCasais(() async =>
          ministerioCasais.registrarContato(await _corpo(req), conta: Auth.contaDa(req)!), status: 201))
      ..post('/api/casais/contatos/<id>/anular', (Request req, String id) => _operacaoCasais(() =>
          ministerioCasais.anularContato(id, conta: Auth.contaDa(req)!)))
      ..get('/api/encontros/pessoas', _pessoasEncontros)
      ..get('/api/encontros/responsaveis', (Request req) {
        if (!Auth.contaDa(req)!.pode(Permissao.encontros)) {
          return _erro(403, 'Somente quem gerencia encontros pode ver os responsáveis.');
        }
        return _json(_responsaveisEncontros());
      })
      // Antes de /api/encontros/<id>, que capturaria "tarefas" como id.
      ..get('/api/encontros/tarefas', (Request _) => _operacaoCasais(() => _tarefasEncontros()))
      ..get('/api/encontros', (Request _) => _operacaoCasais(() => encontros.listarEncontros()))
      ..post('/api/encontros', (Request req) => _operacaoCasais(() async =>
          encontros.criarEncontro(await _corpo(req), conta: Auth.contaDa(req)!), status: 201))
      ..get('/api/encontros/<id>', (Request _, String id) => _operacaoCasais(() =>
          encontros.encontro(id)))
      ..put('/api/encontros/<id>', (Request req, String id) => _operacaoCasais(() async =>
          encontros.editarEncontro(id, await _corpo(req), conta: Auth.contaDa(req)!)))
      ..delete('/api/encontros/<id>', (Request req, String id) => _operacaoCasais(() async {
            final atual = store.buscar('encontros', id);
            final removidos = await encontros.excluirEncontro(id, conta: Auth.contaDa(req)!);
            await _auditar(req, tipo: 'encontro', acao: 'encontro-excluido', alvo: '${atual?['titulo'] ?? id}',
                detalhe: '${removidos['inscricoes']} inscrição(ões) e ${removidos['tarefas']} tarefa(s) removidas');
            return {'ok': true, ...removidos};
          }))
      ..post('/api/encontros/<id>/cancelar', (Request req, String id) => _operacaoCasais(() =>
          encontros.cancelarEncontro(id, conta: Auth.contaDa(req)!)))
      ..get('/api/encontros/<id>/inscricoes', (Request _, String id) => _operacaoCasais(() =>
          encontros.listarInscricoes(id)))
      ..post('/api/encontros/<id>/inscricoes', (Request req, String id) => _operacaoCasais(() async =>
          encontros.inscrever(id, await _corpo(req), conta: Auth.contaDa(req)!), status: 201))
      ..post('/api/inscricoes/<id>/cancelar', (Request req, String id) => _operacaoCasais(() =>
          encontros.cancelarInscricao(id, conta: Auth.contaDa(req)!)))
      ..put('/api/encontros/<id>/link', (Request req, String id) => _operacaoCasais(() async =>
          inscricoesLink.configurar(id, await _corpo(req), conta: Auth.contaDa(req)!)))
      ..post('/api/inscricoes/<id>/promover', _promoverInscricao)
      ..put('/api/inscricoes/<id>/vincular', (Request req, String id) => _operacaoCasais(() async =>
          inscricoesLink.vincular(id, await _corpo(req), conta: Auth.contaDa(req)!)))
      ..put('/api/inscricoes/<id>/participantes/<participanteId>/presenca',
          (Request req, String id, String participanteId) => _operacaoCasais(() async =>
              encontros.registrarPresenca(id, participanteId, await _corpo(req), conta: Auth.contaDa(req)!)))
      ..get('/api/encontros/<id>/tarefas', (Request _, String id) => _operacaoCasais(() =>
          _tarefasEncontros(id)))
      ..post('/api/encontros/<id>/tarefas', (Request req, String id) => _operacaoCasais(() async =>
          encontros.criarTarefa(id, await _corpo(req), conta: Auth.contaDa(req)!), status: 201))
      ..put('/api/encontros/tarefas/<id>', (Request req, String id) => _operacaoCasais(() async =>
          encontros.editarTarefa(id, await _corpo(req), conta: Auth.contaDa(req)!)))
      // Materiais e roteiros dos encontros, de qualquer ministério (permissão "encontros").
      // As rotas de tipos vêm antes de /api/materiais/<id>, que capturaria "tipos" como id.
      ..get('/api/materiais/tipos', (Request _) => _operacaoCasais(() => materiais.listarTipos()))
      ..post('/api/materiais/tipos', (Request req) => _operacaoCasais(() async =>
          materiais.criarTipo(await _corpo(req), conta: Auth.contaDa(req)!), status: 201))
      ..put('/api/materiais/tipos/<id>', (Request req, String id) => _operacaoCasais(() async =>
          materiais.renomearTipo(id, await _corpo(req), conta: Auth.contaDa(req)!)))
      ..delete('/api/materiais/tipos/<id>', (Request req, String id) => _operacaoCasais(() async {
            await materiais.excluirTipo(id, conta: Auth.contaDa(req)!);
            return {'ok': true};
          }))
      ..get('/api/materiais', (Request req) => _operacaoCasais(() => materiais.listarMateriais(
          arquivados: {'1', 'true'}.contains(req.url.queryParameters['arquivados']),
          ministerioId: req.url.queryParameters['ministerio'])))
      ..post('/api/materiais', (Request req) => _operacaoCasais(() async =>
          materiais.criarMaterial(await _corpo(req), conta: Auth.contaDa(req)!), status: 201))
      ..get('/api/materiais/<id>', (Request _, String id) => _operacaoCasais(() =>
          materiais.material(id) ?? (throw const NaoEncontrado('Material não encontrado.'))))
      ..put('/api/materiais/<id>', (Request req, String id) => _operacaoCasais(() async =>
          materiais.editarMaterial(id, await _corpo(req), conta: Auth.contaDa(req)!)))
      ..put('/api/encontros/<id>/roteiro', (Request req, String id) => _operacaoCasais(() async =>
          materiais.associarAoEncontro(id, await _corpo(req), conta: Auth.contaDa(req)!)))
      ..get('/api/recados', _listarRecados)
      ..post('/api/recados', _criarRecado)
      ..put('/api/recados/ordem', _ordenarRecados)
      ..put('/api/recados/<id>', _atualizarRecado)
      ..delete('/api/recados/<id>', (Request _, String id) => _excluir('recados', id))
      // Motivos de oração
      ..get('/api/motivos', _listarMotivos)
      ..post('/api/motivos', _criarMotivo)
      ..put('/api/motivos/<id>', _atualizarMotivo)
      ..post('/api/motivos/<id>/aprovar', _aprovarMotivo)
      ..delete('/api/motivos/<id>', _excluirMotivo)
      // Membros / aniversariantes (exportar antes das rotas com <id>)
      ..get('/api/membros', (Request _) => _json([for (final m in _listaMembros()) _membroParaPainel(m.toJson())]))
      ..get('/api/membros/exportar', _exportarMembros)
      ..get('/api/membros/relatorio.pdf', _relatorioMembrosPdf)
      ..get('/api/membros/<id>/termo-lgpd.pdf', _termoMembroPdf)
      ..get('/api/membros/termo-lgpd', (Request _) => _json({'versao': _termo.versao, 'texto': _termo.texto, 'igreja': _termo.igreja}))
      ..post('/api/membros', _criarMembro)
      ..post('/api/membros/importar', _importarMembros)
      // Gestão da Casa (painel, sem rotas públicas ou integração com o tablet).
      ..get('/api/casa', (Request _) => _json(casa.listar()))
      ..get('/api/casa/bens', (Request req) => _operacaoCasa(() async =>
        casaPatrimonio.bens(Auth.contaDa(req)!)))
      ..get('/api/casa/responsaveis', (Request _) => _json([
        Conta.principal.nome,
        for (final u in auth.usuarios?.lista ?? const []) if (u.ativo && u.perfil.pode(Permissao.gestaoCasa)) u.nome,
      ]))
      ..post('/api/casa/tarefas', _criarTarefaCasa)
      ..put('/api/casa/tarefas/<id>', _editarTarefaCasa)
      ..post('/api/casa/tarefas/<id>/concluir', _concluirTarefaCasa)
      ..post('/api/casa/tarefas/<id>/anexos', _enviarAnexoCasa)
      ..delete('/api/casa/tarefas/<id>/anexos/<nome>', _excluirAnexoCasa)
      ..get('/api/casa/anexos/<nome>', _verAnexoCasa)
      ..post('/api/casa/rotinas', _criarRotinaCasa)
      ..put('/api/casa/rotinas/<id>', _editarRotinaCasa)
      // Bazar: ler pede "bazar"; qualquer alteração pede "bazarGerenciar" (ver permissaoDaRota).
      ..get('/api/bazar', (Request _) => _json(bazar.listar()))
      ..get('/api/bazar/resumo', (Request req) => _json(bazar.resumo(
          comValores: (Auth.contaDa(req)?.pode(Permissao.bazarCaixa) ?? false) ||
              (Auth.contaDa(req)?.pode(Permissao.bazarRelatorios) ?? false))))
      ..get('/api/bazar/pdv', (Request req) => _json(bazar.pdv(caixaId: req.url.queryParameters['caixa'])))
      ..get('/api/bazar/pix', _pixBazar)
      ..get('/api/bazar/pessoas', _pessoasBazar)
      ..get('/api/bazar/fotos/<nome>', (Request _, String nome) async {
        final f = fotosBazar.arquivo(nome);
        if (f == null || !await f.exists()) return _erro(410, 'Foto não encontrada.');
        return Response.ok(f.openRead(), headers: {'content-type': 'image/jpeg', 'cache-control': 'private, max-age=3600'});
      })
      ..post('/api/bazar/itens/<id>/foto', _enviarFotoBazar)
      ..delete('/api/bazar/itens/<id>/foto', (Request _, String id) => _operacaoCasais(() async {
            final anterior = await bazar.definirFoto(id, null);
            if (anterior != null) await fotosBazar.excluir(anterior);
            return {'ok': true};
          }))
      ..put('/api/bazar/edicoes/<id>/turnos', (Request req, String id) => _operacaoCasais(() async =>
          bazar.salvarTurnos(id, await _corpo(req), por: _autorCasa(req))))
      ..get('/api/bazar/relatorio', (Request req) => _operacaoCasais(() => bazar.relatorio(_edicaoRelatorio(req))))
      ..get('/api/bazar/relatorio.csv', (Request req) {
        try {
          return Response.ok(bazar.relatorioCsv(_edicaoRelatorio(req)), headers: {
            'content-type': 'text/csv; charset=utf-8',
            'content-disposition': 'attachment; filename="bazar-vendas.csv"',
            'cache-control': 'private, no-store',
          });
        } on FormatException catch (e) {
          return _erro(409, e.message);
        }
      })
      ..get('/api/bazar/relatorio.pdf', _pdfRelatorioBazar)
      ..get('/api/bazar/relatorio/prestacao', (Request req) => _operacaoCasais(() => bazar.prestacaoContas(_edicaoRelatorio(req))))
      ..get('/api/bazar/relatorio/prestacao.pdf', _pdfPrestacaoBazar)
      ..get('/api/bazar/fundo', (Request _) => _json(bazar.fundo()))
      ..post('/api/bazar/fundo', (Request req) => _operacaoCasais(() async =>
          bazar.lancarFundo(await _corpo(req), por: _autorCasa(req)), status: 201))
      ..post('/api/bazar/fundo/<id>/anular', (Request req, String id) => _operacaoCasais(() async =>
          bazar.anularLancamentoFundo(id, await _corpo(req), por: _autorCasa(req))))
      ..post('/api/bazar/caixas/<id>/vales', (Request req, String id) => _operacaoCasais(() async =>
          bazar.registrarVale(id, await _corpo(req), por: _autorCasa(req)), status: 201))
      ..post('/api/bazar/caixas/<id>/vales/<vale>/anular', (Request req, String id, String vale) => _operacaoCasais(() async =>
          bazar.anularVale(id, vale, await _corpo(req), por: _autorCasa(req))))
      ..post('/api/bazar/caixas/<id>/vales/<vale>/comprovante', _enviarComprovanteVale)
      ..post('/api/bazar/edicoes/<id>/promocoes', (Request req, String id) => _operacaoCasais(() async =>
          bazar.criarPromocao(id, await _corpo(req), por: _autorCasa(req)), status: 201))
      ..delete('/api/bazar/edicoes/<id>/promocoes/<promocao>', (Request _, String id, String promocao) => _operacaoCasais(() async {
            await bazar.excluirPromocao(id, promocao);
            return {'ok': true};
          }))
      ..get('/api/bazar/pix.png', _pngPixBazar)
      ..post('/api/bazar/caixas', (Request req) => _operacaoCasais(() async =>
          bazar.abrirCaixa(await _corpo(req), por: _autorCasa(req)), status: 201))
      ..get('/api/bazar/caixas/<id>', (Request _, String id) => _operacaoCasais(() {
            final c = bazar.caixa(id);
            return {...c, 'resumo': bazar.resumoCaixa(c), 'vendas': bazar.vendasDoCaixa(id), 'lancamentos': bazar.lancamentos(id)};
          }))
      ..post('/api/bazar/caixas/<id>/lancamentos', (Request req, String id) => _operacaoCasais(() async =>
          bazar.lancarTotais(id, await _corpo(req), por: _autorCasa(req)), status: 201))
      ..post('/api/bazar/caixas/<id>/lancamentos/<lancamento>/anular', (Request req, String id, String lancamento) => _operacaoCasais(() async {
            final r = await bazar.anularLancamento(id, lancamento, await _corpo(req), por: _autorCasa(req));
            final edicao = store.buscar('bazarEdicoes', '${bazar.caixa(id)['edicaoId']}');
            await _auditar(req, tipo: 'bazar', acao: 'lancamento-anulado', alvo: '${edicao?['nome'] ?? 'Edição do Bazar'}',
                detalhe: 'Totais de ${Bazar.dataBr('${r['dia']}')}, ${Bazar.reais(r['totalCentavos'] as int)} '
                    'lançados por ${r['por']}. Motivo: ${r['motivoAnulacao']}');
            return r;
          }))
      ..post('/api/bazar/edicoes/<id>/completa', (Request req, String id) => _operacaoCasais(() async {
            final r = await bazar.promoverParaCompleta(id, por: _autorCasa(req));
            await _auditar(req, tipo: 'bazar', acao: 'edicao-completa', alvo: '${r['nome']}',
                detalhe: 'Edição simplificada passou para completa (não volta)');
            return r;
          }))
      ..post('/api/bazar/caixas/<id>/movimentos', (Request req, String id) => _operacaoCasais(() async =>
          bazar.movimentarCaixa(id, await _corpo(req), por: _autorCasa(req))))
      ..post('/api/bazar/caixas/<id>/fechar', (Request req, String id) => _operacaoCasais(() async {
            final r = await bazar.fecharCaixa(id, await _corpo(req), por: _autorCasa(req));
            final f = (r['fechamento'] as Map?) ?? const {};
            final dif = (f['diferencaCentavos'] as int?) ?? 0;
            await _auditar(req, tipo: 'bazar', acao: 'caixa-fechado', alvo: _alvoCaixaBazar(r),
                detalhe: 'Esperado ${Bazar.reais((f['esperadoCentavos'] as int?) ?? 0)}, contado ${Bazar.reais((f['contadoCentavos'] as int?) ?? 0)}; '
                    '${dif == 0 ? 'sem diferença' : dif > 0 ? 'sobra de ${Bazar.reais(dif)}' : 'falta de ${Bazar.reais(-dif)}'}');
            return r;
          }))
      ..post('/api/bazar/vendas', (Request req) => _operacaoCasais(() async =>
          bazar.vender(await _corpo(req), por: _autorCasa(req)), status: 201))
      ..post('/api/bazar/vendas/<id>/cancelar', (Request req, String id) => _operacaoCasais(() async {
            final r = await bazar.cancelarVenda(id, await _corpo(req), por: _autorCasa(req));
            await _auditar(req, tipo: 'bazar', acao: 'venda-cancelada', alvo: _alvoCaixaBazar(bazar.caixa('${r['caixaId']}')),
                detalhe: 'Venda de ${Bazar.reais((r['totalCentavos'] as int?) ?? 0)}${r['vendedor'] == null ? '' : ' de ${r['vendedor']}'}. '
                    'Motivo: ${r['motivoCancelamento']}');
            return r;
          }))
      ..post('/api/bazar/edicoes', (Request req) => _operacaoCasais(() async =>
          bazar.criarEdicao(await _corpo(req), por: _autorCasa(req)), status: 201))
      ..put('/api/bazar/edicoes/<id>', (Request req, String id) => _operacaoCasais(() async =>
          bazar.editarEdicao(id, await _corpo(req), por: _autorCasa(req))))
      // Só a Administração exclui uma edição (com caixas, vendas e vales); fica na auditoria.
      ..post('/api/bazar/edicoes/<id>/excluir', (Request req, String id) => _operacaoCasais(() async {
            if (!(Auth.contaDa(req)?.pode(Permissao.admin) ?? false)) {
              throw StateError('Sem permissão: só a Administração exclui edições do Bazar.');
            }
            final r = await bazar.excluirEdicao(id, confirmacao: (await _corpo(req))['confirmacao']);
            for (final nome in (r['comprovantes'] as List).cast<String>()) {
              await fotosBazar.excluir(nome);
            }
            await _auditar(req, tipo: 'bazar', acao: 'edicao-excluida', alvo: '${r['nome']}',
                detalhe: '${r['caixas']} caixa(s), ${r['vendas']} venda(s), ${r['vales']} vale(s); '
                    '${r['pecasDevolvidas']} peça(s) de volta ao estoque');
            return {'ok': true, ...r..remove('comprovantes')};
          }))
      ..post('/api/bazar/doacoes', (Request req) => _operacaoCasais(() async =>
          bazar.criarDoacao(await _corpo(req), por: _autorCasa(req)), status: 201))
      ..put('/api/bazar/doacoes/<id>', (Request req, String id) => _operacaoCasais(() async =>
          bazar.editarDoacao(id, await _corpo(req), por: _autorCasa(req))))
      ..delete('/api/bazar/doacoes/<id>', (Request _, String id) => _operacaoCasais(() async {
            await bazar.excluirDoacao(id);
            return {'ok': true};
          }))
      // Etiquetas antes de /itens/<id>.
      ..get('/api/bazar/etiquetas.pdf', _etiquetasBazar)
      ..post('/api/bazar/etiquetas/impressas', (Request req) => _operacaoCasais(() async =>
          {'marcadas': await bazar.marcarEtiquetasImpressas((await _corpo(req))['ids'])}))
      ..post('/api/bazar/itens', (Request req) => _operacaoCasais(() async =>
          bazar.criarItem(await _corpo(req), por: _autorCasa(req)), status: 201))
      ..put('/api/bazar/itens/<id>', (Request req, String id) => _operacaoCasais(() async =>
          bazar.editarItem(id, await _corpo(req), por: _autorCasa(req))))
      ..delete('/api/bazar/itens/<id>', (Request _, String id) => _operacaoCasais(() async {
            await bazar.excluirItem(id);
            return {'ok': true};
          }))
      ..post('/api/bazar/itens/<id>/entrada', (Request req, String id) => _operacaoCasais(() async =>
          bazar.entrada(id, await _corpo(req), por: _autorCasa(req))))
      ..post('/api/bazar/itens/<id>/baixa', (Request req, String id) => _operacaoCasais(() async =>
          bazar.baixa(id, await _corpo(req), por: _autorCasa(req))))
      ..post('/api/bazar/itens/<id>/ajuste', (Request req, String id) => _operacaoCasais(() async =>
          bazar.ajustar(id, await _corpo(req), por: _autorCasa(req))))
      // Atas de reunião (painel). As sigilosas só aparecem para quem tem atasSigilosas.
      ..get('/api/atas', (Request req) => _json(atas.listar(acesso: _acessoAtas(req))))
      ..get('/api/atas/encaminhamentos', (Request req) => _json(atas.pendentes(acesso: _acessoAtas(req))))
      ..get('/api/atas/pessoas', _pessoasAtas)
      // Quem participa do conselho, da diretoria, da assembleia ou do ministério: a lista de presença
      // da ata. Só para quem pode registrar atas dele (410: o Cascade engole a mensagem do 404).
      ..get('/api/atas/participantes/<id>', (Request req, String id) =>
          id.isEmpty || atas.ministerios.buscar(id) == null || !_acessoAtas(req).podeMinisterio(id)
              ? _erro(410, 'Ministério não encontrado.')
              : _json(atas.ministerios.pessoas(id)))
      ..get('/api/atas/anexos/<nome>', _verAnexoAta)
      ..post('/api/atas', _criarAta)
      // Ministérios: a lista (nomes) para quem escolhe um; quem participa e as alterações só com
      // "Cadastro de ministérios".
      ..get('/api/ministerios', _listarMinisterios)
      ..post('/api/ministerios', (Request req) async => _operacaoAta(() async {
            final m = await atas.ministerios.criar(await _corpo(req));
            return {...m, 'pessoas': 0};
          }, status: 201))
      ..put('/api/ministerios/<id>', (Request req, String id) async =>
          _operacaoAta(() async => atas.ministerios.editar(id, await _corpo(req))))
      ..delete('/api/ministerios/<id>', (Request req, String id) async => _operacaoAta(() async {
            await atas.ministerios.excluir(id);
            return {'ok': true};
          }))
      // Só id e nome de cada pessoa, para escolher quem entra (sem o resto do cadastro de membros).
      ..get('/api/ministerios/membros', (Request _) => _json([
            for (final m in store.listar('membros')) {'id': m['id'], 'nome': m['nome'], 'status': m['status']},
          ]..sort((a, b) => Ministerios.chave('${a['nome']}').compareTo(Ministerios.chave('${b['nome']}')))))
      ..get('/api/ministerios/<id>/pessoas', (Request _, String id) => atas.ministerios.buscar(id) == null
          ? _erro(404, 'Ministério não encontrado.')
          : _json(atas.ministerios.pessoas(id)))
      ..post('/api/ministerios/<id>/pessoas', (Request req, String id) async => _vincularMinisterio(req, id, entrar: true))
      ..post('/api/ministerios/<id>/pessoas/remover', (Request req, String id) async =>
          _vincularMinisterio(req, id, entrar: false))
      ..get('/api/atas/<id>', _verAta)
      ..put('/api/atas/<id>', _editarAta)
      ..delete('/api/atas/<id>', _excluirAta)
      ..post('/api/atas/<id>/finalizar', (Request req, String id) =>
          _operacaoAta(() => atas.finalizar(id, por: _autorCasa(req), acesso: _acessoAtas(req))))
      ..post('/api/atas/<id>/reabrir', (Request req, String id) =>
          _operacaoAta(() => atas.reabrir(id, por: _autorCasa(req), acesso: _acessoAtas(req))))
      ..post('/api/atas/<id>/aprovar', (Request req, String id) async => _operacaoAta(() async =>
          atas.aprovar(id, await _corpo(req), por: _autorCasa(req), acesso: _acessoAtas(req))))
      ..post('/api/atas/<id>/retificar', (Request req, String id) async => _operacaoAta(() async =>
          atas.retificar(id, await _corpo(req), por: _autorCasa(req), acesso: _acessoAtas(req))))
      ..put('/api/atas/<id>/encaminhamentos/<eid>', (Request req, String id, String eid) async => _operacaoAta(() async =>
          atas.marcarEncaminhamento(id, eid, await _corpo(req), por: _autorCasa(req), acesso: _acessoAtas(req))))
      ..get('/api/atas/<id>/pdf', _pdfAta)
      ..post('/api/atas/<id>/email', _emailAta)
      ..post('/api/atas/<id>/anexos', _enviarAnexoAta)
      ..delete('/api/atas/<id>/anexos/<nome>', _excluirAnexoAta)
      ..get('/api/solicitacoes-membros', _listarSolicitacoesMembros)
      ..get('/api/solicitacoes-membros/<id>/foto', _fotoSolicitacaoMembro)
      ..post('/api/solicitacoes-membros/<id>/aprovar', _aprovarSolicitacaoMembro)
      ..post('/api/solicitacoes-membros/<id>/rejeitar', _rejeitarSolicitacaoMembro)
      ..delete('/api/solicitacoes-membros/<id>', _excluirSolicitacaoMembro)
      ..put('/api/membros/<id>', _atualizarMembro)
      ..delete('/api/membros/<id>', _excluirMembro)
      ..post('/api/membros/<id>/foto', _enviarFotoMembro)
      ..delete('/api/membros/<id>/foto', _removerFotoMembro)
      ..get('/api/membros/<id>/foto', (Request _, String id) => _fotoMembro(id, miniatura: false))
      ..get('/api/membros/<id>/foto-miniatura', (Request _, String id) => _fotoMembro(id, miniatura: true))
      ..post('/api/membros/<id>/lgpd/link', _linkLgpd)
      ..post('/api/membros/<id>/lgpd/termo', _anexarTermo)
      ..get('/api/membros/<id>/lgpd/termo', _verTermoAssinado)
      ..post('/api/membros/<id>/lgpd/revogar', _revogarLgpd)
      // Certificado de batismo: configuração, imagens salvas (assinatura/carimbo) e o PDF
      ..get('/api/certificado/config', _configCertificado)
      ..put('/api/certificado/config', _salvarConfigCertificado)
      ..get('/api/certificado/assinatura', (Request _) => _imagemCertificado('assinatura'))
      ..post('/api/certificado/assinatura', (Request req) => _enviarImagemCertificado(req, 'assinatura'))
      ..delete('/api/certificado/assinatura', (Request req) => _removerImagemCertificado(req, 'assinatura'))
      ..get('/api/certificado/carimbo', (Request _) => _imagemCertificado('carimbo'))
      ..post('/api/certificado/carimbo', (Request req) => _enviarImagemCertificado(req, 'carimbo'))
      ..delete('/api/certificado/carimbo', (Request req) => _removerImagemCertificado(req, 'carimbo'))
      ..get('/api/membros/<id>/certificado-batismo', _certificadoBatismo)
      // Visitas (QR, obreiro da recepção, painel) e boas-vindas no culto
      ..get('/api/visitas', _listarVisitas)
      ..post('/api/visitas', _criarVisita)
      ..post('/api/visitas/<id>/mencionada', _visitaMencionada)
      ..put('/api/visitas/<id>/contato', _contatoVisita)
      ..post('/api/projetar/boas-vindas', _projetarBoasVindas)
      // Palavras (sermões) dos pregadores (rotas fixas antes das com <id>)
      ..get('/api/palavras', _listarPalavras)
      ..get('/api/palavras/hoje', _palavraDeHoje)
      ..get('/api/palavras/prontas', _palavrasProntas)
      ..post('/api/palavras/escolha-dia', _escolherPalavraDoDia)
      ..post('/api/palavras/analisar', _analisarPalavra)
      ..post('/api/palavras/resumo', _resumoWhatsappPalavra)
      ..post('/api/palavras/importar', _importarPalavra)
      ..post('/api/palavras/google', _importarGoogleDocs)
      ..post('/api/palavras', _criarPalavra)
      ..post('/api/palavras/<id>/imagens', _enviarImagemPalavra)
      ..put('/api/palavras/<id>/imagens/<img>', _editarImagemPalavra)
      ..delete('/api/palavras/<id>/imagens/<img>', _excluirImagemPalavra)
      ..get('/api/palavras/<id>/imagens/<arquivo>', _arquivoImagemPalavra)
      ..get('/api/palavras/<id>', _buscarPalavra)
      ..put('/api/palavras/<id>', _editarPalavra)
      ..delete('/api/palavras/<id>', _excluirPalavra)
      // Escalas dos pastores e do louvor (rotas fixas antes das com <id>)
      ..get('/api/repertorio', _listarRepertorio)
      ..get('/api/repertorio/uso', _listarUsoRepertorio)
      ..get('/api/repertorio/artistas', _listarArtistasRepertorio)
      ..post('/api/repertorio/artistas', _criarArtistaRepertorio)
      ..put('/api/repertorio/artistas/<id>', _editarArtistaRepertorio)
      ..delete('/api/repertorio/artistas/<id>', _excluirArtistaRepertorio)
      ..get('/api/repertorio/youtube', _infoYoutubeRepertorio)
      ..get('/api/repertorio/tons', _tonsDoMinistroRepertorio)
      ..get('/api/repertorio/<id>/historico', _historicoTonsRepertorio)
      ..post('/api/repertorio/importar/previa', _previaRepertorio)
      ..post('/api/repertorio/importar', _importarRepertorio)
      ..post('/api/repertorio', _criarMusicaRepertorio)
      ..put('/api/repertorio/<id>', _editarMusicaRepertorio)
      ..delete('/api/repertorio/<id>', _excluirMusicaRepertorio)
      // Modelos de roteiro do Modo Culto
      ..get('/api/roteiros', _listarRoteiros)
      ..post('/api/roteiros', _criarRoteiro)
      ..put('/api/roteiros/<id>', _editarRoteiro)
      ..delete('/api/roteiros/<id>', _excluirRoteiro)
      ..get('/api/escalas', _listarEscalas)
      ..get('/api/escalas/hoje', _escalaDeHoje)
      ..get('/api/escalas/pdf', _escalaPdf)
      ..post('/api/escalas', _criarCulto)
      ..post('/api/escalas/gerar', _gerarCultos)
      ..post('/api/escalas/semana', _situacaoSemana)
       ..post('/api/escalas/repetir', _repetirEscala)
       ..get('/api/escalas/indisponibilidades', _listarTodasIndisponibilidades)
       ..post('/api/escalas/indisponibilidades', _criarIndisponibilidade)
      ..delete('/api/escalas/indisponibilidades/<id>', _excluirIndisponibilidade)
      ..put('/api/escalas/<id>', _atualizarCulto)
      ..delete('/api/escalas/<id>', _excluirCulto)
      ..get('/api/minha-escala', _minhaEscala)
      ..get('/api/minha-escala/sugestoes', _minhasSugestoesLouvor)
      ..get('/api/minha-escala/sugestoes/youtube', _infoYoutubeSugestao)
      ..post('/api/minha-escala/sugestoes', _sugerirLouvor)
      ..get('/api/minha-escala/repertorio/<id>/historico', _historicoTonsMinistro)
      ..post('/api/convidados', _criarConvidado)
      ..post('/api/convidados/<id>/link', _linkConvidado)
      ..put('/api/minha-escala/cultos/<id>/musicas', _musicasDoMinistro)
      ..post('/api/minha-escala/indisponivel', _minhaIndisponibilidade)
      ..post('/api/minha-escala/indisponivel/remover', _removerMinhaIndisponibilidade)
      // Cartazes
      ..get('/api/cartazes', _listarCartazes)
      ..post('/api/cartazes', _enviarCartaz)
      ..delete('/api/cartazes/<nome>', _excluirCartaz)
      // Galeria do site (carrossel da página inicial)
      ..get('/api/galeria', (Request _) => _json([for (final f in _fotos()) _fotoJson(f)]))
      ..post('/api/galeria', _enviarFoto)
      ..put('/api/galeria/ordem', _ordenarGaleria)
      ..put('/api/galeria/<id>', _atualizarFoto)
      ..delete('/api/galeria/<id>', _excluirFoto)
      // Momentos (fotos e vídeos dos eventos, estilo stories na página inicial)
      ..get('/api/momentos', (Request _) => _json(_listaMomentos()))
      ..post('/api/momentos', _criarMomento)
      ..put('/api/momentos/<id>/ordem', _ordenarMidias)
      ..post('/api/momentos/<id>/midias', _enviarMidia)
      ..put('/api/momentos/<id>/midias/<mid>/capa', _capaMidia)
      ..put('/api/momentos/<id>/midias/<mid>', _atualizarMidia)
      ..delete('/api/momentos/<id>/midias/<mid>', _excluirMidia)
      ..put('/api/momentos/<id>', _atualizarMomento)
      ..delete('/api/momentos/<id>', _excluirMomento)
      // Holyrics e manutenção
       ..post('/api/holyrics/<acao>', _holyrics)
      // Tablet falando direto com o agente na rede da igreja (pareamento feito com internet)
      ..post('/api/agente-local/parear', _parearTablet)
      ..delete('/api/agente-local/<id>', _desparearTablet)
      ..get('/api/admin/tablets-locais', _listarTabletsLocais)
      ..delete('/api/admin/tablets-locais/<id>', _removerTabletLocal)
       ..get('/api/temas', _adminTemas)
       ..get('/api/admin/temas', _adminTemas)
      ..post('/api/projetar/oracoes-respondidas', _projetarRespondidas)
      ..get('/api/historico', _historico)
      ..get('/api/auditoria', _listarAuditoria)
      ..get('/api/resumo-semanal', _resumoSemanal)
      ..post('/api/backup', _backupAgora)
      ..put('/api/backup/senha', _definirSenhaBackup)
      ..delete('/api/backup/senha', _removerSenhaBackup)
      ..get('/api/backups', _listarBackups)
      ..get('/api/backups/agora/download', _baixarBackupAgora)
      ..get('/api/backups/<nome>/download', _baixarBackup)
      ..delete('/api/backups/<nome>', _excluirBackup)
      ..post('/api/backups/restaurar', _restaurarDeArquivo)
      ..post('/api/backups/<nome>/restaurar', _restaurarDaLista)
      // Administração
      ..get('/admin', (Request _) => _pagina('admin.html'))
      ..get('/acessos', (Request _) => _pagina('acessos.html'))
      ..get('/api/public/site', _site)
      ..get('/api/admin/configuracoes', _adminConfiguracoes)
      ..put('/api/admin/configuracoes', _adminSalvar)
      ..post('/api/admin/fundo-tv', _enviarFundoTv)
      ..delete('/api/admin/fundo-tv', _removerFundoTv)
      ..post('/api/admin/arte-qr', _enviarArteQr)
      ..delete('/api/admin/arte-qr', _removerArteQr)
      ..get('/api/admin/arte-qr/fundo', _fundoArteQr)
      ..get('/api/admin/arte-qr/previa', _previaArteQr)
      ..post('/api/admin/arte-qr/foto', _enviarFotoArteQr)
      ..delete('/api/admin/arte-qr/foto', _removerFotoArteQr)
      ..get('/api/admin/arte-qr/foto', _fotoArteQr)
      ..post('/api/admin/chave', _adminNovaChave)
      ..post('/api/admin/senha', _adminSenha)
      ..post('/api/admin/sessoes/encerrar', _adminEncerrarSessoes)
      ..post('/api/admin/testar-holyrics', _adminTestarHolyrics)
      ..post('/api/admin/testar-email', _adminTestarEmail)
      ..post('/api/admin/testar-email-cadastro', _adminTestarEmailCadastro)
      ..get('/api/agenda', _agenda)
      ..post('/api/agenda/eventos', _criarEvento)
      ..put('/api/agenda/eventos/<id>', _atualizarEvento)
      ..delete('/api/agenda/eventos/<id>', _excluirEvento)
      ..post('/api/admin/agenda/atualizar', _adminAgendaAtualizar)
      ..post('/api/admin/agenda/testar', _adminAgendaTestar)
      ..post('/api/admin/agenda/conta-servico', _adminContaServico)
      ..post('/api/admin/agenda/conta-servico/testar', _adminTestarContaServico)
      ..delete('/api/admin/agenda/conta-servico', _adminRemoverContaServico)
      ..get('/ws', _ws);

    final estaticos = createStaticHandler(pastaWeb);
    final cascata = Cascade().add(devocionais.router.call).add(r.call).add(estaticos).handler;
    return const Pipeline()
        .addMiddleware(_cabecalhosSeguranca)
        .addMiddleware(_tratarErros)
        .addMiddleware(auth.middleware(_rotaPublica))
        .addMiddleware(_verificarPermissao)
        .addHandler(cascata);
  }

  /// Confere a permissão do perfil para a rota (tabela em permissoes.dart; rota nova sem regra = só admin).
  static Middleware get _verificarPermissao => (inner) => (req) {
        final conta = Auth.contaDa(req);
        if (conta == null) return inner(req); // rota pública
        final precisa = permissaoDaRota(req.method, req.url.path);
        // Senha temporária: só entra para criar a própria senha (o painel e o app mostram a tela).
        if (conta.trocarSenha && precisa != Permissao.sessao) {
          return Response(403,
              body: jsonEncode({'erro': 'Crie a sua senha para continuar.', 'codigo': 'trocar-senha'}), headers: jsonHeaders);
        }
        if (conta.pode(precisa)) return inner(req);
        return _erro(403, 'Seu perfil (${conta.perfil.nome}) não permite: ${precisa.descricao}.');
      };

  String _ip(Request req) => ipDe(req, confiarProxy: confiarProxy);

  bool _chaveMuralOk(Request req) =>
      chaveMural.isEmpty || iguaisSeguro(req.url.queryParameters['chave'] ?? '', chaveMural);

  static Response _semChaveMural() =>
      Response.forbidden('Mural protegido: use o link com a chave (aba Status do painel).',
          headers: {'content-type': 'text/plain; charset=utf-8'});

  static Middleware get _cabecalhosSeguranca => (inner) => (req) async {
        final r = await inner(req);
        return r.change(headers: {
          'x-content-type-options': 'nosniff',
          'referrer-policy': 'same-origin',
          'content-security-policy': "frame-ancestors 'none'",
        });
      };

  static bool _rotaPublica(Request req) {
    final caminho = req.url.path;
    if (caminho == 'ws') return false;
    if (!caminho.startsWith('api/')) return true;
    return caminho == 'api/login' || caminho.startsWith('api/public/');
  }

  // ---------- Autenticação ----------

  static int _numeroCasais(Request req, String campo, int padrao) {
    final texto = req.url.queryParameters[campo];
    if (texto == null) return padrao;
    final n = int.tryParse(texto);
    if (n == null) throw const FormatException('Mês ou ano inválido.');
    return n;
  }

  Future<Response> _operacaoCasais(FutureOr<Object?> Function() executar, {int status = 200}) async {
    try {
      return _json(await executar(), status: status);
    } on NaoEncontrado catch (e) {
      return _erro(404, e.message);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on ArgumentError {
      return _erro(404, 'Registro não encontrado.');
    } on StateError catch (e) {
      if (e.message.startsWith('Sem permissão')) return _erro(403, 'Sem permissão para esta operação.');
      if (e.message.contains('não encontrado') || e.message.contains('não encontrada')) return _erro(404, e.message);
      return _erro(409, e.message);
    }
  }

  List<Map<String, String>> _responsaveisEncontros() => [
    {'id': Conta.principal.id, 'nome': Conta.principal.nome},
    for (final u in _usuarios?.lista ?? <Usuario>[])
      if (u.ativo && u.perfil.pode(Permissao.encontros)) {'id': u.id, 'nome': u.nome},
  ];

  /// Tarefas de um encontro, ou as pendentes de todos (sem [encontroId]), com o nome do responsável.
  List<Map<String, dynamic>> _tarefasEncontros([String? encontroId]) {
    final nomes = {for (final u in _responsaveisEncontros()) u['id']: u['nome']};
    final lista = encontroId == null ? encontros.listarTarefasPendentes() : encontros.listarTarefas(encontroId);
    return [for (final tarefa in lista)
      {...tarefa, if (nomes[tarefa['responsavelUsuarioId']] != null) 'responsavelNome': nomes[tarefa['responsavelUsuarioId']]}];
  }

  Response _pessoasEncontros(Request req) {
    final busca = semAcento((req.url.queryParameters['busca'] ?? '').trim().toLowerCase())!;
    if (busca.length < 2 || busca.length > 100) return _erro(400, 'Digite de 2 a 100 caracteres para buscar.');
    final palavras = busca.split(RegExp(r'\s+'));
    return _json([
      for (final m in _membros().where((m) => m.ativo &&
          palavras.every((p) => semAcento(m.nome.toLowerCase())!.contains(p))).take(30))
        {'id': m.id, 'nome': m.nome, 'status': m.status.name,
          if (m.conjugeId != null) 'conjugeId': m.conjugeId,
          if (m.paisIds.isNotEmpty) 'paisIds': m.paisIds},
    ]);
  }

  // ---------- Inscrição em encontro pelo link público ----------

  /// Envia o e-mail da inscrição sem atrasar nem derrubar quem se inscreveu: sem SMTP ou com
  /// falha, a inscrição continua valendo (a pessoa viu a confirmação na tela).
  Future<bool> _emailInscricao(Map<String, dynamic> inscricao, Map<String, dynamic> encontro,
      {required String situacao, String? token}) async {
    final email = inscricao['email'];
    if (email is! String || email.isEmpty) return false;
    final envio = montarEmailInscricao(
      destinatario: email,
      nome: inscricao['responsavelNome'] as String? ?? '',
      encontro: encontro,
      pessoas: (inscricao['participantes'] as List).length,
      situacao: situacao,
      igreja: nomeIgreja,
      linkCancelar: token == null ? null : '$_urlBase/inscricao/cancelar?token=$token',
    );
    try {
      if (enviarInscricao != null) {
        await enviarInscricao!(envio);
      } else {
        final configuracao = cfg;
        if (configuracao == null || !configuracao.smtpConfigurado) return false;
        await enviarEmailInscricao(configuracao, envio, arquivoLogo: p.join(pastaWeb, 'logo.png'));
      }
      return true;
    } catch (e) {
      stderr.writeln('E-mail da inscrição não enviado: $e');
      return false;
    }
  }

  /// POST /api/public/inscricao/<codigo> — a pessoa se inscreve pela página pública.
  Future<Response> _inscreverPeloLink(Request req, String codigo) async {
    final bytes = await _lerBytes(req, 20 * 1024);
    if (bytes == null) return _erro(413, 'Inscrição muito grande.');
    final Map<String, dynamic> corpo;
    try {
      corpo = Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
    } catch (_) {
      return _erro(400, 'Dados inválidos.');
    }
    // Campo invisível: robôs preenchem, pessoas não. Finge sucesso sem gravar.
    if ((corpo['website'] as String? ?? '').isNotEmpty) return _json({'estado': 'confirmada'}, status: 201);
    if (!_limiteInscricoes.permitir(_ip(req))) return _erro(429, 'Aguarde alguns minutos antes de enviar novamente.');
    return _operacaoCasais(() async {
      final r = await inscricoesLink.inscrever(codigo, corpo);
      final enviado = await _emailInscricao(r.inscricao, r.encontro, situacao: r.inscricao['estado'] as String, token: r.token);
      return {
        'estado': r.inscricao['estado'],
        'pessoas': (r.inscricao['participantes'] as List).length,
        'emailEnviado': enviado,
      };
    }, status: 201);
  }

  /// POST /api/public/inscricoes/consultar|cancelar  {token} — link do e-mail.
  Future<Response> _tokenInscricao(Request req, {required bool cancelar}) async {
    if (!_limiteConsultaInscricao.permitir(_ip(req))) return _erro(429, 'Aguarde alguns minutos e tente de novo.');
    return _operacaoCasais(() async {
      final token = (await _corpo(req))['token'];
      return cancelar ? inscricoesLink.cancelar(token) : inscricoesLink.consultar(token);
    });
  }

  /// POST /api/inscricoes/<id>/promover — a equipe confirma alguém da lista de espera.
  Future<Response> _promoverInscricao(Request req, String id) => _operacaoCasais(() async {
        final doc = await inscricoesLink.promover(id, conta: Auth.contaDa(req)!);
        final encontro = store.buscar('encontros', doc['encontroId'] as String) ?? {};
        final enviado = await _emailInscricao(doc, encontro, situacao: 'promovida');
        return {...doc, 'emailEnviado': enviado};
      });

  /// GET /inscricao/<codigo>/qr.png — QR quadrado do link (painel, cartaz, WhatsApp);
  /// com `?telao=1`, a arte 16:9 para projetar. O link já é público.
  Response _qrInscricao(Request req, String codigo) {
    try {
      inscricoesLink.info(codigo);
    } on NaoEncontrado {
      return Response.notFound('Link de inscrição não encontrado.');
    }
    final url = '$_urlBase/inscricao/$codigo';
    final telao = req.url.queryParameters['telao'] == '1';
    return Response.ok(telao ? gerarPngQr(url, rotulo: 'INSCRICAO') : gerarPngQrQuadrado(url),
        headers: {'content-type': 'image/png', 'cache-control': 'no-cache'});
  }

  Future<Response> _enviarParabensCasais(Request req) async {
    if (enviarEmailCasal == null && cfg?.smtpConfigurado != true) {
      return _erro(409, 'Configure o SMTP na Administração antes de enviar parabéns.');
    }
    return _operacaoCasais(() async =>
        ministerioCasais.enviarParabens(await _corpo(req), conta: Auth.contaDa(req)!));
  }

  static const _chavesModelosCasais = {'whatsapp': 'modeloCasaisWhatsapp', 'email': 'modeloCasaisEmail'};

  /// Os dois textos padrão de Casais: o texto em uso, o original e quem editou por último.
  Map<String, dynamic> _modelosCasais() {
    final c = cfg;
    if (c == null) throw StateError('Configurações indisponíveis.');
    final valores = c.publicas();
    return {
      'campos': camposModeloCasais,
      'igreja': c.nomeIgreja,
      'modelos': {
        for (final MapEntry(key: tipo, value: chave) in _chavesModelosCasais.entries)
          tipo: {
            'texto': tipo == 'whatsapp' ? c.modeloCasaisWhatsapp : c.modeloCasaisEmail,
            'original': tipo == 'whatsapp' ? modeloCasaisWhatsappPadrao : modeloCasaisEmailPadrao,
            'personalizado': (valores[chave] as String? ?? '').isNotEmpty,
            'edicao': valores['${chave}Edicao'],
          },
      },
    };
  }

  /// PUT /api/casais/modelos — corpo `{"whatsapp": "..."}` e/ou `{"email": "..."}`; vazio volta ao original.
  Future<Response> _salvarModelosCasais(Request req) => _operacaoCasais(() async {
        final conta = Auth.contaDa(req)!;
        if (!conta.pode(Permissao.casaisGerenciar)) {
          throw StateError('Sem permissão para editar os textos de Casais e Família.');
        }
        final c = cfg;
        if (c == null) throw StateError('Configurações indisponíveis.');
        final corpo = await _corpo(req);
        if (corpo.isEmpty || corpo.keys.any((k) => !_chavesModelosCasais.containsKey(k))) {
          throw const FormatException('Informe o texto de "whatsapp" ou de "email".');
        }
        await c.atualizar({for (final e in corpo.entries) _chavesModelosCasais[e.key]!: e.value}, autor: conta.nome);
        return _modelosCasais();
      });

  Response _consultarCasais(Request req) {
    try {
      int ler(String chave, int padrao) {
        final v = req.url.queryParameters[chave];
        if (v == null) return padrao;
        final n = int.tryParse(v);
        if (n == null) throw const FormatException('Mês ou ano inválido.');
        return n;
      }
      final agora = _agora();
      return _json(ministerioCasais.consultar(mes: ler('mes', agora.month), ano: ler('ano', agora.year),
          conta: Auth.contaDa(req)!));
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _login(Request req) async {
    final corpo = await _corpo(req);
    try {
      final usuario = corpo['usuario'] as String? ?? '';
      final token = await auth.login(corpo['senha'] as String? ?? '', _ip(req), usuario: usuario);
      if (token == null) return _erro(401, usuario.trim().isEmpty ? 'Senha incorreta.' : 'Usuário ou senha incorretos.');
      return _json({'token': token, 'trocarSenha': auth.contaDe(token)?.trocarSenha ?? false});
    } on SenhaTemporariaVencida {
      return _erro(401, 'Senha temporária vencida: peça uma nova a quem cuida dos acessos.');
    } on LimiteExcedido {
      return _erro(429, 'Muitas tentativas. Aguarde um minuto.');
    }
  }

  Future<Response> _logout(Request req) async {
    final t = Auth.tokenDe(req);
    if (t != null) await auth.logout(t);
    return _json({'ok': true});
  }

  // ---------- Usuários e perfis ----------

  /// GET /api/eu — quem está logado e o que pode fazer (o painel e o app escondem o resto).
  Future<Response> _eu(Request req) async {
    final c = Auth.contaDa(req)!;
    await _patrimonioPronto;
    final temPatrimonio = patrimonio.temAcesso(c);
    return _json({
      'id': c.id,
      'nome': c.nome,
      'login': c.login,
      'principal': c.ehPrincipal,
      'perfil': c.perfil.id,
      'perfilNome': c.perfil.nome,
      'perfis': c.perfis,
      'permissoes': {
        for (final p in c.perfil.permissoes) p.name,
        if (temPatrimonio) 'patrimonio',
        if (temPatrimonio && patrimonio.global(c)) 'patrimonioGeral',
      }.toList(),
      'trocarSenha': c.trocarSenha,
      'senhaMinima': senhaMinima,
      'entrada': temPatrimonio ? '/painel' : c.perfil.entrada,
      'site': {'ativo': cfg?.siteAtivo ?? false, 'galeria': cfg?.siteGaleria ?? false},
      // Regra da igreja para o telão (o app projeta direto no Holyrics, então precisa saber).
      'textoMotivos': cfg?.textoMotivos ?? true,
    });
  }

  /// Corpo: {"atual": "...", "nova": "..."} — cada pessoa troca a própria senha.
  /// A conta principal usa a mesma senha do /admin › Senha e aparelhos.
  Future<Response> _minhaSenha(Request req) async {
    final c = Auth.contaDa(req)!;
    final corpo = await _corpo(req);
    final atual = corpo['atual'] as String? ?? '', nova = (corpo['nova'] as String? ?? '').trim();
    if (c.ehPrincipal) {
      if (!auth.conferir(atual)) return _erro(403, 'Senha atual incorreta.');
      final config = cfg;
      if (config == null) return _erro(501, 'Configurações indisponíveis.');
      try {
        await config.trocarSenha(nova, minimo: senhaMinima);
      } on FormatException catch (e) {
        return _erro(400, e.message);
      }
    } else {
      final usuarios = auth.usuarios!;
      if (!usuarios.conferirSenha(c.id, atual)) return _erro(403, 'Senha atual incorreta.');
      if (nova.length < senhaMinima) return _erro(400, 'A senha precisa ter pelo menos $senhaMinima caracteres.');
      if (nova == atual) return _erro(400, 'A nova senha precisa ser diferente da atual.');
      await usuarios.definirSenha(c.id, nova); // limpa a senha temporária: o acesso fica liberado
    }
    final saiu = await auth.encerrarDoUsuario(c.id, manter: Auth.tokenDe(req));
    return _json({'ok': true, 'sessoesEncerradas': saiu});
  }

  Usuarios? get _usuarios => auth.usuarios;

  /// Perfis configurados (sem usuários, os padrões de fábrica).
  List<Perfil> get _perfis => _usuarios?.perfis.lista ?? Perfil.values;

  List<Map<String, dynamic>> _perfisJson() => [
        for (final p in _perfis)
          {
            ...p.toJson(),
            'entrada': p.entrada,
            'usuarios': _usuarios?.quantosUsam(p.id) ?? 0,
            'alterado': p.padrao && !Perfis.igualAoPadrao(p),
          },
      ];

  static List<Map<String, dynamic>> _catalogoPermissoes() =>
      [for (final p in Permissao.values) if (p != Permissao.sessao) p.toJson()];

  Response _listarUsuarios(Request _) => _json({
        'usuarios': [for (final u in _usuarios?.lista ?? const <Usuario>[]) u.toJson()],
        'perfis': _perfisJson(),
        'permissoes': _catalogoPermissoes(),
      });

  /// Senha temporária gerada para [u]: o que a tela mostra e o texto para o WhatsApp.
  Map<String, dynamic> _entregaDeAcesso(Usuario u, String senha) => {
        'senhaTemporaria': senha,
        'mensagemAcesso': mensagemAcesso(
            nome: u.nome,
            igreja: nomeIgreja,
            endereco: '$_urlBase${u.perfil.entrada}',
            login: u.login,
            senha: senha,
            valeAte: u.senhaTemporariaAte),
        'whatsapp': u.membroId == null ? null : whatsappDoMembro(store.buscar('membros', u.membroId!)),
      };

  String _novaSenhaTemporaria() => gerarSenhaTemporaria(senhaMinima < 10 ? 10 : senhaMinima);

  /// Perfis pedidos no corpo: "perfis" (lista de ids) ou, no formato antigo, "perfil" (um id).
  /// null se o corpo não fala de perfil; [FormatException] se algum não existe ou a lista vier vazia.
  List<Perfil>? _perfisDoCorpo(Usuarios usuarios, Map<String, dynamic> corpo) {
    final Object? bruto = corpo.containsKey('perfis') ? corpo['perfis'] : corpo['perfil'];
    if (bruto == null) return null;
    final ids = bruto is List ? [for (final x in bruto) '$x'] : ['$bruto'];
    final perfis = [
      for (final id in ids) usuarios.perfis.buscar(id) ?? (throw FormatException('Perfil não encontrado: $id')),
    ];
    if (perfis.isEmpty) throw const FormatException('Escolha pelo menos um perfil.');
    return perfis;
  }

  /// Ninguém dá permissão que não tem: quem cuida dos usuários sem ser da administração não cria um
  /// administrador nem põe em perfil o que ele mesmo não pode. Quem tem Administração pode tudo
  /// (o perfil Administrador não tem, por exemplo, as músicas do ministro, e nem por isso fica preso).
  static String? _alemDoQuePode(Request req, Iterable<Permissao> permissoes, String oQue) {
    final conta = Auth.contaDa(req)!;
    if (conta.pode(Permissao.admin)) return null;
    final faltam = {for (final p in permissoes) if (!conta.pode(p)) p};
    if (faltam.isEmpty) return null;
    return '$oQue: ${faltam.map((p) => p.descricao).join('; ')}. Só quem tem essas permissões pode fazer isso.';
  }

  /// A conta [u] pode mais do que quem está mexendo nela? (senha, perfis, desativar, excluir)
  static Response? _contaAcimaDe(Request req, Usuario u) {
    final erro = _alemDoQuePode(req, u.perfil.permissoes, '${u.nome} tem permissões que você não tem');
    return erro == null ? null : _erro(403, erro);
  }

  /// Corpo: {"nome", "login", "perfis": [ids]} ("perfil": id ainda vale) — devolve a senha temporária
  /// (mostrada uma única vez).
  Future<Response> _criarUsuario(Request req) async {
    final usuarios = _usuarios;
    if (usuarios == null) return _erro(501, 'Usuários indisponíveis.');
    final corpo = await _corpo(req);
    try {
      final perfis = _perfisDoCorpo(usuarios, corpo);
      if (perfis == null) return _erro(400, 'Escolha o perfil.');
      final proibido = _alemDoQuePode(req, Perfil.combinado(perfis).permissoes, 'Esses perfis dão permissões que você não tem');
      if (proibido != null) return _erro(403, proibido);
      final senha = _novaSenhaTemporaria();
      final u = await usuarios.criar(
          nome: corpo['nome'] as String? ?? '', login: corpo['login'] as String? ?? '', perfis: perfis, senha: senha,
          temporaria: true);
      await _auditar(req, tipo: 'acesso', acao: 'senha-temporaria', alvo: u.nome, detalhe: 'Conta criada (${u.perfil.nome})');
      return _json({'usuario': u.toJson(), ..._entregaDeAcesso(u, senha)}, status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Corpo: {"nome", "perfis": [ids], "ativo"} (só o que mudar; "perfil": id troca todos por ele).
  /// Mudar os perfis ou desativar desconecta a pessoa.
  Future<Response> _atualizarUsuario(Request req, String id) async {
    final usuarios = _usuarios;
    final atual = usuarios?.buscar(id);
    if (usuarios == null || atual == null) return _erro(404, 'Usuário não encontrado.');
    final corpo = await _corpo(req);
    if (corpo.containsKey('ativo') && corpo['ativo'] is! bool) return _erro(400, '"ativo" deve ser verdadeiro ou falso.');
    final List<Perfil>? perfis;
    try {
      perfis = _perfisDoCorpo(usuarios, corpo);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    if (perfis != null || corpo.containsKey('ativo')) {
      if (_contaAcimaDe(req, atual) case final negado?) return negado;
    }
    if (perfis != null) {
      final proibido = _alemDoQuePode(req, Perfil.combinado(perfis).permissoes, 'Esses perfis dão permissões que você não tem');
      if (proibido != null) return _erro(403, proibido);
    }
    final nomesAntes = atual.perfis.map((p) => p.nome).toList(), idsAntes = atual.idsPerfis.join(','), ativoAntes = atual.ativo;
    try {
      final u = await usuarios.atualizar(id, nome: corpo['nome'] as String?, perfis: perfis, ativo: corpo['ativo'] as bool?);
      final mudouPerfis = u.idsPerfis.join(',') != idsAntes;
      if (mudouPerfis) {
        await _auditar(req, tipo: 'acesso', acao: 'perfis-alterados', alvo: u.nome,
            detalhe: '${nomesAntes.join(' + ')} → ${u.perfis.map((p) => p.nome).join(' + ')}');
      }
      if (mudouPerfis || u.ativo != ativoAntes) {
        await auth.encerrarDoUsuario(id);
        agente?.enviarTablets(); // sem "projetar" ou desativado: o tablet perde o acesso local
      }
      return _json(u.toJson());
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Gera uma senha temporária nova (mostrada uma única vez) e desconecta a pessoa.
  Future<Response> _redefinirSenhaUsuario(Request req, String id) async {
    final usuarios = _usuarios;
    final u = usuarios?.buscar(id);
    if (u == null) return _erro(404, 'Usuário não encontrado.');
    if (_contaAcimaDe(req, u) case final negado?) return negado;
    final senha = _novaSenhaTemporaria();
    await usuarios!.definirSenha(id, senha, temporaria: true);
    await auth.encerrarDoUsuario(id);
    agente?.enviarTablets(); // o tablet pareado só volta depois que a pessoa criar a senha
    await _auditar(req, tipo: 'acesso', acao: 'senha-temporaria', alvo: u.nome, detalhe: 'Senha redefinida');
    return _json(_entregaDeAcesso(u, senha));
  }

  Future<Response> _excluirUsuario(Request req, String id) async {
    final alvo = _usuarios?.buscar(id);
    if (alvo != null) {
      if (_contaAcimaDe(req, alvo) case final negado?) return negado;
    }
    // Lido antes de excluir: a conta vinculada a um membro leva a pessoa para fora das escalas.
    final membroId = alvo?.membroId;
    if (!(await _usuarios?.excluir(id) ?? false)) return _erro(404, 'Usuário não encontrado.');
    await auth.encerrarDoUsuario(id);
    await tabletsLocais.removerDoUsuario(id);
    agente?.enviarTablets();
    final escalas = membroId == null || membroId.isEmpty ? 0 : await _tirarDasEscalas(membroId);
    if (escalas > 0) {
      await _auditar(req, tipo: 'escala', acao: 'escalas-limpas', alvo: _nomeMembro(membroId!),
          detalhe: 'Usuário vinculado excluído: saiu de $escalas culto(s)');
    }
    return _json({'ok': true, 'escalasAlteradas': escalas});
  }

  // ---------- Perfis (configuráveis no /admin) ----------

  Response _listarPerfis(Request _) => _json({
        'perfis': _perfisJson(),
        'permissoes': _catalogoPermissoes(),
        'areas': [for (final a in AreaPermissao.values) {'id': a.name, 'nome': a.nome}],
        'padroesExcluidos': [
          for (final d in _usuarios?.perfis.padroesExcluidos ?? const <PerfilPadrao>[]) {'id': d.id, 'nome': d.nome}
        ],
      });

  /// Lê a lista de permissões do corpo; nomes desconhecidos são erro (evita perder uma marcação em silêncio).
  static Set<Permissao>? _permissoesDoCorpo(Object? lista) {
    if (lista == null) return null;
    if (lista is! List) throw const FormatException('"permissoes" deve ser uma lista.');
    return {
      for (final n in lista)
        Permissao.porNome('$n') ?? (throw FormatException('Permissão desconhecida: $n')),
    };
  }

  static String _resumoPermissoes(Set<Permissao> antes, Set<Permissao> depois) {
    final mais = depois.difference(antes), menos = antes.difference(depois);
    return [
      if (mais.isNotEmpty) 'Ganhou: ${mais.map((p) => p.descricao).join('; ')}',
      if (menos.isNotEmpty) 'Perdeu: ${menos.map((p) => p.descricao).join('; ')}',
    ].join(' · ');
  }

  /// Mudou o que algum perfil pode: os tablets buscam /api/eu de novo e o agente revê os pareados.
  void _perfisMudaram() => agente?.enviarTablets();

  /// Corpo: {"nome", "descricao", "permissoes": [...], "copiarDe": "<id>"} (copiarDe dispensa "permissoes").
  Future<Response> _criarPerfil(Request req) async {
    final usuarios = _usuarios;
    if (usuarios == null) return _erro(501, 'Perfis indisponíveis.');
    final corpo = await _corpo(req);
    try {
      final base = corpo['copiarDe'] == null ? null : usuarios.perfis.buscar('${corpo['copiarDe']}');
      if (corpo['copiarDe'] != null && base == null) return _erro(400, 'Perfil de origem não encontrado.');
      final permissoes = _permissoesDoCorpo(corpo['permissoes']) ?? base?.permissoes ?? const <Permissao>{};
      final proibido = _alemDoQuePode(req, permissoes, 'O perfil daria permissões que você não tem');
      if (proibido != null) return _erro(403, proibido);
      final perfil = await usuarios.perfis.criar(
          nome: corpo['nome'] as String? ?? '',
          descricao: corpo['descricao'] as String? ?? base?.descricao ?? '',
          permissoes: permissoes);
      await _auditar(req, tipo: 'acesso', acao: 'perfil-criado', alvo: perfil.nome,
          detalhe: base == null ? '' : 'A partir de ${base.nome}');
      return _json({...perfil.toJson(), 'entrada': perfil.entrada, 'usuarios': 0}, status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Corpo: {"nome", "descricao", "permissoes"} (só o que mudar). Vale na hora para quem usa o perfil.
  Future<Response> _atualizarPerfil(Request req, String id) async {
    final usuarios = _usuarios;
    final perfil = usuarios?.perfis.buscar(id);
    if (usuarios == null || perfil == null) return _erro(404, 'Perfil não encontrado.');
    final corpo = await _corpo(req);
    final antes = {...perfil.permissoes}, nomeAntes = perfil.nome;
    try {
      final novas = _permissoesDoCorpo(corpo['permissoes']);
      // Mexer num perfil mexe em quem o usa: só quem tem tudo o que ele dá (antes e depois).
      final proibido = _alemDoQuePode(req, {...antes, ...?novas}, 'Este perfil envolve permissões que você não tem');
      if (proibido != null) return _erro(403, proibido);
      await usuarios.perfis.atualizar(id, nome: corpo['nome'] as String?, descricao: corpo['descricao'] as String?, permissoes: novas);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    final resumo = [
      if (perfil.nome != nomeAntes) 'Nome: $nomeAntes → ${perfil.nome}',
      _resumoPermissoes(antes, perfil.permissoes),
    ].where((s) => s.isNotEmpty).join(' · ');
    if (resumo.isNotEmpty) await _auditar(req, tipo: 'acesso', acao: 'perfil-editado', alvo: perfil.nome, detalhe: resumo);
    _perfisMudaram();
    return _json({...perfil.toJson(), 'entrada': perfil.entrada, 'usuarios': usuarios.quantosUsam(id)});
  }

  Future<Response> _restaurarPerfil(Request req, String id) async {
    final usuarios = _usuarios;
    if (usuarios == null) return _erro(501, 'Perfis indisponíveis.');
    final antes = {...?usuarios.perfis.buscar(id)?.permissoes};
    final proibido = _alemDoQuePode(req, {...antes, ...?PerfilPadrao.porId(id)?.permissoes}, 'Este perfil envolve permissões que você não tem');
    if (proibido != null) return _erro(403, proibido);
    try {
      final perfil = await usuarios.perfis.restaurar(id);
      usuarios.religarPerfis();
      await _auditar(req, tipo: 'acesso', acao: 'perfil-restaurado', alvo: perfil.nome,
          detalhe: _resumoPermissoes(antes, perfil.permissoes));
      _perfisMudaram();
      return _json({...perfil.toJson(), 'entrada': perfil.entrada, 'usuarios': usuarios.quantosUsam(id)});
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Só exclui perfil sem contas (a mensagem diz quantas usam).
  Future<Response> _excluirPerfil(Request req, String id) async {
    final usuarios = _usuarios;
    final perfil = usuarios?.perfis.buscar(id);
    if (usuarios == null || perfil == null) return _erro(404, 'Perfil não encontrado.');
    final emUso = usuarios.quantosUsam(id);
    if (emUso > 0) {
      return _erro(400, '$emUso ${emUso == 1 ? 'conta tem' : 'contas têm'} este perfil. Tire-o dessas pessoas antes de excluir.');
    }
    if (id == PerfilPadrao.integrante.id) {
      return _erro(400, 'O perfil Integrante é usado pelas contas criadas em Acessos às escalas e não pode ser excluído.');
    }
    try {
      await usuarios.perfis.excluir(id);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    usuarios.religarPerfis();
    await _auditar(req, tipo: 'acesso', acao: 'perfil-excluido', alvo: perfil.nome);
    return _json({'ok': true});
  }

  // ---------- Acessos às escalas ----------

  // A Secretaria administra as contas da Minha escala: lista só quem consulta a própria escala
  // e nunca devolve hashes nem contas de outros perfis.
  static bool _contaDeEscala(Usuario u) =>
      u.perfil.pode(Permissao.minhaEscala) &&
      !u.perfil.pode(Permissao.admin) &&
      !u.perfil.pode(Permissao.usuarios) &&
      !u.perfil.pode(Permissao.acessosEscala);

  Response _listarAcessosEscala(Request _) => _json({
        'usuarios': [
          for (final u in _usuarios?.lista ?? const <Usuario>[])
            if (_contaDeEscala(u))
              {
                'id': u.id,
                'nome': u.nome,
                'login': u.login,
                'perfil': u.perfil.id,
                'perfis': u.idsPerfis,
                'perfilNome': u.perfil.nome,
                'membroId': u.membroId,
                'ativo': u.ativo,
                'trocarSenha': u.trocarSenha,
              },
        ],
      });

  /// Quem serve em alguma escala (pelo ministério da ficha ou por já estar escalado nos últimos 90 dias
  /// ou depois) e a situação do acesso de cada pessoa. Só a conta de escalas mostra login e perfil;
  /// contas de outros perfis aparecem só como "com acesso".
  Response _painelAcessosEscala(Request _) {
    final usuarios = _usuarios;
    final corte = diaEscala(_agora().subtract(const Duration(days: 90)));
    final escalados = <String, Map<TipoEscala, Set<String>>>{};
    for (final c in _cultos()) {
      if (c.data.compareTo(corte) < 0) continue;
      for (final s in c.servindo) {
        ((escalados[s.membroId] ??= {})[s.tipo] ??= <String>{}).add(s.funcao);
      }
    }
    final porMembro = <String, Usuario>{};
    for (final u in usuarios?.lista ?? const <Usuario>[]) {
      if (u.membroId != null) porMembro[u.membroId!] = u;
    }
    final usados = {for (final u in usuarios?.lista ?? const <Usuario>[]) u.login};
    String sugerir(String nome) {
      final partes = (semAcento(nome.toLowerCase()) ?? '')
          .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
          .split(RegExp(r'\s+'))
          .where((x) => x.length > 1 && !const {'pr', 'pra', 'dc', 'da', 'de', 'do', 'das', 'dos', 'e'}.contains(x))
          .toList();
      var base = partes.length > 1 ? '${partes.first}.${partes.last}' : (partes.isEmpty ? 'usuario' : partes.first);
      if (base.length < 3) base = '${base}001';
      if (base.length > 28) base = base.substring(0, 28);
      var login = base, n = 2;
      while (usados.contains(login)) {
        login = '$base${n++}';
      }
      usados.add(login);
      return login;
    }

    final pessoas = <Map<String, dynamic>>[];
    for (final m in _membros()..sort((a, b) => (semAcento(a.nome.toLowerCase()) ?? '').compareTo(semAcento(b.nome.toLowerCase()) ?? ''))) {
      if (!m.ativo) continue;
      final u = porMembro[m.id];
      final minhas = escalados[m.id] ?? const <TipoEscala, Set<String>>{};
      final escalas = {
        for (final t in TipoEscala.values)
          if (podeServir(m, t) || minhas.containsKey(t)) t.name: [...?minhas[t]],
      };
      final deEscala = u != null && _contaDeEscala(u);
      if (escalas.isEmpty && !deEscala) continue;
      pessoas.add({
        'id': m.id,
        'nome': m.nome,
        'escalas': escalas,
        'whatsapp': whatsappDoMembro(store.buscar('membros', m.id)) != null,
        'acesso': u == null ? 'nenhum' : (u.trocarSenha ? 'aguardando' : 'ativo'),
        if (u != null) 'usuarioId': u.id,
        if (u != null && !u.ativo) 'desativado': true,
        if (u != null && u.trocarSenha) 'senhaVencida': u.senhaTemporariaVencida(_agora()),
        if (u != null && u.ultimoAcesso != null) 'ultimoAcesso': u.ultimoAcesso!.toIso8601String(),
        if (deEscala) ...{
          'login': u.login,
          'perfilNome': u.perfil.nome,
          'soIntegrante': u.idsPerfis.join() == PerfilPadrao.integrante.id,
        },
        if (u == null) 'loginSugerido': sugerir(m.nome),
      });
    }
    return _json({
      'escalas': [for (final t in TipoEscala.values) {'id': t.name, 'nome': t.nome}],
      'pessoas': pessoas,
    });
  }

  Future<Response> _criarAcessoEscala(Request req) async {
    final usuarios = _usuarios;
    if (usuarios == null) return _erro(501, 'Usuários indisponíveis.');
    final corpo = await _corpo(req);
    final id = corpo['membroId'] as String? ?? '';
    if (store.buscar('membros', id) == null) return _erro(404, 'Membro não encontrado.');
    if (usuarios.porMembro(id) != null) return _erro(400, 'Este membro já tem acesso.');
    final integrante = usuarios.perfis.buscar(PerfilPadrao.integrante.id);
    if (integrante == null) return _erro(500, 'O perfil Integrante foi excluído: restaure-o em Usuários e acessos › Perfis.');
    final senha = _novaSenhaTemporaria();
    try {
      final u = await usuarios.criar(nome: corpo['nome'] as String? ?? '', login: corpo['login'] as String? ?? '',
          perfil: integrante, senha: senha, membroId: id, temporaria: true);
      await _auditar(req, tipo: 'acesso', acao: 'senha-temporaria', alvo: u.nome, detalhe: 'Acesso às escalas criado');
      return _json({'usuario': u.toJson(), ..._entregaDeAcesso(u, senha)}, status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _vincularAcessoEscala(Request req) async {
    final usuarios = _usuarios;
    final corpo = await _corpo(req);
    final id = corpo['membroId'] as String? ?? '';
    final u = usuarios?.buscar(corpo['usuarioId'] as String? ?? '');
    if (store.buscar('membros', id) == null || u == null) return _erro(404, 'Membro ou usuário não encontrado.');
    if (!_contaDeEscala(u)) return _erro(403, 'Não é uma conta de escalas.');
    if (u.membroId != null && u.membroId != id) return _erro(400, 'Esta conta já está vinculada a outro membro.');
    try {
      final r = await usuarios!.vincular(u.id, id);
      await _auditar(req, tipo: 'acesso', acao: 'conta-vinculada', alvo: u.nome,
          detalhe: 'Conta ${u.login} ligada ao cadastro de ${_nomeMembro(id)}');
      return _json(r.toJson());
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _senhaAcessoEscala(Request req, String id) async {
    final u = _usuarios?.buscar(id);
    // Só a conta que é apenas Integrante: quem tem outro perfil junto é da administração de usuários.
    if (u == null || u.idsPerfis.join() != PerfilPadrao.integrante.id || u.membroId == null || store.buscar('membros', u.membroId!) == null) {
      return _erro(404, 'Acesso não encontrado.');
    }
    return _redefinirSenhaUsuario(req, id);
  }

  // ---------- Tablets na rede local ----------

  /// Conta ativa dona do pareamento, ou null (excluída, desativada ou sem "projetar").
  Conta? _contaDoTablet(TabletLocal t) {
    if (t.usuario == Auth.idPrincipal) return Conta.principal;
    final u = _usuarios?.buscar(t.usuario);
    if (u == null || !u.ativo || u.trocarSenha || !u.perfil.pode(Permissao.projetar)) return null;
    return Conta(id: u.id, nome: u.nome, login: u.login, perfil: u.perfil, perfis: u.idsPerfis);
  }

  /// O que o agente precisa para conferir os tablets sem internet: só o hash do token.
  List<Map<String, dynamic>> _tabletsParaAgente() => [
        for (final t in tabletsLocais.lista)
          if (_contaDoTablet(t) case final c?) {'id': t.id, 'hash': t.hash, 'nome': '${c.nome} (${t.aparelho})'},
      ];

  /// Corpo: {"aparelho": "Tablet do púlpito"}. Devolve o token uma única vez.
  Future<Response> _parearTablet(Request req) async {
    if (agente == null) return _erro(400, 'O servidor não está no modo agente: o tablet já fala com ele pela rede.');
    final conta = Auth.contaDa(req)!;
    final corpo = await _corpo(req);
    try {
      final r = await tabletsLocais.parear(usuario: conta.id, aparelho: corpo['aparelho'] as String? ?? '');
      agente!.enviarTablets();
      return _json({'id': r.tablet.id, 'token': r.token, 'agenteConectado': agente!.agenteConectado}, status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// O próprio tablet desfaz o pareamento (ou o administrador).
  Future<Response> _desparearTablet(Request req, String id) async {
    final conta = Auth.contaDa(req)!;
    final t = tabletsLocais.buscar(id);
    if (t == null) return _json({'ok': true});
    if (t.usuario != conta.id && !conta.pode(Permissao.admin)) return _erro(403, 'Este pareamento é de outra conta.');
    await tabletsLocais.remover(id);
    agente?.enviarTablets();
    return _json({'ok': true});
  }

  Response _listarTabletsLocais(Request _) => _json({
        'modoAgente': agente != null,
        'tablets': [
          for (final t in tabletsLocais.lista)
            {
              'id': t.id,
              'aparelho': t.aparelho,
              'conta': _contaDoTablet(t)?.nome ?? _usuarios?.buscar(t.usuario)?.nome ?? '(conta excluída)',
              'ativo': _contaDoTablet(t) != null,
              'criadoEm': t.criadoEm.toIso8601String(),
            },
        ],
      });

  Future<Response> _removerTabletLocal(Request _, String id) async {
    if (!await tabletsLocais.remover(id)) return _erro(404, 'Tablet não encontrado.');
    agente?.enviarTablets();
    return _json({'ok': true});
  }

  /// Projeções feitas pela rede local enquanto o servidor não via; [eventos] vêm do agente.
  Future<List<String>> _historicoDoAgente(List<Map<String, dynamic>> eventos) async {
    final aceitos = <String>[];
    final agora = _agora();
    for (final e in eventos.take(200)) {
      final id = e['id'];
      if (id is! String || id.isEmpty || id.length > 64) continue;
      aceitos.add(id); // inválidos também saem da fila: reenviar não os conserta
      final acao = e['acao'], corpo = e['corpo'];
      var quando = DateTime.tryParse(e['quando'] as String? ?? '');
      if (acao is! String || corpo is! String || corpo.length > 100000 || !acoesPermitidas.contains(acao) || quando == null) continue;
      if (quando.isAfter(agora)) quando = agora;
      final t = tabletsLocais.buscar(e['tablet'] as String? ?? '');
      final nome = t == null ? '' : (_contaDoTablet(t)?.nome ?? _usuarios?.buscar(t.usuario)?.nome ?? '');
      await historico.registrar(acao, corpo, usuario: nome, quando: quando.toLocal(), via: 'rede local');
    }
    if (aceitos.isNotEmpty) store.avisar('historico');
    return aceitos;
  }

  // ---------- Estado ----------

  Future<Response> _estado(Request _) async {
    final ultimo = await backup.ultimo();
    final situacao = await _situacaoBackup();
    return _json({
      'versao': versao,
      'versoes': store.versoes,
      'holyricsConectado': await holyrics.conectado(),
      'urlOracao': urlOracao,
      'qrHolyrics': qrHolyrics,
      'urlMensagens': _urlMensagens,
      'urlVisitante': '$_urlBase/visitante',
      'visitanteQrAtivo': cfg?.visitanteQrAtivo ?? true,
      'qrMensagensHolyrics': '${Config.subpastaHolyrics}/$arquivoQrMensagens',
      // QR da página de devocionais (o devocional em destaque e a assinatura).
      'qrDevocionalHolyrics': File(p.join(cartazes.pasta, arquivoQrDevocional)).existsSync()
          ? '${Config.subpastaHolyrics}/$arquivoQrDevocional'
          : null,
      // QR da agenda da igreja (só com a agenda publicada no site: sem ela, /agenda.ics não existe).
      'agendaNoSite': _agendaNoSite,
      'urlAgenda': '$_urlBase/agenda',
      'qrAgendaHolyrics': _agendaNoSite && File(p.join(cartazes.pasta, arquivoQrAgenda)).existsSync()
          ? '${Config.subpastaHolyrics}/$arquivoQrAgenda'
          : null,
      'urlDevocional': '$_urlBase/devocional',
      // QR do PIX para o momento das ofertas (só quando a chave do PIX está configurada).
      'qrPixHolyrics': File(p.join(cartazes.pasta, arquivoQrPix)).existsSync() ? '${Config.subpastaHolyrics}/$arquivoQrPix' : null,
      // QR do cadastro de visitante para o telão (some com o cadastro pela recepção desligado).
      'qrVisitanteHolyrics': File(p.join(cartazes.pasta, arquivoQrVisitante)).existsSync()
          ? '${Config.subpastaHolyrics}/$arquivoQrVisitante'
          : null,
      'mensagensNovas': store.listar('mensagens').where((m) => m['status'] == 'nova').length,
      'cartazesNoHolyrics': agente != null ? agente!.agenteConectado : cartazesNoHolyrics,
      'modo': agente != null ? 'agente' : 'local',
      'agenteConectado': agente?.agenteConectado,
      'agenteVistoEm': agente?.vistoEm?.toIso8601String(),
      'agenteVersao': agente?.versaoAgente,
      'chaveMural': chaveMural.isEmpty ? null : chaveMural,
      'backupConfigurado': backup.configurado,
      'ultimoBackup': ultimo?.toIso8601String(),
      'alertasBackup': situacao.alertas,
      'copiaBackupPc': situacao.copiaPc,
      'aguardandoAprovacao':
          store.listar('motivos').where((m) => m['status'] == StatusMotivo.aguardando.name).length,
      'agenda': agenda?.estado(),
    });
  }

  // ---------- Recados ----------

  Response _listarRecados(Request _) => _json([for (final r in _recadosComAuto()) r.toJson()]);

  /// Recados cadastrados mais o automático de aniversariantes (quando houver).
  List<Recado> _recadosComAuto() {
    final membros = _membros();
    final auto = recadoAniversariantes(membros, _agora());
    final casamentos = recadoCasamentos(membros, _agora());
    return [if (auto != null) auto, if (casamentos != null) casamentos, ...store.listar('recados').map(Recado.fromJson)];
  }

  List<Membro> _membros() => store.listar('membros').map(Membro.fromJson).toList();
  List<Motivo> _motivos() => store.listar('motivos').map(Motivo.fromJson).toList();

  Future<Response> _criarRecado(Request req) async {
    final corpo = await _corpo(req);
    final existentes = store.listar('recados');
    final ordem = existentes.isEmpty
        ? 0
        : existentes.map((r) => (r['ordem'] as num?)?.toInt() ?? 0).reduce((a, b) => a > b ? a : b) + 1;
    final recado = Recado.fromJson({...corpo, 'id': novoId(), 'ordem': ordem, 'auto': false});
    final erro = _validarRecado(recado);
    if (erro != null) return _erro(400, erro);
    await store.salvar('recados', recado.toJson());
    return _json(recado.toJson(), status: 201);
  }

  Future<Response> _atualizarRecado(Request req, String id) async {
    if (id == idRecadoAniversariantes || id == idRecadoCasamentos) {
      return _erro(400, 'O recado de aniversariantes é automático. Edite os membros.');
    }
    final atual = store.buscar('recados', id);
    if (atual == null) return _erro(404, 'Recado não encontrado.');
    final recado = Recado.fromJson({...atual, ...await _corpo(req), 'id': id, 'auto': false});
    final erro = _validarRecado(recado);
    if (erro != null) return _erro(400, erro);
    await store.salvar('recados', recado.toJson());
    return _json(recado.toJson());
  }

  /// Corpo: lista de ids na nova ordem.
  Future<Response> _ordenarRecados(Request req) async {
    final ids = jsonDecode(await req.readAsString());
    if (ids is! List) return _erro(400, 'Envie a lista de ids.');
    final docs = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i++) {
      final atual = store.buscar('recados', ids[i] as String);
      if (atual != null) docs.add({...atual, 'ordem': i});
    }
    await store.salvarVarios('recados', docs);
    return _json({'ok': true});
  }

  static String? _validarRecado(Recado r) {
    if (r.titulo.trim().isEmpty) return 'Informe o título.';
    if (r.titulo.length > 120) return 'Título muito longo.';
    if (r.texto.length > 1000) return 'Texto muito longo.';
    return null;
  }

  // ---------- Motivos ----------

  /// Pode ver/mexer neste pedido: públicos para todos com acesso; particulares só com a permissão.
  static bool _podeMotivo(Request req, Map<String, dynamic> m) =>
      m['publico'] != false || (Auth.contaDa(req)?.pode(Permissao.motivosParticulares) ?? false);

  static Response get _semAcessoParticular =>
      _erro(403, 'Pedido particular: só o pastor e o administrador têm acesso.');

  /// Sem a permissão de particulares: só os públicos e sem o nome de quem enviou.
  Response _listarMotivos(Request req) {
    final completo = Auth.contaDa(req)?.pode(Permissao.motivosParticulares) ?? false;
    final notaInterna = Auth.contaDa(req)?.pode(Permissao.motivosEditar) ?? false;
    return _json([
      for (final m in store.listar('motivos'))
        if (completo) m else if (m['publico'] != false) {
          for (final entry in m.entries) if (entry.key != 'observacao' || notaInterna) entry.key: entry.key == 'enviadoPor' ? '' : entry.value,
        },
    ]);
  }

  Future<Response> _excluirMotivo(Request req, String id) async {
    final atual = store.buscar('motivos', id);
    if (atual == null) return _erro(404, 'Não encontrado.');
    if (!_podeMotivo(req, atual)) return _semAcessoParticular;
    return _excluir('motivos', id);
  }

  Future<Response> _criarMotivo(Request req) async {
    final corpo = await _corpo(req);
    final origem = OrigemMotivo.fromName(corpo['origem'] as String?);
    final motivo = Motivo.fromJson({
      ...corpo,
      'id': novoId(),
      'criadoEm': _agora().toIso8601String(),
      'origem': origem == OrigemMotivo.site ? OrigemMotivo.app.name : origem.name,
      'status': corpo['status'] ?? StatusMotivo.pendente.name,
    });
    motivo.atendidoEm = motivo.atendido ? _agora() : null;
    final erro = _validarMotivo(motivo);
    if (erro != null) return _erro(400, erro);
    await store.salvar('motivos', motivo.toJson());
    return _json(motivo.toJson(), status: 201);
  }

  Future<Response> _atualizarMotivo(Request req, String id) async {
    final atual = store.buscar('motivos', id);
    if (atual == null) return _erro(404, 'Motivo não encontrado.');
    if (!_podeMotivo(req, atual)) return _semAcessoParticular;
    final corpo = await _corpo(req);
    // Origem e data de criação não mudam; a data de atendimento é do servidor. Quem não vê o nome
    // de quem enviou (recebeu vazio) não pode apagá-lo sem querer.
    final motivo = Motivo.fromJson({
      ...atual,
      ...corpo,
      'id': id,
      'origem': atual['origem'],
      'criadoEm': atual['criadoEm'],
      'atendidoEm': atual['atendidoEm'],
      'aprovadoPor': atual['aprovadoPor'],
      if (!(Auth.contaDa(req)?.pode(Permissao.motivosParticulares) ?? false)) 'enviadoPor': atual['enviadoPor'],
    });
    final antes = StatusMotivo.fromName(atual['status'] as String?);
    if (motivo.atendido && antes != StatusMotivo.atendido) motivo.atendidoEm = _agora();
    if (!motivo.atendido) motivo.atendidoEm = null;
    final erro = _validarMotivo(motivo);
    if (erro != null) return _erro(400, erro);
    await store.salvar('motivos', motivo.toJson());
    return _json(motivo.toJson());
  }

  Future<Response> _aprovarMotivo(Request req, String id) async {
    final atual = store.buscar('motivos', id);
    if (atual == null) return _erro(404, 'Motivo não encontrado.');
    if (!_podeMotivo(req, atual)) return _semAcessoParticular;
    final m = Motivo.fromJson(atual)
      ..status = StatusMotivo.pendente
      ..aprovadoPor = Auth.contaDa(req)?.nome ?? '';
    await store.salvar('motivos', m.toJson());
    return _json(m.toJson());
  }

  /// Pedido enviado pelo formulário público /oracao.
  Future<Response> _novoPedido(Request req) async {
    final corpo = await _corpo(req);
    // Campo escondido: só robôs preenchem. Responde "ok" para não dar pista.
    if ((corpo['website'] as String? ?? '').isNotEmpty) return _json({'ok': true});
    if (!_limitePedidos.permitir(_ip(req))) {
      return _erro(429, 'Você enviou vários pedidos seguidos. Tente novamente em alguns minutos.');
    }
    String texto(String campo) => (corpo[campo] as String? ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    final motivo = Motivo(
      id: novoId(),
      para: texto('para'),
      motivo: texto('motivo'),
      tipo: TipoMotivo.fromName(corpo['tipo'] as String?),
      criadoEm: _agora(),
      status: StatusMotivo.aguardando,
      origem: OrigemMotivo.site,
      publico: corpo['publico'] == true,
      enviadoPor: texto('enviadoPor'),
    );
    if (motivo.motivo.isEmpty) return _erro(400, 'Escreva o motivo de oração.');
    final erro = _validarMotivo(motivo) ?? (motivo.enviadoPor.length > 80 ? 'Nome muito longo.' : null);
    if (erro != null) return _erro(400, erro);
    await store.salvar('motivos', motivo.toJson());
    return _json({'ok': true}, status: 201);
  }

  static String? _validarMotivo(Motivo m) {
    if (m.motivo.trim().isEmpty && m.para.trim().isEmpty) return 'Informe o motivo.';
    if (m.para.length > 100) return 'Nome muito longo.';
    if (m.motivo.length > 500) return 'Motivo muito longo (máximo 500 caracteres).';
    if (m.observacao.length > 500) return 'Observação muito longa (máximo 500 caracteres).';
    return null;
  }

  // ---------- Caixa de mensagens ----------

  Response _listarMensagens(Request _) {
    final lista = store.listar('mensagens').toList()
      ..sort((a, b) => (b['criadoEm'] as String).compareTo(a['criadoEm'] as String));
    return _json(lista);
  }

  Future<Response> _novaMensagem(Request req) async {
    final corpo = await _corpo(req);
    if ((corpo['website'] as String? ?? '').isNotEmpty) return _json({'ok': true});
    String texto(String chave) => (corpo[chave] as String? ?? '').trim();
    final tipo = texto('tipo');
    final conteudo = texto('texto');
    final nome = texto('nome');
    final contato = texto('contato');
    if (!Mensagem.tipos.contains(tipo) || conteudo.isEmpty || conteudo.length > 2000 || nome.length > 80 || contato.length > 120) {
      return _erro(400, 'Confira o tipo, a mensagem (até 2000 caracteres), o nome e o contato.');
    }
    if (!_limiteMensagens.permitir(_ip(req))) return _erro(429, 'Muitas mensagens. Tente novamente em alguns minutos.');
    final m = Mensagem(id: novoId(), tipo: tipo, texto: conteudo, nome: nome, contato: contato,
      criadoEm: _agora(), avisoEmail: 'pendente');
    await store.salvar('mensagens', m.toJson());
    await _avisarMensagem(m);
    return _json({'ok': true}, status: 201);
  }

  Future<void> _avisarMensagem(Mensagem m) async {
    final enviar = enviarAvisoMensagem ?? (cfg?.smtpConfigurado == true
      ? (Mensagem mensagem, String url) => enviarEmailMensagem(cfg!, mensagem, url)
      : null);
    if (enviar == null) return;
    var resultado = 'enviado';
    try {
      await enviar(m, '${cfg?.urlBase ?? urlOracao.replaceFirst(RegExp(r'/oracao$'), '')}/painel')
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      stderr.writeln('Falha ao enviar aviso de mensagem ${m.id}: ${e.runtimeType}');
      resultado = 'falhou';
    }
    final atual = store.buscar('mensagens', m.id);
    if (atual != null) await store.salvar('mensagens', {...atual, 'avisoEmail': resultado});
  }

  Future<Response> _reenviarAviso(Request _, String id) async {
    final atual = store.buscar('mensagens', id);
    if (atual == null) return _erro(404, 'Mensagem não encontrada.');
    if (enviarAvisoMensagem == null && cfg?.smtpConfigurado != true) return _erro(400, 'Configure o SMTP primeiro.');
    await _avisarMensagem(Mensagem.fromJson(atual));
    return _json(store.buscar('mensagens', id));
  }

  Future<Response> _atualizarMensagem(Request req, String id) async {
    final atual = store.buscar('mensagens', id);
    if (atual == null) return _erro(404, 'Mensagem não encontrada.');
    final corpo = await _corpo(req);
    if (corpo.isEmpty || corpo.keys.any((k) => k != 'status' && k != 'observacao') ||
        (corpo.containsKey('status') && !Mensagem.statusValidos.contains(corpo['status'])) ||
        (corpo.containsKey('observacao') && (corpo['observacao'] is! String || (corpo['observacao'] as String).length > 500))) {
      return _erro(400, 'Informe um status válido ou uma observação de até 500 caracteres.');
    }
    final novo = {...atual, ...corpo};
    await store.salvar('mensagens', novo);
    return _json(novo);
  }

  // ---------- Falar com o pastor ----------

  /// Responde o resultado de [acao], ou o erro com a mensagem que ela deu.
  Future<Response> _comPastor(Future<Object> Function() acao, {int status = 200}) async {
    try {
      return _json(await acao(), status: status);
    } on NaoEncontrado catch (e) {
      return _erro(404, e.message);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _enviarAoPastor(Request req) async {
    final corpo = await _corpo(req);
    final conta = Auth.contaDa(req);
    final texto = corpo['texto'];
    if (texto is! String) return _erro(400, 'Escreva a mensagem.');
    return _comPastor(
        () => conversaPastor.enviar(
              texto: texto,
              doTablet: corpo['doTablet'] == true,
              urgente: corpo['urgente'] == true,
              autorId: conta?.id ?? '',
              autorNome: conta?.nome ?? '',
            ),
        status: 201);
  }

  Future<Response> _recebidasPeloPastor(Request req) async {
    final ids = (await _corpo(req))['ids'];
    if (ids is! List || ids.any((x) => x is! String)) return _erro(400, 'Informe as mensagens.');
    await conversaPastor.marcarRecebidas(ids.cast<String>());
    return _json({'ok': true});
  }

  Future<Response> _frasesDoPastor(Request req) async {
    final frases = (await _corpo(req))['frases'];
    if (frases is! List) return _erro(400, 'Informe as frases.');
    return _comPastor(() async => {'frases': await conversaPastor.salvarFrases(frases)});
  }

  // ---------- Bazar ----------

  /// "Copia e cola" do PIX da igreja já com o valor da venda (?valor=centavos).
  String? _payloadPixBazar(Request req) {
    final c = cfg;
    final valor = int.tryParse(req.url.queryParameters['valor'] ?? '');
    if (c == null || c.sitePixChave.trim().isEmpty || c.sitePixNome.trim().isEmpty || c.sitePixCidade.trim().isEmpty) return null;
    if (valor == null || valor <= 0 || valor > Bazar.precoMaximo * 200) throw const FormatException('Valor inválido.');
    return payloadPix(chave: c.sitePixChave, nome: c.sitePixNome, cidade: c.sitePixCidade, valorCentavos: valor, txid: 'BAZAR');
  }

  /// ?edicao=<id>; sem ela, a edição aberta (ou a mais recente).
  String _edicaoRelatorio(Request req) {
    final id = req.url.queryParameters['edicao'];
    if (id != null && id.isNotEmpty) return id;
    final atual = bazar.edicaoAtual() ?? ([...store.listar(Bazar.colEdicoes)]
          ..sort((a, b) => (b['inicio'] as String).compareTo(a['inicio'] as String))).firstOrNull;
    if (atual == null) throw const FormatException('Nenhuma edição do Bazar cadastrada.');
    return atual['id'] as String;
  }

  Future<Response> _pdfRelatorioBazar(Request req) async {
    try {
      final dados = bazar.relatorio(_edicaoRelatorio(req));
      final pdf = await gerarRelatorioBazarPdf(dados, igreja: nomeIgreja, logo: _logoRelatorios, emissao: _agora());
      return Response.ok(pdf, headers: {
        'content-type': 'application/pdf',
        'content-disposition': 'attachment; filename="bazar-${dados['edicao']['inicio']}.pdf"',
        'cache-control': 'private, no-store',
      });
    } on FormatException catch (e) {
      return _erro(409, e.message);
    }
  }

  Future<Response> _pdfPrestacaoBazar(Request req) async {
    try {
      final dados = bazar.prestacaoContas(_edicaoRelatorio(req));
      final pdf = await gerarPrestacaoBazarPdf(dados, igreja: nomeIgreja, logo: _logoRelatorios, emissao: _agora());
      return Response.ok(pdf, headers: {
        'content-type': 'application/pdf',
        'content-disposition': 'attachment; filename="bazar-prestacao-${dados['edicao']['inicio']}.pdf"',
        'cache-control': 'private, no-store',
      });
    } on NaoEncontrado catch (e) {
      return _erro(410, e.message);
    } on FormatException catch (e) {
      return _erro(409, e.message);
    }
  }

  /// Foto do comprovante de um vale (JPG/PNG), guardada com as fotos do Bazar.
  Future<Response> _enviarComprovanteVale(Request req, String id, String vale) async {
    final bytes = await _lerBytes(req, AnexosCasa.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Foto maior que 15 MB.');
    if (Cartazes.tipoImagem(bytes) == null) return _erro(400, 'Envie uma foto JPG ou PNG.');
    try {
      final c = bazar.caixa(id);
      if (!(c['movimentos'] as List).any((m) => m['tipo'] == 'vale' && m['id'] == vale)) {
        return _erro(410, 'Vale não encontrado.');
      }
      final nome = await fotosBazar.salvar(bytes);
      final anterior = await bazar.definirComprovante(id, vale, nome);
      if (anterior != null) await fotosBazar.excluir(anterior);
      return _json({'comprovante': nome});
    } on NaoEncontrado catch (e) {
      return _erro(410, e.message);
    }
  }

  /// Nomes para a escala de voluntários: membros ativos e quem tem acesso ao Bazar.
  /// Só nomes (sem telefone nem ficha), para não abrir o cadastro de membros.
  Response _pessoasBazar(Request _) {
    final nomes = <String>{
      for (final m in _listaMembros()) if (m.ativo) m.nome,
      for (final u in auth.usuarios?.lista ?? const []) if (u.ativo && u.perfil.pode(Permissao.bazar)) u.nome,
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return _json(nomes);
  }

  Future<Response> _enviarFotoBazar(Request req, String id) async {
    final bytes = await _lerBytes(req, AnexosCasa.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Foto maior que 15 MB.');
    if (Cartazes.tipoImagem(bytes) == null) return _erro(400, 'Envie uma foto JPG ou PNG.');
    try {
      bazar.item(id);
      final nome = await fotosBazar.salvar(bytes);
      final anterior = await bazar.definirFoto(id, nome);
      if (anterior != null) await fotosBazar.excluir(anterior);
      return _json({'foto': nome});
    } on NaoEncontrado catch (e) {
      return _erro(410, e.message);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  static const _semPixBazar = 'A chave PIX da igreja não está configurada (Administração › Site › PIX).';

  Response _pixBazar(Request req) {
    try {
      final payload = _payloadPixBazar(req);
      if (payload == null) return _erro(409, _semPixBazar);
      return _json({'copiaECola': payload, 'chave': formatarChavePix(cfg!.sitePixChave), 'nome': cfg!.sitePixNome});
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Response _pngPixBazar(Request req) {
    try {
      final payload = _payloadPixBazar(req);
      if (payload == null) return _erro(409, _semPixBazar);
      return Response.ok(gerarPngQrQuadrado(payload), headers: {'content-type': 'image/png', 'cache-control': 'no-store'});
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Folha de etiquetas: ?ids=a,b,c escolhe os itens; sem ids, os disponíveis ainda sem etiqueta.
  Future<Response> _etiquetasBazar(Request req) async {
    final texto = req.url.queryParameters['ids'];
    final ids = texto == null || texto.isEmpty ? null : texto.split(',');
    if (ids != null && ids.length > 1000) return _erro(400, 'Escolha no máximo 1000 itens.');
    final itens = bazar.itensParaEtiquetas(ids: ids);
    if (itens.isEmpty) return _erro(409, 'Nenhuma etiqueta para imprimir.');
    final edicao = bazar.edicaoAtual();
    final pdf = await gerarEtiquetasPdf([
      for (final i in itens)
        EtiquetaBazar(codigo: i['codigo'] as String, nome: i['nome'] as String, precoCentavos: i['precoCentavos'] as int),
    ], rodape: edicao?['nome'] as String? ?? 'Bazar', igreja: nomeIgreja);
    return Response.ok(pdf, headers: {
      'content-type': 'application/pdf',
      'content-disposition': 'attachment; filename="etiquetas-bazar.pdf"',
      'cache-control': 'private, no-store',
    });
  }

  // ---------- Gestão da Casa ----------

  String _autorCasa(Request req) => Auth.contaDa(req)?.nome ?? 'Equipe';

  Future<Response> _operacaoCasa(Future<Object> Function() executar, {int status = 200}) async {
    try {
      await _patrimonioPronto;
      return _json(await executar(), status: status);
    } on AcessoPatrimonioNegado {
      return _erro(403, 'Você não tem acesso a este bem.');
    } on ArgumentError {
      return _erro(410, 'Bem não encontrado.');
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on StateError catch (e) {
      return _erro(409, e.message);
    }
  }

  Future<Response> _criarTarefaCasa(Request req) async =>
      _operacaoCasa(() async => casaPatrimonio.criar(Auth.contaDa(req)!, await _corpo(req)), status: 201);

  Future<Response> _editarTarefaCasa(Request req, String id) async =>
      _operacaoCasa(() async => casaPatrimonio.editar(Auth.contaDa(req)!, id, await _corpo(req)));

  Future<Response> _concluirTarefaCasa(Request req, String id) async =>
      _operacaoCasa(() async {
        final corpo = await _corpo(req);
        return store.serializarPatrimonio(() => casa.concluir(id, corpo, por: _autorCasa(req)));
      });

  Future<Response> _criarRotinaCasa(Request req) async =>
      _operacaoCasa(() async => casaPatrimonio.criar(Auth.contaDa(req)!, await _corpo(req), rotina: true), status: 201);

  Future<Response> _editarRotinaCasa(Request req, String id) async =>
      _operacaoCasa(() async => casaPatrimonio.editar(Auth.contaDa(req)!, id, await _corpo(req), rotina: true));

  Future<Response> _enviarAnexoCasa(Request req, String id) async {
    final tarefa = casa.tarefa(id);
    if (tarefa == null) return _erro(404, 'Tarefa não encontrada.');
    final atuais = (tarefa['anexos'] as List? ?? const []).cast<String>();
    if (atuais.length >= 10) return _erro(400, 'No máximo 10 anexos por tarefa.');
    final bytes = await _lerBytes(req, AnexosCasa.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Arquivo maior que 15 MB.');
    try {
      final nome = await anexosCasa.salvar(bytes);
      try {
        await store.salvar('gestaoCasa', {...tarefa, 'anexos': [...atuais, nome]});
      } catch (_) {
        await anexosCasa.excluir(nome);
        rethrow;
      }
      return _json({'nome': nome}, status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Response _verAnexoCasa(Request _, String nome) {
    final vinculado = (casa.listar()['tarefas'] as List).any((t) =>
        (t['anexos'] as List? ?? const []).contains(nome));
    final arquivo = vinculado ? anexosCasa.arquivo(nome) : null;
    return arquivo == null ? _erro(404, 'Anexo não encontrado.') : _arquivo(arquivo);
  }

  Future<Response> _excluirAnexoCasa(Request _, String id, String nome) async {
    final tarefa = casa.tarefa(id);
    final atuais = (tarefa?['anexos'] as List? ?? const []).cast<String>();
    if (tarefa == null || !atuais.contains(nome)) return _erro(404, 'Anexo não encontrado.');
    await store.salvar('gestaoCasa', {...tarefa, 'anexos': atuais.where((e) => e != nome).toList()});
    await anexosCasa.excluir(nome);
    return _json({'ok': true});
  }

  // ---------- Atas de reunião ----------

  /// O que a conta vê nas atas: sigilosas pela permissão, e só os ministérios de que a pessoa
  /// participa (pelo cadastro de membro ligado à conta), a não ser com a visão de todos.
  AcessoAtas _acessoAtas(Request req) {
    final c = Auth.contaDa(req);
    if (c == null) return const AcessoAtas();
    if (c.ehPrincipal) return AcessoAtas.total;
    return AcessoAtas(
      sigilosas: c.pode(Permissao.atasSigilosas),
      todos: c.pode(Permissao.atasTodosMinisterios),
      ministerios: atas.ministerios.doMembro(_usuarios?.buscar(c.id)?.membroId),
    );
  }

  /// Ata que a conta pode ver; sigilosa sem permissão responde como inexistente (404).
  Map<String, dynamic>? _ataVisivel(Request req, String id) => atas.ata(id, acesso: _acessoAtas(req));

  Future<Response> _operacaoAta(Future<Map<String, dynamic>> Function() executar, {int status = 200}) async {
    try {
      return _json(await executar(), status: status);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on StateError catch (e) {
      return _erro(409, e.message);
    } on ArgumentError catch (e) {
      return _erro(404, '${e.message}');
    }
  }

  Response _verAta(Request req, String id) {
    final a = _ataVisivel(req, id);
    return a == null ? _erro(404, 'Ata não encontrada.') : _json(a);
  }

  /// GET /api/ministerios — todos os ministérios, com `meu` (a pessoa participa) e `podeAtas`
  /// (pode registrar atas dele). Quantas pessoas e os nomes soltos só para quem cuida do cadastro.
  Response _listarMinisterios(Request req) {
    final conta = Auth.contaDa(req);
    final acesso = _acessoAtas(req);
    final cadastro = conta?.pode(Permissao.ministerios) ?? false;
    return _json({
      'ministerios': [
        for (final m in atas.ministerios.listar())
          {
            'id': m['id'],
            'nome': m['nome'],
            'descricao': m['descricao'] ?? '',
            'fixo': Ministerios.fixos.containsKey(m['id']),
            'meu': acesso.ministerios.contains(m['id']),
            'podeAtas': acesso.podeMinisterio(m['id'] as String),
            if (cadastro) 'pessoas': atas.ministerios.quantas(m),
            if (cadastro) 'atas': store.listar(Atas.colecao).where((a) => a['ministerioId'] == m['id']).length,
            if (cadastro) 'bens': store.listar('patrimonioBens')
                .where((b) => b['ministerioId'] == m['id'] && b['estado'] != 'baixado').length,
            if (cadastro) 'reuniao': m['reuniao'] ?? '',
            if (cadastro) 'cor': m['cor'] ?? '',
            if (cadastro) 'lider': atas.ministerios.liderDe(m),
            if (cadastro && atas.ministerios.liderDe(m) != null)
              'liderNome': store.buscar('membros', atas.ministerios.liderDe(m)!)?['nome'],
            if (cadastro) ...() {
              final grupo = atas.ministerios.grupoLider(m);
              return <String, Object?>{
                'liderMinisterio': grupo?['id'],
                if (grupo != null) 'liderMinisterioNome': grupo['nome'],
                if (grupo != null) 'liderGrupo': atas.ministerios.pessoas(grupo['id'] as String),
                'lidera': [for (final l in atas.ministerios.liderados(m['id'] as String)) l['nome']],
              };
            }(),
          },
      ],
      if (cadastro) 'semCadastro': [
        for (final e in atas.ministerios.semCadastro().entries) {'nome': e.key, 'pessoas': e.value},
      ],
    });
  }

  /// POST /api/ministerios/<id>/pessoas[/remover] {membros: [ids]}
  Future<Response> _vincularMinisterio(Request req, String id, {required bool entrar}) async {
    final corpo = await _corpo(req);
    final ids = corpo['membros'];
    if (ids is! List || ids.any((e) => e is! String)) return _erro(400, 'Envie a lista de pessoas.');
    try {
      return _json(await atas.ministerios.vincular(id, ids.cast<String>(), entrar: entrar));
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on ArgumentError catch (e) {
      return _erro(404, '${e.message}');
    }
  }

  Future<Response> _criarAta(Request req) async => _operacaoAta(() async =>
      atas.criar(await _corpo(req), por: _autorCasa(req), acesso: _acessoAtas(req)), status: 201);

  Future<Response> _editarAta(Request req, String id) async => _operacaoAta(() async =>
      atas.editar(id, await _corpo(req), por: _autorCasa(req), acesso: _acessoAtas(req)));

  Future<Response> _excluirAta(Request req, String id) async {
    try {
      final anexos = await atas.excluir(id, acesso: _acessoAtas(req));
      for (final nome in anexos) {
        await anexosAtas.excluir(nome);
      }
      return _json({'ok': true});
    } on StateError catch (e) {
      return _erro(409, e.message);
    } on ArgumentError catch (e) {
      return _erro(404, '${e.message}');
    }
  }

  /// Pessoas ativas para marcar presença: só id, nome e se há e-mail (o endereço não sai daqui).
  Response _pessoasAtas(Request _) {
    final lista = [
      for (final m in _listaMembros())
        if (m.status.ativo) {'id': m.id, 'nome': m.nome, 'temEmail': (m.email ?? '').trim().isNotEmpty},
    ]..sort((a, b) => (a['nome'] as String).toLowerCase().compareTo((b['nome'] as String).toLowerCase()));
    return _json(lista);
  }

  Future<Uint8List> _gerarPdfAta(Map<String, dynamic> ata) {
    final logo = File(p.join(pastaWeb, 'logo.png'));
    return gerarAtaPdf(ata, igreja: nomeIgreja, logo: logo.existsSync() ? logo.readAsBytesSync() : null, emissao: _agora());
  }

  String _nomePdfAta(Map<String, dynamic> a) => a['numero'] is int
      ? 'ata-${a['tipo']}-${a['ano']}-${a['numero'].toString().padLeft(3, '0')}.pdf'
      : 'ata-${a['tipo']}-${a['data']}.pdf';

  Future<Response> _pdfAta(Request req, String id) async {
    final a = _ataVisivel(req, id);
    if (a == null) return _erro(404, 'Ata não encontrada.');
    return Response.ok(await _gerarPdfAta(a), headers: {
      'content-type': 'application/pdf',
      'content-disposition': 'attachment; filename="${_nomePdfAta(a)}"',
      'cache-control': 'private, no-store',
    });
  }

  static final _emailValido = RegExp(r'^[^@\s,;<>"]+@[^@\s,;<>"]+\.[^@\s,;<>"]+$');

  /// POST {incluirPresentes, outros: [e-mails], mensagem, confirmarSigilo}
  /// Os e-mails dos presentes saem do cadastro de membros, no servidor.
  Future<Response> _emailAta(Request req, String id) async {
    final a = _ataVisivel(req, id);
    if (a == null) return _erro(404, 'Ata não encontrada.');
    if (a['status'] == 'rascunho') return _erro(409, 'Finalize a ata antes de enviar.');
    final enviar = enviarAta ??
        (cfg?.smtpConfigurado == true
            ? (EmailAta e) => enviarEmailAta(cfg!, e, arquivoLogo: p.join(pastaWeb, 'logo.png'))
            : null);
    if (enviar == null) return _erro(400, 'Configure o envio de e-mails (SMTP) em /admin primeiro.');
    final corpo = await _corpo(req);
    if (a['sigilosa'] == true && corpo['confirmarSigilo'] != true) {
      return _erro(409, 'Ata sigilosa: confirme que os destinatários podem recebê-la.');
    }
    final outros = corpo['outros'] ?? const [];
    final mensagem = corpo['mensagem'] ?? '';
    if (outros is! List || outros.length > 30 || outros.any((e) => e is! String || !_emailValido.hasMatch(e.trim()))) {
      return _erro(400, 'Confira os e-mails informados.');
    }
    if (mensagem is! String || mensagem.length > 2000) return _erro(400, 'Recado longo demais.');
    final destinatarios = <String>{for (final e in outros.cast<String>()) e.trim().toLowerCase()};
    if (corpo['incluirPresentes'] == true) {
      final membros = {for (final m in _listaMembros()) m.id: m};
      for (final pessoa in (a['presentes'] as List? ?? const []).cast<Map>()) {
        final email = membros[pessoa['membroId']]?.email?.trim() ?? '';
        if (_emailValido.hasMatch(email)) destinatarios.add(email.toLowerCase());
      }
    }
    if (destinatarios.isEmpty) return _erro(400, 'Nenhum destinatário com e-mail.');
    final situacao = a['status'] == 'aprovada'
        ? 'aprovada em ${_dataCurtaAta(a['aprovadaEm'] as String)}'
        : Atas.formal(a) ? 'aguardando aprovação' : 'finalizada';
    final autor = _autorCasa(req);
    try {
      await enviar(EmailAta(
        destinatarios: destinatarios.toList(),
        titulo: Atas.titulo(a),
        dataReuniao: _dataCurtaAta(a['data'] as String),
        situacao: situacao,
        pdf: await _gerarPdfAta(a),
        nomePdf: _nomePdfAta(a),
        mensagem: mensagem.trim(),
        remetente: autor,
      )).timeout(const Duration(seconds: 30));
    } catch (e) {
      stderr.writeln('Falha ao enviar ata $id por e-mail: ${e.runtimeType}');
      return _erro(502, 'Não foi possível enviar o e-mail. Confira o SMTP em /admin.');
    }
    await atas.anotarEnvio(id, destinatarios.length, autor);
    return _json({'ok': true, 'destinatarios': destinatarios.length});
  }

  static String _dataCurtaAta(String iso) =>
      iso.length < 10 ? iso : '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

  Future<Response> _enviarAnexoAta(Request req, String id) async {
    final a = _ataVisivel(req, id);
    if (a == null) return _erro(404, 'Ata não encontrada.');
    final atuais = (a['anexos'] as List? ?? const []).cast<String>();
    if (atuais.length >= Atas.maximoAnexos) return _erro(400, 'No máximo ${Atas.maximoAnexos} anexos por ata.');
    final bytes = await _lerBytes(req, AnexosCasa.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Arquivo maior que 15 MB.');
    try {
      final nome = await anexosAtas.salvar(bytes);
      try {
        final atual = store.buscar(Atas.colecao, id)!;
        await store.salvar(Atas.colecao, {...atual,
          'anexos': [...(atual['anexos'] as List? ?? const []).cast<String>(), nome],
          'historico': [...atual['historico'] as List,
            {'acao': 'anexo incluído', 'em': _agora().toIso8601String(), 'por': _autorCasa(req)}]});
      } catch (_) {
        await anexosAtas.excluir(nome);
        rethrow;
      }
      return _json({'nome': nome}, status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// O anexo só sai para quem pode ver a ata a que ele pertence.
  Response _verAnexoAta(Request req, String nome) {
    final vinculado = atas.listar(acesso: _acessoAtas(req))
        .any((a) => (a['anexos'] as List? ?? const []).contains(nome));
    final arquivo = vinculado ? anexosAtas.arquivo(nome) : null;
    return arquivo == null ? _erro(404, 'Anexo não encontrado.') : _arquivo(arquivo);
  }

  Future<Response> _excluirAnexoAta(Request req, String id, String nome) async {
    final a = _ataVisivel(req, id);
    final atuais = (a?['anexos'] as List? ?? const []).cast<String>();
    if (a == null || !atuais.contains(nome)) return _erro(404, 'Anexo não encontrado.');
    if (a['status'] == 'aprovada') return _erro(409, 'Ata aprovada: os anexos não podem ser removidos.');
    await store.salvar(Atas.colecao, {...a, 'anexos': atuais.where((e) => e != nome).toList(),
      'historico': [...a['historico'] as List,
        {'acao': 'anexo removido', 'em': _agora().toIso8601String(), 'por': _autorCasa(req)}]});
    await anexosAtas.excluir(nome);
    return _json({'ok': true});
  }

  // ---------- Membros ----------

  /// Membros normalizados: documentos antigos (só nome/dia/mês/ativo) ganham status.
  List<Membro> _listaMembros() => store.listar('membros').map(Membro.fromJson).toList();

  static const _camposCadastro = {
    'nome',
    'dia',
    'mes',
    'ano',
    'sexo',
    'estadoCivil',
    'dataCasamento',
    'conjugeNome',
    'casamentoAutorizado',
    'cpf',
    'rg',
    'telefone',
    'whatsapp',
    'email',
    'cep',
    'rua',
    'numero',
    'complemento',
    'bairro',
    'cidade',
    'estado',
    'dataChegada',
    'dataBatismo',
    'dataMembresia',
    'ministerios',
    'funcao',
    'comoConheceu',
    'emergenciaNome',
    'emergenciaTelefone',
    'emergenciaVinculo',
  };

  Future<Response> _novoCadastroPublico(Request req) async {
    final bytes = await _lerBytes(req, 20 * 1024);
    if (bytes == null) return _erro(413, 'Cadastro muito grande.');
    final corpo =
        Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
    if ((corpo['website'] as String? ?? '').isNotEmpty)
      return _json({'ok': true}, status: 201);
    if (!_limiteCadastros.permitir(_ip(req)))
      return _erro(429, 'Aguarde alguns minutos antes de enviar novamente.');
    if (corpo['autorizo'] != true)
      return _erro(400, 'Leia e aceite o termo de uso dos dados.');
    final hojeCadastro = _agora();
    // Só campos conhecidos, com valores de listas fechadas e textos limpos.
    final limpo = limparCadastroPublico(corpo, hojeCadastro);
    if (limpo.erro != null) return _erro(400, limpo.erro!);
    final dados = limpo.dados;
    if (!dados.containsKey('telefone') &&
        !dados.containsKey('whatsapp') &&
        !dados.containsKey('email'))
      return _erro(400, 'Informe telefone, WhatsApp ou e-mail.');
    final aniversarioBruto = corpo['aniversario'];
    final aniversario =
        aniversarioBruto is String ? aniversarioBruto.trim() : '';
    if (aniversario.isEmpty) return _erro(400, 'Informe a data de nascimento.');
    final nascimento = Membro.dataDe(aniversario);
    if (nascimento == null || !Membro.dataIsoValida(nascimento))
      return _erro(400, 'Data de nascimento inválida.');
    final partes = nascimento.split('-').map(int.parse).toList();
    if (DateTime(partes[0], partes[1], partes[2]).isAfter(hojeCadastro))
      return _erro(400, 'A data de nascimento não pode estar no futuro.');
    dados
      ..['ano'] = partes[0]
      ..['mes'] = partes[1]
      ..['dia'] = partes[2];
    final responsavelBruto = corpo['responsavel'];
    final responsavel =
        responsavelBruto is String ? limparTexto(responsavelBruto) : '';
    if (responsavel.isNotEmpty && !nomeDePessoaValido(responsavel))
      return _erro(400, 'Nome do responsável inválido.');
    final maiorDeIdade =
        !DateTime(partes[0] + 18, partes[1], partes[2]).isAfter(hojeCadastro);
    if (!maiorDeIdade && responsavel.isEmpty) {
      return _erro(400, 'Informe o responsável pelo menor de idade.');
    }
    if (responsavel.length > 100)
      return _erro(400, 'Nome do responsável muito longo.');
    final lista = corpo['familiares'] ?? const [];
    if (lista is! List || lista.length > 10)
      return _erro(400, 'Informe no máximo 10 familiares.');
    final familiares = <Map<String, String>>[];
    for (final item in lista) {
      if (item is! Map ||
          item['nome'] is! String ||
          item['parentesco'] is! String)
        return _erro(400, 'Familiar inválido.');
      final nome = limparTexto(item['nome'] as String);
      final parentesco = item['parentesco'] as String;
      if (!nomeDePessoaValido(nome) ||
          !{'conjuge', 'pai', 'mae', 'filho', 'outro'}.contains(parentesco)) {
        return _erro(400, 'Familiar inválido.');
      }
      familiares.add({'nome': nome, 'parentesco': parentesco});
    }
    // O nome livre também entra na revisão de vínculos, sem criar uma ficha.
    final nomeConjuge = dados['conjugeNome'] as String?;
    if (nomeConjuge != null && !familiares.any((f) => f['parentesco'] == 'conjuge')) {
      if (familiares.length >= 10) return _erro(400, 'Informe no máximo 10 familiares, incluindo o cônjuge.');
      familiares.add({'nome': nomeConjuge, 'parentesco': 'conjuge'});
    }
    final id = novoId();
    final candidato =
        Membro.fromJson({...dados, 'id': id, 'status': 'visitante'});
    final erro = _validarMembro(candidato);
    if (erro != null) return _erro(400, erro);
    for (final telefone in [candidato.telefone, candidato.whatsapp]) {
      if (telefone != null && (Membro.soDigitos(telefone)?.length ?? 0) < 10) {
        return _erro(400, 'Informe um telefone com DDD válido.');
      }
    }
    final contatoNovo = (Membro.soDigitos(candidato.telefone) ??
        Membro.soDigitos(candidato.whatsapp) ??
        candidato.email?.toLowerCase());
    if (store.listar('solicitacoesMembros').any((s) {
      if (s['estado'] != 'pendente' && s['estado'] != 'processando')
        return false;
      final outro = Membro.fromJson({
        ...Map<String, dynamic>.from(s['dados'] as Map),
        'id': s['id'],
        'status': 'visitante'
      });
      return _nomeComparavel(outro.nome) == _nomeComparavel(candidato.nome) &&
          outro.ano == candidato.ano &&
          outro.mes == candidato.mes &&
          outro.dia == candidato.dia &&
          contatoNovo != null &&
          [
            Membro.soDigitos(outro.telefone),
            Membro.soDigitos(outro.whatsapp),
            outro.email?.toLowerCase()
          ].contains(contatoNovo);
    }))
      return _erro(409,
          'Já recebemos uma solicitação com estes dados. Fale com a secretaria.');
    // Nunca cria membro, visita ou vínculo antes da aprovação.
    final chave = novoTokenLgpd();
    await store.salvar('solicitacoesMembros', {
      'id': id,
      'estado': 'pendente',
      'dados': dados,
      'familiares': familiares,
      'consentimento': {
        'em': _agora().toUtc().toIso8601String(),
        'versaoTermo': _termo.versao,
        ..._origem(req),
        if (responsavel.isNotEmpty) 'responsavel': responsavel,
      },
      'chaveFotoHash': hashTokenLgpd(chave),
      'criadoEm': _agora().toIso8601String(),
    });
    // Sem esperar o SMTP: a pessoa não fica parada na tela se o e-mail demorar.
    unawaited(_avisarCadastro(id, ResumoCadastro.de(dados,
        recebidoEm: _agora(), familiares: familiares.length, menor: !maiorDeIdade)));
    return _json({'ok': true, 'id': id, 'chaveFoto': chave}, status: 201);
  }

  String get _urlRevisarCadastros =>
      '${cfg?.urlBase ?? urlOracao.replaceFirst(RegExp(r'/oracao$'), '')}/painel?aba=membros';

  /// Quem manda o aviso: o substituto dos testes ou o SMTP, se estiver configurado.
  Future<void> Function(ResumoCadastro, String)? get _enviadorCadastro =>
      enviarAvisoCadastro ??
      (cfg?.avisoCadastroConfigurado == true
          ? (ResumoCadastro r, String url) =>
              enviarEmailCadastro(cfg!, r, urlRevisar: url, arquivoLogo: p.join(pastaWeb, 'logo.png'))
          : null);

  /// Manda o aviso de ficha nova e grava na solicitação se o e-mail saiu.
  Future<void> _avisarCadastro(String id, ResumoCadastro resumo) async {
    final enviar = _enviadorCadastro;
    if (enviar == null) return;
    var resultado = 'enviado';
    try {
      await enviar(resumo, _urlRevisarCadastros).timeout(const Duration(seconds: 20));
    } catch (e) {
      stderr.writeln('Falha ao enviar aviso de cadastro $id: ${e.runtimeType}');
      resultado = 'falhou';
    }
    final atual = store.buscar('solicitacoesMembros', id);
    if (atual != null) await store.salvar('solicitacoesMembros', {...atual, 'avisoEmail': resultado});
  }

  /// Manda um aviso de exemplo (dados fictícios) para conferir o visual e o destinatário.
  Future<Response> _adminTestarEmailCadastro(Request _) async {
    final enviar = _enviadorCadastro;
    if (enviar == null) return _erro(400, 'Configure o SMTP primeiro.');
    final exemplo = ResumoCadastro(
      nome: 'Maria Exemplo da Silva',
      recebidoEm: _agora(),
      whatsapp: '11912345678',
      email: 'maria.exemplo@exemplo.com',
      cidade: 'Centro, São Paulo, SP',
      familiares: 2,
      exemplo: true,
    );
    try {
      await enviar(exemplo, _urlRevisarCadastros).timeout(const Duration(seconds: 20));
      return _json({'ok': true, 'para': cfg?.destinatarioCadastros});
    } catch (e) {
      stderr.writeln('Falha no teste do aviso de cadastro: ${e.runtimeType}');
      return _erro(502, 'Não foi possível enviar. Confira os dados do SMTP e a conexão do servidor.');
    }
  }

  Future<Response> _fotoCadastroPublico(Request req, String id) async {
    final doc = store.buscar('solicitacoesMembros', id);
    final chave = req.headers['x-chave-foto'] ?? '';
    if (doc == null ||
        doc['estado'] != 'pendente' ||
        chave.isEmpty ||
        !iguaisSeguro(
            hashTokenLgpd(chave), doc['chaveFotoHash'] as String? ?? '')) {
      return _erro(404, 'Solicitação não encontrada.');
    }
    if (!_limiteCadastros.permitir(_ip(req)))
      return _erro(429, 'Aguarde alguns minutos.');
    final bytes = await _lerBytes(req, FotosMembros.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Foto maior que 15 MB.');
    final anterior = doc['foto'] as String?;
    final salva = await fotosMembros.salvar(bytes);
    try {
      await store
          .salvar('solicitacoesMembros', {...doc, 'foto': salva.arquivo});
    } catch (_) {
      await _apagarFotoMembro(salva.arquivo);
      rethrow;
    }
    if (anterior != null) await _apagarFotoMembro(anterior);
    return _json({'ok': true});
  }

  Response _listarSolicitacoesMembros(Request _) => _json([
        for (final doc in store.listar('solicitacoesMembros'))
          {
            for (final e in doc.entries)
              if (e.key != 'chaveFotoHash') e.key: e.value,
            if (doc['estado'] == 'pendente')
              'possiveisMembros': [
                for (final m in _listaMembros())
                  if (_possivelDuplicado(
                      m, Map<String, dynamic>.from(doc['dados'] as Map)))
                    {'id': m.id, 'nome': m.nome, 'status': m.status.name},
              ],
          },
      ]);

  bool _possivelDuplicado(Membro membro, Map<String, dynamic> dados) {
    if (_nomeComparavel(membro.nome) ==
        _nomeComparavel(dados['nome'] as String)) return true;
    final cpf = Membro.soDigitos(dados['cpf'] as String?);
    if (cpf != null && membro.cpf == cpf) return true;
    final telefone =
        Membro.soDigitos((dados['telefone'] ?? dados['whatsapp']) as String?);
    return telefone != null &&
        telefone.length >= 10 &&
        [membro.telefone, membro.whatsapp]
            .any((v) => Membro.soDigitos(v) == telefone);
  }

  Response _fotoSolicitacaoMembro(Request _, String id) {
    final doc = store.buscar('solicitacoesMembros', id);
    final f = fotosMembros.arquivo(doc?['foto'] as String? ?? '');
    return f == null ? _erro(404, 'Foto não encontrada.') : _arquivo(f);
  }

  Future<Response> _aprovarSolicitacaoMembro(Request req, String id) async {
    if (!_aprovacoesEmCurso.add(id))
      return _erro(409, 'Aprovação em andamento.');
    try {
      final doc = store.buscar('solicitacoesMembros', id);
      if (doc == null) return _erro(404, 'Solicitação não encontrada.');
      if (doc['estado'] != 'pendente' && doc['estado'] != 'processando')
        return _erro(409, 'Solicitação já analisada.');
      final corpo = await _corpo(req);
      if (!{'membro', 'congregado'}.contains(corpo['status']))
        return _erro(400, 'Escolha Membro ou Congregado.');
      final alvoId =
          corpo['membroId'] as String? ?? (doc['alvoId'] as String? ?? id);
      if (doc['estado'] == 'processando' && alvoId != doc['alvoId'])
        return _erro(409, 'Aprovação em andamento para outra ficha.');
      final base = store.buscar('membros', alvoId);
      if (corpo['membroId'] != null && base == null)
        return _erro(400, 'Pessoa não encontrada.');
      final enviados = Map<String, dynamic>.from(doc['dados'] as Map);
      final revisados = corpo['dados'] is Map
          ? Map<String, dynamic>.from(corpo['dados'] as Map)
          : <String, dynamic>{};
      if (revisados.keys.any((k) => !_camposCadastro.contains(k)))
        return _erro(400, 'Campo não permitido na revisão.');
      // No cadastro existente, só completa o que faltava; ajustes explícitos da secretaria prevalecem.
      final alteracoes = <String, dynamic>{};
      for (final e in enviados.entries) {
        if (base == null || base[e.key] == null || base[e.key] == '')
          alteracoes[e.key] = e.value;
      }
      alteracoes.addAll(revisados);
      final conjuge = corpo['conjugeId'];
      final pais = corpo['paisIds'] ?? const [];
      final familia = corpo['familia'] ?? const [];
      if (conjuge != null && conjuge is! String ||
          pais is! List ||
          pais.any((e) => e is! String)) {
        return _erro(400, 'Vínculos inválidos.');
      }
      if (familia is! List || familia.length > 10)
        return _erro(400, 'Vínculos inválidos.');
      final filhos = <String>[];
      final paisConfirmados = <String>[];
      String? conjugeConfirmado;
      for (final f in familia) {
        if (f is! Map || f['membroId'] is! String || f['parentesco'] is! String)
          return _erro(400, 'Vínculos inválidos.');
        final familiarId = f['membroId'] as String;
        if (familiarId == alvoId || store.buscar('membros', familiarId) == null)
          return _erro(400, 'Familiar não encontrado.');
        switch (f['parentesco']) {
          case 'conjuge':
            if (conjugeConfirmado != null)
              return _erro(400, 'Escolha somente um cônjuge.');
            conjugeConfirmado = familiarId;
          case 'pai' || 'mae':
            paisConfirmados.add(familiarId);
          case 'filho':
            filhos.add(familiarId);
          case 'outro':
            return _erro(400, 'O vínculo "outro" não é representado no cadastro. Deixe sem vínculo.');
          default:
            return _erro(400, 'Parentesco inválido.');
        }
      }
      if (paisConfirmados.toSet().length > 2 ||
          paisConfirmados.length != paisConfirmados.toSet().length ||
          filhos.length != filhos.toSet().length)
        return _erro(400, 'Vínculos repetidos ou em excesso.');
      for (final filhoId in filhos) {
        final atuais =
            (store.buscar('membros', filhoId)!['paisIds'] as List? ?? const [])
                .cast<String>();
        if (!atuais.contains(alvoId) && atuais.length >= 2)
          return _erro(400, 'O filho já tem dois pais vinculados.');
      }
      if (conjuge != null) alteracoes['conjugeId'] = conjuge;
      if (pais.isNotEmpty) alteracoes['paisIds'] = pais;
      if (conjugeConfirmado != null)
        alteracoes['conjugeId'] = conjugeConfirmado;
      if (paisConfirmados.isNotEmpty) alteracoes['paisIds'] = paisConfirmados;
      alteracoes['status'] = corpo['status'];
      final consentimento =
          Map<String, dynamic>.from(doc['consentimento'] as Map);
      if (base?['consentimentoEm'] == null) {
        alteracoes['consentimentoEm'] =
            (consentimento['em'] as String).substring(0, 10);
      }
      final casamentoFinal = Membro.fromJson({...?base, ...alteracoes, 'id': alvoId});
      final nomeConjugeFinal = casamentoFinal.conjugeId == null ? casamentoFinal.conjugeNome
          : store.buscar('membros', casamentoFinal.conjugeId!)?['nome'] as String?;
      final aceiteCasamentoPublico = enviados['casamentoAutorizado'] == true &&
          casamentoFinal.dataCasamento == enviados['dataCasamento'] &&
          _nomeComparavel(nomeConjugeFinal ?? '') == _nomeComparavel(enviados['conjugeNome'] as String? ?? '');
      if (alteracoes['casamentoAutorizado'] == true && !aceiteCasamentoPublico && revisados['casamentoAutorizado'] != true) {
        // O aceite não pode ser transferido silenciosamente para outro casal/data.
        alteracoes.remove('casamentoAutorizado');
      }
      final membro = _montarMembro(
          alteracoes..remove('consentimentoEm'), base ?? {}, alvoId,
          por: Auth.contaDa(req)?.nome);
      final atualizado = membro.toJson();
      if (alteracoes['casamentoAutorizado'] == true && aceiteCasamentoPublico) {
        atualizado['casamentoConsentimento'] = {
          ...membro.casamentoConsentimento!, 'via': 'autocadastro', 'solicitacaoId': id,
          'aceiteEm': consentimento['em'],
        };
      }
      if (base?['consentimentoEm'] == null) {
        atualizado['consentimentoEm'] =
            (consentimento['em'] as String).substring(0, 10);
        atualizado['consentimentoVia'] = ViaConsentimento.autocadastro;
        atualizado['consentimentoRegistro'] = consentimento;
      }
      if (doc['foto'] != null && (base == null || base['foto'] == null))
        atualizado['foto'] = doc['foto'];
      if (doc['estado'] == 'pendente') {
        await store.salvar('solicitacoesMembros',
            {...doc, 'estado': 'processando', 'alvoId': alvoId});
      }
      await store.salvar('membros', atualizado);
      await _sincronizarConjuge(base == null ? null : Membro.fromJson(base),
          Membro.fromJson(atualizado));
      for (final filhoId in filhos) {
        final filho = store.buscar('membros', filhoId)!;
        final atuais = (filho['paisIds'] as List? ?? const []).cast<String>();
        if (!atuais.contains(alvoId)) {
          await store.salvar('membros', {
            ...filho,
            'paisIds': [...atuais, alvoId]
          });
        }
      }
      await store.salvar(
          'solicitacoesMembros',
          {
            ...doc,
            'estado': 'aprovada',
            'alvoId': alvoId,
            'aprovadaEm': _agora().toIso8601String(),
            'analisadaPor': Auth.contaDa(req)?.nome,
          }..remove('chaveFotoHash'));
      return _json(_membroParaPainel(atualizado));
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } finally {
      _aprovacoesEmCurso.remove(id);
    }
  }

  Future<Response> _rejeitarSolicitacaoMembro(Request req, String id) async {
    if (_aprovacoesEmCurso.contains(id)) return _erro(409, 'Aprovação em andamento.');
    final doc = store.buscar('solicitacoesMembros', id);
    if (doc == null) return _erro(404, 'Solicitação não encontrada.');
    if (doc['estado'] != 'pendente')
      return _erro(409, 'Solicitação já analisada.');
    final motivo = ((await _corpo(req))['motivo'] as String? ?? '').trim();
    if (motivo.length > 300) return _erro(400, 'Motivo muito longo.');
    await store.salvar(
        'solicitacoesMembros',
        {
          ...doc,
          'estado': 'rejeitada',
          'motivo': motivo,
          'analisadaPor': Auth.contaDa(req)?.nome,
          'analisadaEm': _agora().toIso8601String(),
        }..remove('chaveFotoHash'));
    return _json({'ok': true});
  }

  Future<Response> _excluirSolicitacaoMembro(Request _, String id) async {
    if (_aprovacoesEmCurso.contains(id)) return _erro(409, 'Aprovação em andamento.');
    final doc = store.buscar('solicitacoesMembros', id);
    if (doc == null) return _erro(404, 'Solicitação não encontrada.');
    if (doc['estado'] == 'pendente' || doc['estado'] == 'processando')
      return _erro(409, 'Analise a solicitação antes de excluir.');
    await store.excluir('solicitacoesMembros', id);
    if (doc['foto'] is String &&
        (doc['estado'] == 'rejeitada' ||
            store.buscar('membros', doc['alvoId'] as String? ?? '')?['foto'] !=
                doc['foto'])) {
      await _apagarFotoMembro(doc['foto'] as String);
    }
    return _json({'ok': true});
  }


  /// O que o painel recebe: sem o hash do link de autorização, só até quando ele vale.
  Map<String, dynamic> _membroParaPainel(Map<String, dynamic> doc) {
    final convite = doc['conviteLgpd'] as Map?;
    final expira = DateTime.tryParse(convite?['expiraEm'] as String? ?? '');
    return {
      for (final e in doc.entries)
        if (e.key != 'conviteLgpd') e.key: e.value,
      if (expira != null && expira.isAfter(_agora())) 'linkLgpdValidoAte': expira.toIso8601String(),
    };
  }

  /// Valida o corpo e monta o membro pronto para gravar. [base] é o documento atual
  /// (edição) ou vazio (criação). Lança [FormatException] com a mensagem para o painel.
  Membro _montarMembro(Map<String, dynamic> corpo, Map<String, dynamic> base, String id, {String? por}) {
    if (corpo.containsKey('status') && StatusMembro.porNome(corpo['status'] as String?) == null) {
      throw const FormatException('Status inválido.');
    }
    for (final campo in ['dataChegada', 'dataBatismo', 'dataMembresia', 'consentimentoEm', 'dataCasamento']) {
      final v = corpo[campo];
      if (campo == 'dataCasamento' && v != null && v is! String) throw const FormatException('Data de casamento inválida.');
      if (v is String && v.trim().isNotEmpty && Membro.dataDe(v) == null) {
        throw FormatException('Data inválida em "$campo": use dd/mm/aaaa.');
      }
    }
    final anterior = base.isEmpty ? null : Membro.fromJson(base);
    // Foto (rotas próprias), histórico, datas de controle e a prova da LGPD são do servidor, não do corpo.
    final editavel = {...corpo}
      ..remove('foto')
      ..remove('historicoStatus')
      ..remove('criadoEm')
      ..remove('atualizadoEm')
      ..remove('consentimentoVia')
      ..remove('consentimentoRegistro')
      ..remove('termoAssinado')
      ..remove('consentimentoRevogado')
      ..remove('casamentoConsentimento')
      ..remove('conviteLgpd');
    if (corpo.containsKey('casamentoAutorizado') && corpo['casamentoAutorizado'] is! bool) {
      throw const FormatException('A autorização do casal deve ser verdadeiro ou falso.');
    }
    if (corpo['conjugeNome'] != null && corpo['conjugeNome'] is! String) {
      throw const FormatException('Nome do cônjuge inválido.');
    }
    // Data da autorização digitada pela secretaria: vale como registro manual, com quem digitou.
    if (editavel.containsKey('consentimentoEm')) {
      final nova = Membro.dataDe(editavel['consentimentoEm']);
      if (nova != anterior?.consentimentoEm) {
        final via = anterior?.consentimentoVia;
        if (anterior?.consentimentoEm != null && via != null && via != ViaConsentimento.manual) {
          throw const FormatException(
              'Esta autorização foi dada pela própria pessoa (link, termo assinado ou recepção) e não pode ser editada. '
              'Para desfazer, use "Registrar revogação" na ficha.');
        }
        if (nova != null && !Membro.dataIsoValida(nova)) {
          throw const FormatException('Data da autorização inválida: não pode ser no futuro.');
        }
        editavel['consentimentoVia'] = nova == null ? null : ViaConsentimento.manual;
        editavel['consentimentoRegistro'] = nova == null
            ? null
            : {'em': _agora().toUtc().toIso8601String(), if (por != null) 'por': por, 'versaoTermo': _termo.versao};
      }
    }
    final m = Membro.fromJson({...base, ...editavel, 'id': id});
    if (m.conjugeId != null) m.conjugeNome = null;
    var herdouCasamento = false;
    final novoVinculo = m.conjugeId != null && m.conjugeId != anterior?.conjugeId;
    final nomeParceiro = novoVinculo ? (store.buscar('membros', m.conjugeId!)?['nome'] as String?) : null;
    final mesmoConjugeCadastrado = novoVinculo && anterior?.conjugeId == null && anterior?.conjugeNome != null &&
        _nomeComparavel(anterior!.conjugeNome!) == _nomeComparavel(nomeParceiro ?? '');
    if (mesmoConjugeCadastrado && m.dataCasamento == null) m.dataCasamento = anterior.dataCasamento;
    if (novoVinculo && m.dataCasamento == null) {
      final docParceiro = store.buscar('membros', m.conjugeId!);
      final parceiro = docParceiro == null ? null : Membro.fromJson(docParceiro);
      if (parceiro?.dataCasamento != null) {
        final mesmoCasal = (parceiro!.conjugeId == null &&
                _nomeComparavel(parceiro.conjugeNome ?? '') == _nomeComparavel(m.nome)) || parceiro.conjugeId == id;
        if (!mesmoCasal || anterior?.dataCasamento != null) {
          throw const FormatException('O cônjuge já tem um casamento registrado. Confira a data e o casal antes de vincular.');
        }
        // A ficha nova apenas completa o cadastro de quem já estava identificado
        // pelo nome: preserva o casamento e o aceite desse mesmo casal.
        m.dataCasamento = parceiro.dataCasamento;
        m.casamentoAutorizado = parceiro.casamentoAutorizado;
        m.casamentoConsentimento = parceiro.casamentoConsentimento;
        herdouCasamento = true;
      }
    }
    final mudouConjuge = anterior != null && !mesmoConjugeCadastrado &&
        (m.conjugeId != anterior.conjugeId || m.conjugeNome != anterior.conjugeNome);
    if (!herdouCasamento && mudouConjuge && corpo['casamentoAutorizado'] != true &&
        (!corpo.containsKey('dataCasamento') || m.dataCasamento == anterior.dataCasamento)) m.dataCasamento = null;
    if (!herdouCasamento && (mudouConjuge || m.dataCasamento != anterior?.dataCasamento) && corpo['casamentoAutorizado'] != true) {
      m.casamentoAutorizado = false;
    }
    if (!m.casamentoAutorizado) {
      m.casamentoConsentimento = null;
    } else if (!herdouCasamento && corpo['casamentoAutorizado'] == true) {
      m.casamentoConsentimento = {'em': _agora().toUtc().toIso8601String(), 'por': por ?? 'Secretaria', 'via': 'manual'};
    }
    if (m.dataCasamento != null && (m.dataCasamento!.compareTo('1900-01-01') < 0 || m.dataCasamento!.compareTo(diaIso(_agora())) > 0)) {
      throw const FormatException('Data de casamento inválida: não pode estar no futuro.');
    }
    final erro = _validarMembro(m);
    if (erro != null) throw FormatException(erro);
    if (m.conjugeId != null && store.buscar('membros', m.conjugeId!) == null) {
      throw const FormatException('Cônjuge não encontrado (foi excluído?).');
    }
    for (final paisId in m.paisIds) {
      if (store.buscar('membros', paisId) == null) {
        throw const FormatException('Vínculo de pais não encontrado (foi excluído?).');
      }
    }
    // Mudança de status entra no histórico.
    final historico = [...?anterior?.historicoStatus];
    if (anterior == null || m.status != anterior.status) {
      historico.add(MudancaStatus(m.status, _agora()));
    }
    final agora = _agora();
    return Membro.fromJson({
      ...m.toJson(),
      'historicoStatus': [for (final h in historico) h.toJson()],
      'criadoEm': anterior?.criadoEm?.toIso8601String() ?? agora.toIso8601String(),
      'atualizadoEm': agora.toIso8601String(),
    });
  }

  Future<Response> _criarMembro(Request req) async {
    try {
      final m = _montarMembro(await _corpo(req), {}, novoId(), por: Auth.contaDa(req)?.nome);
      await store.salvar('membros', m.toJson());
      await _sincronizarConjuge(null, m);
      return _json(_membroParaPainel(m.toJson()), status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _atualizarMembro(Request req, String id) async {
    final atual = store.buscar('membros', id);
    if (atual == null) return _erro(404, 'Membro não encontrado.');
    try {
      final m = _montarMembro(await _corpo(req), atual, id, por: Auth.contaDa(req)?.nome);
      await store.salvar('membros', m.toJson());
      await _sincronizarConjuge(Membro.fromJson(atual), m);
      return _json(_membroParaPainel(m.toJson()));
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Mantém o vínculo de cônjuge nos dois lados (o painel edita um lado de cada vez).
  Future<void> _sincronizarConjuge(Membro? anterior, Membro novo) async {
    final docs = <Map<String, dynamic>>[];
    final idAntigo = anterior?.conjugeId;
    if (idAntigo != null && idAntigo != novo.conjugeId && idAntigo != novo.id) {
      final doc = store.buscar('membros', idAntigo);
      if (doc != null && doc['conjugeId'] == novo.id) {
        docs.add(_semVinculoCasamento(doc));
      }
    }
    final idNovo = novo.conjugeId;
    if (idNovo != null && idNovo != novo.id) {
      final doc = store.buscar('membros', idNovo);
      if (doc != null) {
        // O novo cônjuge era casado com outra pessoa no cadastro: desfaz o vínculo antigo
        // (o painel pede confirmação antes), senão essa pessoa continuaria apontando para ele.
        final outroId = doc['conjugeId'] as String?;
        if (outroId != null && outroId != idAntigo && outroId != novo.id) {
          final outro = store.buscar('membros', outroId);
          if (outro != null && outro['conjugeId'] == idNovo) docs.add(_semVinculoCasamento(outro));
        }
        final parceiro = {...doc, 'conjugeId': novo.id, 'dataCasamento': novo.dataCasamento,
          'casamentoAutorizado': novo.casamentoAutorizado, 'casamentoConsentimento': novo.casamentoConsentimento}
          ..remove('conjugeNome');
        docs.add(Membro.fromJson(parceiro).toJson());
      }
    }
    if (docs.isNotEmpty) await store.salvarVarios('membros', docs);
  }

  static Map<String, dynamic> _semVinculoCasamento(Map<String, dynamic> doc) => {...doc}
    ..remove('conjugeId')
    ..remove('conjugeNome')
    ..remove('dataCasamento')
    ..remove('casamentoAutorizado')
    ..remove('casamentoConsentimento');

  Future<Response> _excluirMembro(Request req, String id) => store.serializarCasais(() async {
    final atual = store.buscar('membros', id);
    if (atual == null) return _erro(404, 'Membro não encontrado.');
    final m = Membro.fromJson(atual);
    // Falha de limpeza deve impedir a exclusão, para ser possível repeti-la.
    await _limparMembroCasais(id);
    // Limpa os vínculos nos outros membros (cônjuge e filhos que apontam para este).
    final docs = <Map<String, dynamic>>[];
    if (m.conjugeId != null) {
      final doc = store.buscar('membros', m.conjugeId!);
      if (doc != null && doc['conjugeId'] == id) docs.add(_semVinculoCasamento(doc));
    }
    for (final outro in store.listar('membros')) {
      if (outro['id'] == id) continue;
      final pais = (outro['paisIds'] as List?)?.map((e) => e.toString()).toList();
      if (pais != null && pais.contains(id)) {
        final restantes = pais.where((p) => p != id).toList();
        // Passa pelo modelo: lista vazia sai do documento em vez de virar "paisIds": [].
        docs.add(Membro.fromJson({...outro, 'paisIds': restantes}).toJson());
      }
    }
    if (docs.isNotEmpty) await store.salvarVarios('membros', docs);
    await store.excluir('membros', id);
    if (m.foto != null) await _apagarFotoMembro(m.foto!);
    await termosAssinados.excluir(m.termoAssinado);
    // As visitas da pessoa saem junto (o histórico de visitas é dela).
    for (final v in store.listar('visitas').where((v) => v['membroId'] == id).toList()) {
      await store.excluir('visitas', v['id'] as String);
    }
    final escalas = await _tirarDasEscalas(id);
    if (escalas > 0) {
      await _auditar(req, tipo: 'escala', acao: 'escalas-limpas', alvo: m.nome,
          detalhe: 'Membro excluído do cadastro: saiu de $escalas culto(s)');
    }
    return _json({'ok': true, 'escalasAlteradas': escalas});
  });

  Future<void> _limparMembroCasais(String id) async {
    for (final contato in store.listar('casaisContatos').where((d) => (d['membrosIds'] as List).contains(id)).toList()) {
      await store.excluir('casaisContatos', contato['id'] as String);
    }
    for (final envio in store.listar('casaisEnvios').where((d) =>
        d['destinatarioMembroId'] == id || ((d['membrosIds'] as List?) ?? []).contains(id)).toList()) {
      await store.excluir('casaisEnvios', envio['id'] as String);
    }
    for (final inscricao in store.listar('inscricoes').toList()) {
      final participantes = (inscricao['participantes'] as List).cast<Map>();
      if (inscricao['responsavelMembroId'] == id) {
        // Acompanhantes pertencem ao contexto do responsável excluído; membros
        // independentes da mesma inscrição permanecem, sem os nomes externos.
        final restantes = participantes.where((p) => p['membroId'] != null && p['membroId'] != id).toList();
        if (restantes.isEmpty) {
          await store.excluir('inscricoes', inscricao['id'] as String);
        } else {
          await store.salvar('inscricoes', {...inscricao, 'responsavelMembroId': restantes.first['membroId'],
            'participantes': restantes});
        }
      } else if (participantes.any((p) => p['membroId'] == id)) {
        final restantes = participantes.where((p) => p['membroId'] != id).toList();
        if (restantes.isEmpty) {
          await store.excluir('inscricoes', inscricao['id'] as String);
        } else {
          await store.salvar('inscricoes', {...inscricao, 'participantes': restantes});
        }
      }
    }
  }

  /// Tira a pessoa de todas as escalas e indisponibilidades (ao excluir o membro ou o usuário
  /// vinculado a ele). Retorna quantos cultos mudaram.
  Future<int> _tirarDasEscalas(String membroId) => tirarDasEscalas(store, (id) => id == membroId);

  Future<void> _apagarFotoMembro(String arquivo) =>
      fotosMembros.excluir([arquivo, arquivo.replaceFirst('.jpg', '-m.jpg')]);

  /// Corpo em texto: "Nome;dd/mm" por linha (formato antigo) ou CSV com cabeçalho
  /// (Nome;Aniversário;Telefone;Email;Status…). Não duplica nome + aniversário já cadastrados.
  /// Campos inválidos de uma linha (ex.: CPF digitado errado) entram como aviso, sem perder a pessoa.
  Future<Response> _importarMembros(Request req) async {
    final lido = lerCsvMembros(await req.readAsString());
    final existentes = store
        .listar('membros')
        .map((m) => '${(m['nome'] as String).toLowerCase()}|${m['dia']}|${m['mes']}')
        .toSet();
    final agora = _agora();
    final detalhes = [...lido.detalhes];
    final novos = <Map<String, dynamic>>[];
    for (final linha in lido.membros) {
      final chave = '${linha.nome.toLowerCase()}|${linha.dia}|${linha.mes}';
      if (!existentes.add(chave)) continue;
      final j = {...linha.toJson(), 'id': novoId(), 'criadoEm': agora.toIso8601String()};
      final m = Membro.fromJson(j);
      if (m.cpf != null && !Membro.cpfValido(m.cpf!)) {
        j.remove('cpf');
        detalhes.add('${m.nome}: CPF inválido — importado sem o CPF.');
      }
      if (m.email != null && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(m.email!)) {
        j.remove('email');
        detalhes.add('${m.nome}: e-mail inválido — importado sem o e-mail.');
      }
      novos.add(Membro.fromJson(j).toJson());
    }
    if (novos.isNotEmpty) await store.salvarVarios('membros', novos);
    return _json({'importados': novos.length, 'linhasComErro': lido.linhasComErro, 'detalhes': detalhes});
  }

  /// GET /api/membros/exportar?status=&ministerio=&aniversariantes=mes&busca=&semConsentimento=1&novasDias=90 — CSV com BOM,
  /// pronto para abrir no Excel, respeitando os filtros do painel (a busca casa como na tela).
  ({List<Membro> membros, String filtros, DateTime emissao}) _membrosRelatorio(Request req) {
    final qs = req.url.queryParameters;
    final busca = semAcento((qs['busca'] ?? '').trim().toLowerCase()) ?? '';
    final soAtivos = qs['status'] == 'ativos';
    final status = soAtivos ? null : StatusMembro.porNome(qs['status']);
    final ministerio = (qs['ministerio'] ?? '').trim().toLowerCase();
    final soAniversariantes = (qs['aniversariantes'] ?? '') == 'mes';
    final agora = _agora();
    var lista = _listaMembros();
    if (soAtivos) lista = lista.where((m) => m.ativo).toList();
    if (status != null) lista = lista.where((m) => m.status == status).toList();
    if (ministerio.isNotEmpty) {
      lista = lista.where((m) => m.ministerios.any((x) => x.toLowerCase() == ministerio)).toList();
    }
    if (soAniversariantes) lista = lista.where((m) => m.ativo && m.dia != null && m.mes == agora.month).toList();
    if (qs['semConsentimento'] == '1') lista = lista.where((m) => m.consentimentoEm == null).toList();
    final novasDias = int.tryParse(qs['novasDias'] ?? '');
    if (novasDias != null && novasDias > 0) {
      final desde = agora.subtract(Duration(days: novasDias));
      lista = lista.where((m) => m.criadoEm != null && !m.criadoEm!.isBefore(desde)).toList();
    }
    if (busca.isNotEmpty) {
      lista = lista.where((m) {
        final alvo = [m.nome, m.telefone, m.whatsapp, m.email, m.cidade, m.bairro, m.funcao]
            .whereType<String>()
            .join(' ')
            .toLowerCase();
        return (semAcento(alvo) ?? '').contains(busca);
      }).toList();
    }
    lista.sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));

    final filtros = [
      if (soAtivos) 'Situação: ativos',
      if (status != null) 'Situação: ${status.nome}',
      if (ministerio.isNotEmpty) 'Ministério: ${qs['ministerio']}',
      if (soAniversariantes) 'Aniversariantes: ${agora.month.toString().padLeft(2, '0')}/${agora.year}',
      if (qs['semConsentimento'] == '1') 'Sem autorização LGPD',
      if (novasDias != null && novasDias > 0) 'Novas fichas em $novasDias dias',
      if (busca.isNotEmpty) 'Busca: ${qs['busca']}',
    ];
    return (membros: lista, filtros: filtros.isEmpty ? 'Todos os registros autorizados' : filtros.join(' · '), emissao: agora);
  }

  Future<Response> _exportarMembros(Request req) async {
    final selecao = _membrosRelatorio(req);
    final lista = selecao.membros, agora = selecao.emissao;
    final linhas = [
      for (final m in lista)
        [
          m.nome,
          m.ano == null || m.dia == null || m.mes == null
              ? m.aniversario
              : '${m.dia.toString().padLeft(2, '0')}/${m.mes.toString().padLeft(2, '0')}/${m.ano}',
          m.idadeEm(agora) ?? '',
          m.status.nome,
          m.telefone ?? '',
          m.whatsapp ?? '',
          m.email ?? '',
          m.ministerios.join('|'),
          m.funcao ?? '',
          m.cpf ?? '',
          m.cidade ?? '',
          m.estado ?? '',
          m.consentimentoEm == null ? '' : m.consentimentoEm!.split('-').reversed.join('/'),
        ].map((v) => celulaCsv(v)).join(';'),
    ];
    final csv = [
      'Nome;Aniversário;Idade;Status;Telefone;WhatsApp;E-mail;Ministérios;Função;CPF;Cidade;UF;Consentimento',
      ...linhas,
    ].join('\r\n');
    // BOM na mão: o codec UTF-8 do Dart descarta o caractere \uFEFF (o Excel precisa dele).
    final bytes = BytesBuilder()..add([0xEF, 0xBB, 0xBF])..add(utf8.encode(csv));
    return Response.ok(bytes.toBytes(), headers: {
      'content-type': 'text/csv; charset=utf-8',
      'content-disposition': 'attachment; filename="membros.csv"',
      'cache-control': 'private, no-store',
    });
  }

  Uint8List? get _logoRelatorios {
    final arquivo = File(p.join(pastaWeb, 'logo.png'));
    return arquivo.existsSync() ? arquivo.readAsBytesSync() : null;
  }

  Response _pdfPrivado(Uint8List bytes, String nome) => Response.ok(bytes, headers: {
    'content-type': 'application/pdf', 'content-disposition': 'attachment; filename="$nome"',
    'cache-control': 'private, no-store',
  });

  Future<Response> _relatorioMembrosPdf(Request req) async {
    final selecao = _membrosRelatorio(req);
    return _pdfPrivado(await gerarRelatorioMembrosPdf(selecao.membros,
      igreja: nomeIgreja, filtros: selecao.filtros, emissao: selecao.emissao, logo: _logoRelatorios), 'membros.pdf');
  }

  Future<Response> _termoMembroPdf(Request req, String id) async {
    final doc = store.buscar('membros', id);
    if (doc == null) return _erro(404, 'Membro não encontrado.');
    final termo = _termo;
    return _pdfPrivado(await gerarTermoMembroPdf(Membro.fromJson(doc), texto: termo.texto,
      versao: termo.versao, igreja: termo.igreja, emissao: _agora(), logo: _logoRelatorios), 'termo-lgpd.pdf');
  }

  /// Corpo: bytes da foto (JPG ou PNG até 15 MB). Substitui a anterior.
  Future<Response> _enviarFotoMembro(Request req, String id) async {
    final atual = store.buscar('membros', id);
    if (atual == null) return _erro(404, 'Membro não encontrado.');
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > FotosMembros.tamanhoMaximo) return _erro(413, 'Foto maior que 15 MB.');
    final bytes = await _lerBytes(req, FotosMembros.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Foto maior que 15 MB.');
    try {
      final r = await fotosMembros.salvar(bytes);
      final antiga = (atual['foto'] as String?)?.trim();
      if (antiga != null && antiga.isNotEmpty) await _apagarFotoMembro(antiga);
      final doc = {...atual, 'foto': r.arquivo, 'atualizadoEm': _agora().toIso8601String()};
      await store.salvar('membros', doc);
      return _json(_membroParaPainel(doc), status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _removerFotoMembro(Request _, String id) async {
    final atual = store.buscar('membros', id);
    if (atual == null) return _erro(404, 'Membro não encontrado.');
    final antiga = (atual['foto'] as String?)?.trim();
    if (antiga == null || antiga.isEmpty) return _erro(404, 'Este membro não tem foto.');
    await _apagarFotoMembro(antiga);
    final doc = {...atual}..remove('foto');
    doc['atualizadoEm'] = _agora().toIso8601String();
    await store.salvar('membros', doc);
    return _json(_membroParaPainel(doc));
  }

  /// GET /api/membros/<id>/foto (ou /foto-miniatura) — atrás de login, nunca pública.
  Response _fotoMembro(String id, {required bool miniatura}) {
    final doc = store.buscar('membros', id);
    final nome = (doc?['foto'] as String?)?.trim();
    if (doc == null || nome == null || nome.isEmpty) return Response.notFound('Não encontrado');
    final nomeArquivo = miniatura ? nome.replaceFirst('.jpg', '-m.jpg') : nome;
    final f = fotosMembros.arquivo(nomeArquivo);
    if (f == null || !f.existsSync()) return Response.notFound('Não encontrado');
    // A URL muda a cada foto nova (o painel usa ?v=), mas o login é por token: sem cache agressivo.
    return Response.ok(f.openRead(),
        headers: {'content-type': 'image/jpeg', 'cache-control': 'private, no-cache'});
  }

  // ---------- Certificado de batismo ----------

  /// Configuração que o tablet lê para montar o diálogo do certificado.
  Response _configCertificado(Request _) => _json({
        'pastor': cfg?.certPastor ?? '',
        'cargo': cfg?.certCargo ?? 'Pastor',
        'assinatura': _arquivoImagemCertificado('assinatura') != null,
        'carimbo': _arquivoImagemCertificado('carimbo') != null,
      });

  /// Corpo: {"pastor", "cargo"} — só estes dois campos, sem precisar da página /admin.
  Future<Response> _salvarConfigCertificado(Request req) async {
    final c = cfg;
    if (c == null) return _erro(503, 'Configurações indisponíveis neste servidor.');
    final corpo = await _corpo(req);
    final desconhecido = corpo.keys.where((k) => k != 'pastor' && k != 'cargo').firstOrNull;
    if (desconhecido != null) return _erro(400, 'Campo desconhecido: $desconhecido.');
    try {
      await c.atualizar({
        if (corpo['pastor'] is String) 'certPastor': corpo['pastor'],
        if (corpo['cargo'] is String) 'certCargo': corpo['cargo'],
      });
      return _configCertificado(req);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  File? _arquivoImagemCertificado(String tipo) {
    final nome = (tipo == 'assinatura' ? cfg?.certAssinatura : cfg?.certCarimbo) ?? '';
    if (nome.isEmpty) return null;
    final f = imagensCertificado.arquivo(nome);
    return f != null && f.existsSync() ? f : null;
  }

  /// GET /api/certificado/assinatura|carimbo — atrás de login, nunca pública.
  Response _imagemCertificado(String tipo) {
    final f = _arquivoImagemCertificado(tipo);
    if (f == null) return Response.notFound('Não encontrado');
    return Response.ok(f.openRead(),
        headers: {'content-type': 'image/png', 'cache-control': 'private, no-cache'});
  }

  /// Corpo: bytes da imagem (JPG ou PNG até 10 MB). Substitui a anterior.
  Future<Response> _enviarImagemCertificado(Request req, String tipo) async {
    final c = cfg;
    if (c == null) return _erro(503, 'Configurações indisponíveis neste servidor.');
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > ImagensCertificado.tamanhoMaximo) return _erro(413, 'Imagem maior que 10 MB.');
    final bytes = await _lerBytes(req, ImagensCertificado.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Imagem maior que 10 MB.');
    try {
      final nome = await imagensCertificado.salvar(bytes);
      final antiga = tipo == 'assinatura' ? c.certAssinatura : c.certCarimbo;
      await c.definirImagemCertificado(tipo, nome: nome);
      await imagensCertificado.excluir(antiga);
      return _json({'ok': true}, status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _removerImagemCertificado(Request _, String tipo) async {
    final c = cfg;
    if (c == null) return _erro(503, 'Configurações indisponíveis neste servidor.');
    final antiga = tipo == 'assinatura' ? c.certAssinatura : c.certCarimbo;
    if (antiga.isEmpty) return _erro(404, 'Sem imagem salva.');
    await c.definirImagemCertificado(tipo, nome: '');
    await imagensCertificado.excluir(antiga);
    return _json({'ok': true});
  }

  /// GET /api/membros/<id>/certificado-batismo?assinatura=1&carimbo=1 — o PDF pronto.
  Future<Response> _certificadoBatismo(Request req, String id) async {
    final doc = store.buscar('membros', id);
    if (doc == null) return _erro(404, 'Membro não encontrado.');
    final m = Membro.fromJson(doc);
    if ((m.dataBatismo ?? '').isEmpty) {
      return _erro(422, 'A ficha não tem data de batismo. Preencha no painel web.');
    }
    final q = req.url.queryParameters;
    final logo = File(p.join(pastaWeb, 'logo.png'));
    Uint8List? imagem(String tipo) {
      final f = _arquivoImagemCertificado(tipo);
      return f == null ? null : f.readAsBytesSync();
    }

    final pdf = await gerarCertificadoBatismoPdf(
      nome: m.nome,
      dataBatismo: m.dataBatismo!,
      sexo: m.sexo,
      igreja: nomeIgreja,
      local: (q['local'] ?? '').isNotEmpty ? q['local'] : m.cidade,
      emissao: _agora(),
      pastor: q['pastor'] ?? cfg?.certPastor ?? '',
      cargo: q['cargo'] ?? cfg?.certCargo ?? 'Pastor',
      logo: logo.existsSync() ? logo.readAsBytesSync() : null,
      assinatura: q['assinatura'] == '1' ? imagem('assinatura') : null,
      carimbo: q['carimbo'] == '1' ? imagem('carimbo') : null,
      fontes: fontesCertificado,
    );
    return Response.ok(pdf, headers: {
      'content-type': 'application/pdf',
      'content-disposition': 'attachment; filename="${_nomePdfCertificado(m.nome)}"',
      'cache-control': 'private, no-store',
    });
  }

  static String _nomePdfCertificado(String nome) {
    final slug = nome
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return 'certificado-batismo-${slug.isEmpty ? 'membro' : slug}.pdf';
  }

  // ---------- LGPD: autorização pelo link, termo assinado e cadastro pelo QR ----------

  static const _validadeLinkLgpd = Duration(days: 7);

  /// Termo em vigor (com a versão que vai junto de cada autorização).
  ({String texto, int versao, String igreja}) get _termo {
    final c = cfg;
    if (c == null) {
      const igreja = Configuracoes.nomeIgrejaPadrao;
      return (texto: termoLgpdPadrao(igreja), versao: 1, igreja: igreja);
    }
    return (texto: c.termoLgpdTexto, versao: c.termoLgpdVersao, igreja: c.nomeIgreja);
  }

  String get _urlBase => cfg?.urlBase ?? urlOracao.replaceFirst(RegExp(r'/oracao$'), '');

  String _hoje() {
    final d = _agora();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// De onde veio o aceite (fica na prova): IP e navegador, cortado para caber.
  Map<String, dynamic> _origem(Request req) {
    final navegador = req.headers['user-agent'] ?? '';
    return {'ip': _ip(req), if (navegador.isNotEmpty) 'navegador': navegador.length > 200 ? navegador.substring(0, 200) : navegador};
  }

  /// POST /api/membros/<id>/lgpd/link — link de uso único (7 dias) para a pessoa autorizar.
  /// Gerar outro invalida o anterior. O token vai depois do "#" e só o hash fica guardado.
  Future<Response> _linkLgpd(Request req, String id) async {
    final atual = store.buscar('membros', id);
    if (atual == null) return _erro(404, 'Membro não encontrado.');
    final token = novoTokenLgpd();
    final agora = _agora();
    final expira = agora.add(_validadeLinkLgpd);
    await store.salvar('membros', {
      ...atual,
      'conviteLgpd': {
        'hash': hashTokenLgpd(token),
        'criadoEm': agora.toIso8601String(),
        'expiraEm': expira.toUtc().toIso8601String(),
        if (Auth.contaDa(req)?.nome case final por?) 'por': por,
      },
    });
    return _json({'url': '$_urlBase/autorizar#$token', 'validoAte': expira.toUtc().toIso8601String()}, status: 201);
  }

  /// Membro dono do token (null: não existe, já foi usado ou outro link foi gerado depois).
  ({Map<String, dynamic> doc, bool vencido})? _conviteDo(Object? token) {
    if (token is! String || token.length < 20 || token.length > 100) return null;
    final hash = hashTokenLgpd(token);
    for (final doc in store.listar('membros')) {
      final convite = doc['conviteLgpd'];
      if (convite is Map && convite['hash'] == hash) {
        final expira = DateTime.tryParse(convite['expiraEm'] as String? ?? '');
        return (doc: doc, vencido: expira == null || !expira.isAfter(_agora()));
      }
    }
    return null;
  }

  Response? _problemaNoConvite(({Map<String, dynamic> doc, bool vencido})? achado) {
    if (achado == null) {
      // 410 e não 404: o Cascade trata 404 como "rota inexistente" e a mensagem se perderia.
      return _erro(410, 'Este link não vale mais: já foi usado ou a secretaria gerou um novo. Peça outro à secretaria da igreja.');
    }
    if (achado.vencido) return _erro(410, 'Este link venceu. Peça um novo à secretaria da igreja.');
    return null;
  }

  /// O que a pessoa vê antes de autorizar: o termo e quais dados a igreja guarda dela.
  /// Os valores vão mascarados: o link pode ser repassado sem querer.
  static List<Map<String, String>> _dadosGuardados(Membro m) {
    String? fimTelefone(String? t) {
      final d = (t ?? '').replaceAll(RegExp(r'\D'), '');
      return d.length < 4 ? null : 'terminado em ${d.substring(d.length - 4)}';
    }

    String? emailMascarado(String? e) {
      if (e == null || !e.contains('@')) return null;
      final [usuario, dominio] = e.split('@');
      return '${usuario.isEmpty ? '' : usuario[0]}•••@$dominio';
    }

    final itens = <String, String?>{
      'Nome': m.nome,
      'Aniversário': m.aniversario,
      'Telefone': fimTelefone(m.telefone),
      'WhatsApp': fimTelefone(m.whatsapp),
      'E-mail': emailMascarado(m.email),
      'Endereço': [m.bairro, m.cidade].whereType<String>().join(', ').isEmpty
          ? (m.rua != null || m.cep != null ? 'cadastrado' : null)
          : [m.bairro, m.cidade].whereType<String>().join(', '),
      'CPF': m.cpf == null ? null : 'cadastrado',
      'RG': m.rg == null ? null : 'cadastrado',
      'Foto': m.foto == null ? null : 'cadastrada',
      'Situação na igreja': m.status.nome,
      'Ministérios': m.ministerios.isEmpty ? null : m.ministerios.join(', '),
      'Família': m.conjugeId != null || m.paisIds.isNotEmpty ? 'vínculos com outras pessoas cadastradas' : null,
      'Contato de emergência': m.emergenciaNome == null ? null : 'cadastrado',
    };
    return [
      for (final e in itens.entries)
        if (e.value != null && e.value!.isNotEmpty) {'rotulo': e.key, 'valor': e.value!},
    ];
  }

  /// POST /api/public/autorizacao  {token} — dados da página /autorizar.
  Future<Response> _verAutorizacao(Request req) async {
    if (!_limiteLgpd.permitir(_ip(req))) return _erro(429, 'Muitas tentativas. Aguarde alguns minutos.');
    final achado = _conviteDo((await _corpo(req))['token']);
    final problema = _problemaNoConvite(achado);
    if (problema != null) return problema;
    final m = Membro.fromJson(achado!.doc);
    final idade = m.idadeEm(_agora());
    return _json({
      'igreja': _termo.igreja,
      'termo': {'versao': _termo.versao, 'texto': _termo.texto},
      'nome': m.nome,
      'menor': idade != null && idade < 18,
      'dados': _dadosGuardados(m),
      'jaAutorizou': m.consentimentoEm != null,
    });
  }

  /// POST /api/public/autorizacao/aceitar  {token, autorizo: true, responsavel?}
  Future<Response> _aceitarAutorizacao(Request req) async {
    if (!_limiteLgpd.permitir(_ip(req))) return _erro(429, 'Muitas tentativas. Aguarde alguns minutos.');
    final corpo = await _corpo(req);
    final achado = _conviteDo(corpo['token']);
    final problema = _problemaNoConvite(achado);
    if (problema != null) return problema;
    if (corpo['autorizo'] != true) return _erro(400, 'Marque "Li e autorizo" para confirmar.');
    final m = Membro.fromJson(achado!.doc);
    final idade = m.idadeEm(_agora());
    final responsavel = (corpo['responsavel'] as String? ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (responsavel.length > 100) return _erro(400, 'Nome do responsável muito longo.');
    if (idade != null && idade < 18 && responsavel.isEmpty) {
      return _erro(400, 'Como ${m.nome} tem menos de 18 anos, informe o nome do pai, da mãe ou do responsável que autoriza.');
    }
    final atual = store.buscar('membros', m.id)!;
    await store.salvar('membros', {
      for (final e in atual.entries)
        if (e.key != 'conviteLgpd') e.key: e.value, // uso único
      'consentimentoEm': _hoje(),
      'consentimentoVia': ViaConsentimento.link,
      'consentimentoRegistro': {
        'em': _agora().toUtc().toIso8601String(),
        'versaoTermo': _termo.versao,
        ..._origem(req),
        if (responsavel.isNotEmpty) 'responsavel': responsavel,
        if ((atual['conviteLgpd'] as Map?)?['por'] case final por?) 'linkGeradoPor': por,
      },
      'atualizadoEm': _agora().toIso8601String(),
    });
    return _json({'ok': true, 'igreja': _termo.igreja});
  }

  /// POST /api/membros/<id>/lgpd/termo?data=aaaa-mm-dd&responsavel=  (corpo: foto ou PDF do termo assinado)
  Future<Response> _anexarTermo(Request req, String id) async {
    final atual = store.buscar('membros', id);
    if (atual == null) return _erro(404, 'Membro não encontrado.');
    final qs = req.url.queryParameters;
    final data = (qs['data'] ?? '').isEmpty ? _hoje() : Membro.dataDe(qs['data']);
    if (data == null || !Membro.dataIsoValida(data)) return _erro(400, 'Data da assinatura inválida.');
    final responsavel = (qs['responsavel'] ?? '').trim();
    if (responsavel.length > 100) return _erro(400, 'Nome do responsável muito longo.');
    final versao = int.tryParse(qs['versao'] ?? '') ?? _termo.versao;
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > TermosAssinados.tamanhoMaximo) return _erro(413, 'Arquivo maior que 15 MB.');
    final bytes = await _lerBytes(req, TermosAssinados.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Arquivo maior que 15 MB.');
    try {
      final nome = await termosAssinados.salvar(bytes);
      await termosAssinados.excluir(atual['termoAssinado'] as String?);
      final doc = {
        for (final e in atual.entries)
          if (e.key != 'conviteLgpd') e.key: e.value,
        'termoAssinado': nome,
        'consentimentoEm': data,
        'consentimentoVia': ViaConsentimento.termo,
        'consentimentoRegistro': {
          'em': _agora().toUtc().toIso8601String(),
          'versaoTermo': versao,
          'dataAssinatura': data,
          if (Auth.contaDa(req)?.nome case final por?) 'por': por,
          if (responsavel.isNotEmpty) 'responsavel': responsavel,
        },
        'atualizadoEm': _agora().toIso8601String(),
      };
      await store.salvar('membros', doc);
      return _json(_membroParaPainel(doc), status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// GET /api/membros/<id>/lgpd/termo — o termo assinado (atrás de login).
  Response _verTermoAssinado(Request _, String id) {
    final nome = store.buscar('membros', id)?['termoAssinado'] as String?;
    final f = nome == null ? null : termosAssinados.arquivo(nome);
    if (f == null || !f.existsSync()) return _erro(404, 'Nenhum termo assinado anexado.');
    return Response.ok(f.openRead(), headers: {
      'content-type': TermosAssinados.tipo(nome!),
      'content-disposition': 'inline; filename="termo-lgpd.${nome.split('.').last}"',
      'cache-control': 'private, no-store',
    });
  }

  /// POST /api/membros/<id>/lgpd/revogar — a pessoa pediu para retirar a autorização.
  /// Apaga o termo assinado e guarda só quando foi e quem registrou.
  Future<Response> _revogarLgpd(Request req, String id) async {
    final atual = store.buscar('membros', id);
    if (atual == null) return _erro(404, 'Membro não encontrado.');
    if (atual['consentimentoEm'] == null) return _erro(400, 'Esta pessoa não tem autorização registrada.');
    await termosAssinados.excluir(atual['termoAssinado'] as String?);
    const removidos = {'consentimentoEm', 'consentimentoVia', 'consentimentoRegistro', 'termoAssinado', 'conviteLgpd'};
    final doc = {
      for (final e in atual.entries)
        if (!removidos.contains(e.key)) e.key: e.value,
      'consentimentoRevogado': {
        'em': _agora().toUtc().toIso8601String(),
        if (Auth.contaDa(req)?.nome case final por?) 'por': por,
        'autorizadoEm': atual['consentimentoEm'],
        if (atual['consentimentoVia'] != null) 'via': atual['consentimentoVia'],
      },
      'atualizadoEm': _agora().toIso8601String(),
    };
    await store.salvar('membros', doc);
    return _json(_membroParaPainel(doc));
  }

  Response _paginaDesligada() => Response.notFound('O cadastro pela recepção está desligado.',
      headers: {'content-type': 'text/plain; charset=utf-8'});

  /// GET /api/public/visitante — texto do termo para a página /visitante.
  Response _infoVisitante(Request _) {
    if (cfg?.visitanteQrAtivo == false) return _erro(403, 'O cadastro pela recepção está desligado.');
    return _json({'igreja': _termo.igreja, 'termo': {'versao': _termo.versao, 'texto': _termo.texto}});
  }

  /// POST /api/public/visitante — a própria pessoa se cadastra pelo QR da recepção (corpo: ver [_registrarVisita]).
  Future<Response> _novoVisitantePublico(Request req) async {
    if (cfg?.visitanteQrAtivo == false) return _erro(403, 'O cadastro pela recepção está desligado.');
    final corpo = await _corpo(req);
    if ((corpo['website'] as String? ?? '').isNotEmpty) return _json({'ok': true}); // robô
    if (!_limiteVisitantes.permitir(_ip(req))) {
      return _erro(429, 'Vários cadastros seguidos deste aparelho. Tente de novo em alguns minutos.');
    }
    return _registrarVisita(req, corpo, origem: OrigemVisita.qr);
  }

  // ---------- Visitas (QR, obreiro da recepção e painel) ----------

  List<Visita> _visitas() => store.listar('visitas').map(Visita.fromJson).toList();

  static String _nomeComparavel(String nome) =>
      semAcento(nome.toLowerCase())!.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Cadastro de quem já veio: mesmo nome e (mesmo telefone ou mesmo aniversário).
  Map<String, dynamic>? _cadastroExistente(String nome, String telefone, int? dia, int? mes) {
    final alvo = _nomeComparavel(nome);
    final fone = telefone.replaceAll(RegExp(r'\D'), '');
    for (final doc in store.listar('membros')) {
      if (_nomeComparavel(doc['nome'] as String? ?? '') != alvo) continue;
      final foneDoc = '${doc['telefone'] ?? ''}${doc['whatsapp'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
      final mesmaData = dia != null && mes != null && doc['dia'] == dia && doc['mes'] == mes;
      if ((fone.isNotEmpty && foneDoc.contains(fone)) || mesmaData) return doc;
    }
    return null;
  }

  /// Cadastro de visita usado pelos três caminhos. Corpo:
  /// `{pessoas: [{nome, aniversario: "dd/mm[/aaaa]", telefone?, parentesco?: conjuge|filho|outro, autorizo?}],
  ///   comoConheceu?, mencionar: true|false, interesses?: [...], pedidoOracao?, responsavel?, autorizo}`.
  /// O primeiro de `pessoas` é quem preenche; os demais vieram junto. Também aceita o formato antigo
  /// do QR (nome, aniversario e telefone no próprio corpo).
  Future<Response> _registrarVisita(Request req, Map<String, dynamic> corpo, {required String origem, String? por}) async {
    String limpo(Object? v) => (v is String ? v : '').trim().replaceAll(RegExp(r'\s+'), ' ');
    final brutas = corpo['pessoas'] is List
        ? [for (final p in corpo['pessoas'] as List) if (p is Map) Map<String, dynamic>.from(p)]
        : [{'nome': corpo['nome'], 'aniversario': corpo['aniversario'], 'telefone': corpo['telefone']}];
    if (brutas.isEmpty || limpo(brutas.first['nome']).isEmpty) return _erro(400, 'Escreva o nome do visitante.');
    if (brutas.length > 10) return _erro(400, 'No máximo 10 pessoas por cadastro.');
    final mencionar = corpo['mencionar'];
    if (mencionar is! bool) return _erro(400, 'Responda se o pastor pode mencionar a visita durante o culto.');
    final viaPropria = origem != OrigemVisita.painel; // QR e obreiro: a própria pessoa toca em "autorizo"
    if (viaPropria && corpo['autorizo'] != true) {
      return _erro(400, 'Para enviar, leia e marque a autorização de uso dos dados.');
    }
    final comoConheceu = limpo(corpo['comoConheceu']);
    final responsavel = limpo(corpo['responsavel']);
    final pedidoOracao = limpo(corpo['pedidoOracao']);
    final interesses = {
      if (corpo['interesses'] is List)
        for (final i in corpo['interesses'] as List)
          if (InteresseVisita.porNome(i) case final interesse?) interesse,
      if (pedidoOracao.isNotEmpty) InteresseVisita.oracao,
    };
    if (comoConheceu.length > 200 || responsavel.length > 100 || pedidoOracao.length > 500) {
      return _erro(400, 'Algum campo ficou longo demais.');
    }

    // 1. Valida todo mundo antes de gravar qualquer coisa.
    final agora = _agora();
    final hoje = diaIso(agora);
    final pessoas = <({String nome, int? dia, int? mes, int? ano, String telefone, String parentesco, bool autorizo})>[];
    for (final (i, p) in brutas.indexed) {
      final nome = limpo(p['nome']);
      final quem = i == 0 ? 'Aniversário' : 'Aniversário de ${nome.isEmpty ? 'acompanhante' : nome}';
      if (nome.isEmpty) return _erro(400, 'Falta o nome de um acompanhante.');
      // O aniversário é opcional (o visitante pode não saber ou não querer informar).
      final anivTexto = limpo(p['aniversario']);
      final aniv = anivTexto.isEmpty ? null : RegExp(r'^(\d{1,2})/(\d{1,2})(?:/(\d{4}))?$').firstMatch(anivTexto);
      if (anivTexto.isNotEmpty && aniv == null) return _erro(400, '$quem: use dia/mês, por exemplo 05/03.');
      final dia = aniv == null ? null : int.parse(aniv.group(1)!);
      final mes = aniv == null ? null : int.parse(aniv.group(2)!);
      if (dia != null && mes != null && !Membro.dataValida(dia, mes)) return _erro(400, '$quem: essa data não existe.');
      final ano = aniv?.group(3);
      final telefone = limpo(p['telefone']);
      if (telefone.length > 20 || nome.length > 100) return _erro(400, 'Algum campo ficou longo demais.');
      final parentesco = i == 0 ? '' : (const {'conjuge', 'filho', 'outro'}.contains(p['parentesco']) ? p['parentesco'] as String : 'outro');
      pessoas.add((
        nome: nome, dia: dia, mes: mes, ano: ano == null ? null : int.parse(ano),
        telefone: telefone, parentesco: parentesco, autorizo: i == 0 ? corpo['autorizo'] == true : p['autorizo'] == true,
      ));
    }
    int? idade(int? ano, int? dia, int? mes) {
      if (ano == null || dia == null || mes == null) return null;
      final aniversarioEsteAno = DateTime(agora.year, mes, dia);
      return agora.year - ano - (aniversarioEsteAno.isAfter(agora) ? 1 : 0);
    }

    final titular = pessoas.first;
    final idadeTitular = idade(titular.ano, titular.dia, titular.mes);
    if (idadeTitular != null && idadeTitular < 18 && responsavel.isEmpty && titular.autorizo) {
      return _erro(400, 'Para menores de 18 anos, escreva o nome do pai, da mãe ou do responsável que autoriza.');
    }

    // 2. Cadastro de cada pessoa: liga a quem já veio, ou cria.
    final registro = {
      'em': agora.toUtc().toIso8601String(),
      'versaoTermo': _termo.versao,
      if (viaPropria) ..._origem(req),
      if (por != null) 'por': por,
    };
    final idsDoDia = {for (final v in store.listar('visitas')) if (v['data'] == hoje) v['membroId']};
    final jaVisitaram = {for (final v in store.listar('visitas')) v['membroId']};
    final grupoId = pessoas.length > 1 ? novoId() : null;
    final ids = <String>[];
    final visitas = <Map<String, dynamic>>[];
    try {
      for (final (i, p) in pessoas.indexed) {
        final existente = _cadastroExistente(p.nome, p.telefone, p.dia, p.mes);
        final menor = (idade(p.ano, p.dia, p.mes) ?? 99) < 18;
        // Quem autoriza: o próprio adulto; menor acompanhante, o titular; titular menor, o responsável informado.
        final autoriza = i == 0 ? p.autorizo : (menor && titular.autorizo) || p.autorizo;
        final responsavelDele = i == 0 ? responsavel : (menor ? titular.nome : '');
        final consentimento = !autoriza
            ? const <String, dynamic>{}
            : {
                'consentimentoEm': hoje,
                'consentimentoVia': viaPropria ? ViaConsentimento.recepcao : ViaConsentimento.manual,
                'consentimentoRegistro': {...registro, if (responsavelDele.isNotEmpty) 'responsavel': responsavelDele},
              };
        final fone = p.telefone.replaceAll(RegExp(r'\D'), '');
        Map<String, dynamic> doc;
        if (existente != null) {
          // Só completa o que estava vazio; uma autorização da própria pessoa (link, termo) é mantida.
          final viaAtual = existente['consentimentoVia'] as String?;
          final podeTrocarConsentimento = existente['consentimentoEm'] == null || viaAtual == ViaConsentimento.manual;
          doc = {
            ...existente,
            if (existente['telefone'] == null && p.telefone.isNotEmpty) 'telefone': p.telefone,
            if (existente['whatsapp'] == null && fone.length == 11) 'whatsapp': p.telefone,
            if (existente['ano'] == null && p.ano != null) 'ano': p.ano,
            if (existente['comoConheceu'] == null && comoConheceu.isNotEmpty) 'comoConheceu': comoConheceu,
            if (podeTrocarConsentimento) ...consentimento,
            'atualizadoEm': agora.toIso8601String(),
          };
        } else {
          final m = _montarMembro({
            'nome': p.nome,
            if (p.dia != null) 'dia': p.dia,
            if (p.mes != null) 'mes': p.mes,
            if (p.ano != null) 'ano': p.ano,
            if (p.telefone.isNotEmpty) 'telefone': p.telefone,
            if (fone.length == 11) 'whatsapp': p.telefone,
            if (comoConheceu.isNotEmpty) 'comoConheceu': comoConheceu,
            'status': StatusMembro.visitante.name,
            'dataChegada': hoje,
          }, {}, novoId());
          doc = {...m.toJson(), ...consentimento};
        }
        await store.salvar('membros', doc);
        ids.add(doc['id'] as String);
        // Mesmo cadastro duas vezes no dia (clique duplo, QR e obreiro): uma visita só.
        if (idsDoDia.contains(doc['id'])) continue;
        visitas.add(Visita(
          id: novoId(),
          membroId: doc['id'] as String,
          nome: doc['nome'] as String,
          data: hoje,
          criadoEm: agora,
          origem: origem,
          registradoPor: por,
          primeiraVez: !jaVisitaram.contains(doc['id']),
          mencionar: mencionar,
          grupoId: grupoId,
          interesses: i == 0 ? interesses : null,
        ).toJson());
      }
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    if (visitas.isNotEmpty) await store.salvarVarios('visitas', visitas);

    // 3. Família: cônjuge nos dois lados (se ninguém já tinha) e filhos ligados ao titular (e ao cônjuge).
    final titularId = ids.first;
    String? conjugeId;
    for (final (i, p) in pessoas.indexed) {
      if (p.parentesco != 'conjuge') continue;
      final a = store.buscar('membros', titularId)!, b = store.buscar('membros', ids[i])!;
      // A recepção não substitui casamento já registrado, inclusive por nome
      // livre. Esses vínculos precisam ser conferidos pela secretaria na ficha.
      if (a['conjugeId'] == null && b['conjugeId'] == null && ids[i] != titularId &&
          a['conjugeNome'] == null && b['conjugeNome'] == null && a['dataCasamento'] == null && b['dataCasamento'] == null) {
        await store.salvarVarios('membros', [{...a, 'conjugeId': ids[i]}, {...b, 'conjugeId': titularId}]);
        conjugeId = ids[i];
      }
    }
    for (final (i, p) in pessoas.indexed) {
      if (p.parentesco != 'filho' || ids[i] == titularId) continue;
      final filho = store.buscar('membros', ids[i])!;
      final pais = {...(filho['paisIds'] as List? ?? const []).map((e) => '$e'), titularId, if (conjugeId != null) conjugeId};
      await store.salvar('membros', {...filho, 'paisIds': pais.take(2).toList()});
    }

    // 4. Pedido de oração escrito no cadastro: vai para a aprovação, particular (só o pastor vê).
    if (pedidoOracao.isNotEmpty) {
      await store.salvar('motivos', Motivo(
        id: novoId(),
        para: '',
        motivo: pedidoOracao,
        tipo: TipoMotivo.fromName('outro'),
        criadoEm: agora,
        status: StatusMotivo.aguardando,
        origem: OrigemMotivo.site,
        publico: false,
        enviadoPor: '${titular.nome} (visitante)',
      ).toJson());
    }

    return _json({
      'ok': true,
      'igreja': _termo.igreja,
      'pessoas': [
        for (final (i, id) in ids.indexed)
          {'id': id, 'nome': pessoas[i].nome, 'primeiraVez': !jaVisitaram.contains(id)},
      ],
    }, status: 201);
  }

  /// GET /api/visitas?desde=aaaa-mm-dd (padrão: últimos 30 dias), mais novas primeiro.
  /// Quem não cuida do cadastro (recepção, telão) não vê as anotações do acompanhamento.
  Response _listarVisitas(Request req) {
    final conta = Auth.contaDa(req);
    // Sem "ver visitantes de outros dias" (a Recepção), só as visitas de hoje, seja qual for o "desde" pedido.
    final desde = !(conta?.pode(Permissao.visitantesHistorico) ?? false)
        ? _hoje()
        : req.url.queryParameters['desde'] ?? diaIso(_agora().subtract(const Duration(days: 30)));
    final completo = conta?.pode(Permissao.membros) ?? false;
    final lista = [
      for (final v in store.listar('visitas'))
        if ((v['data'] as String? ?? '').compareTo(desde) >= 0)
          completo ? v : {for (final e in v.entries) if (!e.key.startsWith('contato')) e.key: e.value},
    ]..sort((a, b) => (b['criadoEm'] as String? ?? '').compareTo(a['criadoEm'] as String? ?? ''));
    return _json(lista);
  }

  /// POST /api/visitas — obreiro (/recepcao) ou secretaria (painel). Corpo: ver [_registrarVisita].
  Future<Response> _criarVisita(Request req) async {
    final conta = Auth.contaDa(req)!;
    final corpo = await _corpo(req);
    final origem = !conta.pode(Permissao.visitantesHistorico) || corpo['origem'] == OrigemVisita.recepcao
        ? OrigemVisita.recepcao
        : OrigemVisita.painel;
    return _registrarVisita(req, corpo, origem: origem, por: conta.nome);
  }

  /// POST /api/visitas/<id>/mencionada  {desfazer?: true} — o pastor já deu as boas-vindas.
  Future<Response> _visitaMencionada(Request req, String id) async {
    final atual = store.buscar('visitas', id);
    if (atual == null) return _erro(404, 'Visita não encontrada.');
    final desfazer = (await _corpo(req))['desfazer'] == true;
    final doc = {
      for (final e in atual.entries)
        if (e.key != 'mencionadaEm' && e.key != 'mencionadaPor') e.key: e.value,
      if (!desfazer) 'mencionadaEm': _agora().toIso8601String(),
      if (!desfazer && Auth.contaDa(req)?.nome != null) 'mencionadaPor': Auth.contaDa(req)!.nome,
    };
    await store.salvar('visitas', doc);
    return _json(doc);
  }

  /// PUT /api/visitas/<id>/contato  {status: aContatar|contatado|semResposta, nota?}
  Future<Response> _contatoVisita(Request req, String id) async {
    final atual = store.buscar('visitas', id);
    if (atual == null) return _erro(404, 'Visita não encontrada.');
    final corpo = await _corpo(req);
    final status = StatusContato.values.where((s) => s.name == corpo['status']).firstOrNull;
    if (status == null) return _erro(400, 'Situação do contato inválida.');
    final nota = (corpo['nota'] as String? ?? '').trim();
    if (nota.length > 500) return _erro(400, 'Anotação muito longa (máximo 500 caracteres).');
    final doc = {
      for (final e in atual.entries)
        if (!e.key.startsWith('contato')) e.key: e.value,
      'contato': status.name,
      if (status != StatusContato.aContatar) 'contatoEm': _agora().toIso8601String(),
      if (status != StatusContato.aContatar && Auth.contaDa(req)?.nome != null) 'contatoPor': Auth.contaDa(req)!.nome,
      if (nota.isNotEmpty) 'contatoNota': nota,
    };
    await store.salvar('visitas', doc);
    return _json(doc);
  }

  /// POST /api/projetar/boas-vindas  {ids?: [...], tema?, segundos?} — "Sejam bem-vindos!" no telão.
  /// Sem ids: os pendentes de hoje. Só entra quem autorizou a menção. Deu certo: dá baixa.
  Future<Response> _projetarBoasVindas(Request req) async {
    final corpo = await _corpo(req);
    final ids = corpo['ids'] is List ? {for (final i in corpo['ids'] as List) '$i'} : null;
    final hoje = diaIso(_agora());
    final escolhidas = ids == null
        ? pendenciasDoPastor(_visitas(), _agora())
        : _visitas().where((v) => ids.contains(v.id) && v.mencionar && v.data == hoje).toList();
    final nomes = <String>[];
    final vistos = <String>{};
    for (final v in escolhidas) {
      if (vistos.add(v.membroId)) nomes.add(v.nome);
    }
    if (nomes.isEmpty) return _erro(400, 'Nenhum visitante de hoje para citar (só entra quem autorizou).');
    final segundos = (corpo['segundos'] as num?)?.toInt() ?? cfg?.segundosPorSlide ?? 10;
    final tema = corpo['tema'] as String? ?? cfg?.temaPadrao ?? '';
    final slides = montarSlidesBoasVindas(nomes);
    final acao = 'ShowQuickPresentation';
    final pedido = jsonEncode({
      'slides': [for (final s in slides) {'text': s, 'duration': segundos}],
      if (slides.length > 1) 'automatic': {'seconds': segundos, 'repeat': true},
      if (tema.isNotEmpty) 'theme': {'name': tema},
    });
    final usuario = Auth.contaDa(req)?.nome ?? '';
    final r = await holyrics.chamar(acao, pedido);
    if (_ok(r.corpo)) {
      await historico.registrar(acao, pedido, usuario: usuario);
      store.avisar('historico');
      final quando = _agora().toIso8601String();
      await store.salvarVarios('visitas', [
        for (final v in escolhidas)
          {...v.toJson(), 'mencionadaEm': quando, if (usuario.isNotEmpty) 'mencionadaPor': usuario},
      ]);
    }
    return Response(r.status, body: r.corpo, headers: jsonHeaders);
  }

  Uint8List? _qrVisitantePng;
  String? _qrVisitanteUrl;

  /// Mesma arte do telão/tablet no Status, no download e no mural da recepção.
  Response _qrVisitante(Request _) {
    if (cfg?.visitanteQrAtivo == false) return Response.notFound('O cadastro pela recepção está desligado.');
    final projetado = File(p.join(cartazes.pasta, arquivoQrVisitante));
    if (projetado.existsSync()) return _arquivo(projetado);
    // Compatibilidade com instalações que ainda não geraram o arquivo projetado.
    final url = '$_urlBase/visitante';
    if (_qrVisitanteUrl != url) {
      _qrVisitantePng = gerarPngQr(url, rotulo: 'CADASTRO DE VISITANTE');
      _qrVisitanteUrl = url;
    }
    return Response.ok(_qrVisitantePng, headers: {'content-type': 'image/png', 'cache-control': 'no-cache'});
  }

  static String? _validarMembro(Membro m) {
    if (m.nome.trim().isEmpty) return 'Informe o nome.';
    if (m.nome.length > 100) return 'Nome muito longo.';
    if ((m.dia == null) != (m.mes == null)) return 'Data de aniversário inválida.';
    if (m.dia != null && !Membro.dataValida(m.dia!, m.mes!)) return 'Data de aniversário inválida.';
    if (m.ano != null && (m.ano! < 1900 || m.ano! > DateTime.now().year)) return 'Ano de nascimento inválido.';
    if (m.cpf != null && !Membro.cpfValido(m.cpf!)) return 'CPF inválido: confira os números.';
    if (m.email != null && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(m.email!)) return 'E-mail inválido.';
    if (m.conjugeId == m.id) return 'O cônjuge não pode ser a própria pessoa.';
    if (m.conjugeNome != null && !nomeDePessoaValido(m.conjugeNome!)) return 'Nome do cônjuge inválido (máximo 100 caracteres).';
    if (m.casamentoAutorizado && (m.dataCasamento == null || (m.conjugeId == null && m.conjugeNome == null))) {
      return 'Informe a data do casamento e o cônjuge antes de autorizar a divulgação.';
    }
    if (m.paisIds.contains(m.id)) return 'Os pais não podem ser a própria pessoa.';
    if (m.ministerios.length > 12) return 'Muitos ministérios (máximo 12).';
    if ((m.comoConheceu ?? '').length > 200) return '"Como conheceu" muito longo.';
    return null;
  }

  // ---------- Palavras (sermões) ----------

  /// Pastor e administrador revisam as de todos; o pregador vê e edita só as suas.
  bool _revisaPalavras(Request req) => Auth.contaDa(req)?.pode(Permissao.palavrasTodas) ?? false;

  Palavra? _palavraVisivel(Request req, String id) {
    final j = store.buscar('palavras', id);
    if (j == null) return null;
    final palavra = Palavra.fromJson(j);
    return _revisaPalavras(req) || palavra.autorId == Auth.contaDa(req)?.id ? palavra : null;
  }

  /// Para a lista: sem o texto e as versões (que podem ser grandes).
  Map<String, dynamic> _resumoPalavra(Palavra p) {
    final trechos = p.trechos;
    return {
      for (final e in p.toJson().entries)
        if (e.key != 'texto' && e.key != 'versoes' && e.key != 'decisoes') e.key: e.value,
      'situacao': p.situacao(diaIso(_agora())),
      'trechos': trechos.length,
      'versiculos': trechos.expand((t) => t.referencias).where((r) => r.projetavel).length,
      'pendencias': p.pendencias(),
      'versoes': p.versoes.length,
    };
  }

  /// Completa: o texto, as versões, os trechos analisados e o que falta para ficar pronta.
  Map<String, dynamic> _palavraCompleta(Palavra p) => {
        ...p.toJson(),
        'situacao': p.situacao(diaIso(_agora())),
        'pendencias': p.pendencias(),
        'trechos': [for (final t in p.trechos) t.toJson()],
        'minutosTopicos': minutosDosTopicos(p.texto),
      };

  /// GET /api/palavras?busca=…&serie=… — a busca procura no título, na série, no texto e nos
  /// versículos citados ("Jo 3", "Romanos 5.8").
  Response _listarPalavras(Request req) {
    final conta = Auth.contaDa(req);
    final todas = _revisaPalavras(req);
    final busca = req.url.queryParameters['busca'] ?? '';
    final serie = (req.url.queryParameters['serie'] ?? '').trim().toLowerCase();
    final lista = [
      for (final j in store.listar('palavras'))
        if (todas || j['autorId'] == conta?.id)
          if (Palavra.fromJson(j) case final p
              when (serie.isEmpty || p.serie.toLowerCase() == serie) && palavraCorresponde(p, busca))
            p,
    ]..sort((a, b) {
        // Sem data primeiro (rascunhos novos), depois da mais recente para a mais antiga.
        if (a.data.isEmpty != b.data.isEmpty) return a.data.isEmpty ? -1 : 1;
        final d = b.data.compareTo(a.data);
        return d != 0 ? d : (b.atualizadoEm ?? DateTime(2000)).compareTo(a.atualizadoEm ?? DateTime(2000));
      });
    return _json([for (final p in lista) _resumoPalavra(p)]);
  }

  Response _buscarPalavra(Request req, String id) {
    final palavra = _palavraVisivel(req, id);
    return palavra == null ? _erro(404, 'Palavra não encontrada.') : _json(_palavraCompleta(palavra));
  }

  /// Valida o que veio do painel e confere se pode ficar pronta.
  Palavra _palavraDoCorpo(Map<String, dynamic> corpo, {required Palavra base}) {
    final palavra = Palavra.fromJson({
      ...base.toJson(),
      for (final campo in ['titulo', 'data', 'cultoId', 'serie', 'minutos', 'pronta', 'texto', 'decisoes', 'ultimoEnsaio'])
        if (corpo.containsKey(campo)) campo: corpo[campo],
    });
    if (palavra.titulo.length > 120) throw const FormatException('Título muito longo (máximo 120 letras).');
    if (palavra.serie.length > 80) throw const FormatException('Nome da série muito longo (máximo 80 letras).');
    if (palavra.texto.length > Palavra.tamanhoMaximo) throw const FormatException('Texto muito longo.');
    if (palavra.pronta) {
      final falta = palavra.pendencias();
      if (falta.isNotEmpty) throw FormatException('Ainda não pode ficar pronta: ${falta.join(' ')}');
    }
    return palavra;
  }

  Future<Response> _criarPalavra(Request req) async {
    final conta = Auth.contaDa(req)!;
    try {
      final agora = _agora();
      final palavra = _palavraDoCorpo(await _corpo(req),
          base: Palavra(id: novoId(), titulo: '', autorId: conta.id, autorNome: conta.nome, criadoEm: agora, atualizadoEm: agora));
      await store.salvar('palavras', palavra.toJson());
      return _json(_palavraCompleta(palavra), status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on TypeError {
      return _erro(400, 'Dados inválidos.');
    }
  }

  Future<Response> _editarPalavra(Request req, String id) async {
    final atual = _palavraVisivel(req, id);
    if (atual == null) return _erro(404, 'Palavra não encontrada.');
    try {
      final editada = _palavraDoCorpo(await _corpo(req), base: atual);
      // Texto ou título mudou: guarda a versão anterior (as mais recentes primeiro).
      final mudou = editada.texto != atual.texto || editada.titulo != atual.titulo;
      final palavra = Palavra.fromJson({
        ...editada.toJson(),
        'atualizadoEm': _agora().toIso8601String(),
        'versoes': [
          if (mudou)
            VersaoPalavra(
              em: atual.atualizadoEm ?? atual.criadoEm ?? _agora(),
              por: Auth.contaDa(req)?.nome ?? '',
              titulo: atual.titulo,
              texto: atual.texto,
            ).toJson(),
          for (final v in atual.versoes.take(Palavra.maximoVersoes - (mudou ? 1 : 0))) v.toJson(),
        ],
      });
      await store.salvar('palavras', palavra.toJson());
      return _json(_palavraCompleta(palavra));
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on TypeError {
      return _erro(400, 'Dados inválidos.');
    }
  }

  Future<Response> _excluirPalavra(Request req, String id) async {
    final palavra = _palavraVisivel(req, id);
    if (palavra == null) return _erro(404, 'Palavra não encontrada.');
    await store.excluir('palavras', id);
    if (palavra.imagens.isNotEmpty) {
      await imagensPalavra.excluir(palavra.imagens.expand((i) => [i.arquivo, i.miniatura]));
      store.avisar('imagensPalavra');
    }
    return _json({'ok': true});
  }

  // ---------- Imagens das Palavras ----------

  /// Legenda limpa e sem repetir outra da mesma Palavra. Lança [FormatException].
  static String _legendaImagem(String legenda, Palavra palavra, {String? ignorar}) {
    final l = legenda.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (l.isEmpty) throw const FormatException('Escreva a legenda da imagem.');
    if (l.length > ImagemPalavra.tamanhoMaximoLegenda) {
      throw const FormatException('Legenda muito longa (máximo ${ImagemPalavra.tamanhoMaximoLegenda} letras).');
    }
    if (l.contains('[') || l.contains(']')) throw const FormatException('A legenda não pode ter colchetes.');
    if (palavra.imagens.any((i) => i.id != ignorar && chaveLegenda(i.legenda) == chaveLegenda(l))) {
      throw FormatException('Já existe uma imagem com a legenda "$l" nesta Palavra.');
    }
    return l;
  }

  Future<Response> _salvarImagensPalavra(Palavra palavra, List<ImagemPalavra> imagens) async {
    final nova = Palavra.fromJson({
      ...palavra.toJson(),
      'imagens': [for (final i in imagens) i.toJson()],
      'atualizadoEm': _agora().toIso8601String(),
    });
    await store.salvar('palavras', nova.toJson());
    store.avisar('imagensPalavra');
    return _json(_palavraCompleta(nova));
  }

  /// POST /api/palavras/<id>/imagens?legenda=… (corpo: JPG ou PNG) — a legenda vazia vira "Imagem N".
  Future<Response> _enviarImagemPalavra(Request req, String id) async {
    final palavra = _palavraVisivel(req, id);
    if (palavra == null) return _erro(404, 'Palavra não encontrada.');
    if (palavra.imagens.length >= ImagemPalavra.maximoPorPalavra) {
      return _erro(400, 'Esta Palavra já tem ${ImagemPalavra.maximoPorPalavra} imagens. Exclua uma para enviar outra.');
    }
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > ImagensPalavra.tamanhoMaximo) return _erro(413, 'Imagem maior que 10 MB.');
    try {
      var pedida = (req.url.queryParameters['legenda'] ?? '').trim();
      if (pedida.isEmpty) {
        var n = palavra.imagens.length + 1;
        while (palavra.imagens.any((i) => chaveLegenda(i.legenda) == chaveLegenda('Imagem $n'))) {
          n++;
        }
        pedida = 'Imagem $n';
      }
      final legenda = _legendaImagem(pedida, palavra);
      final bytes = await _lerBytes(req, ImagensPalavra.tamanhoMaximo);
      if (bytes == null) return _erro(413, 'Imagem maior que 10 MB.');
      final r = await imagensPalavra.salvar(bytes);
      // Relê a Palavra: o envio pode ter demorado e o texto pode ter sido salvo no meio.
      final atual = Palavra.fromJson(store.buscar('palavras', id) ?? palavra.toJson());
      final imagem = ImagemPalavra(
          id: novoId(), legenda: legenda, arquivo: r.arquivo, miniatura: r.miniatura, largura: r.largura, altura: r.altura);
      return await _salvarImagensPalavra(atual, [...atual.imagens, imagem]);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// PUT /api/palavras/<id>/imagens/<img> {legenda?, legendaNoTelao?} — as marcas no texto são
  /// trocadas pelo painel, no editor (o texto só muda quando o pregador salva).
  Future<Response> _editarImagemPalavra(Request req, String id, String img) async {
    final palavra = _palavraVisivel(req, id);
    if (palavra == null) return _erro(404, 'Palavra não encontrada.');
    final atual = palavra.imagens.where((i) => i.id == img).firstOrNull;
    if (atual == null) return _erro(404, 'Imagem não encontrada.');
    try {
      final corpo = await _corpo(req);
      final legenda = corpo['legenda'] is String ? _legendaImagem(corpo['legenda'] as String, palavra, ignorar: img) : null;
      final noTelao = corpo['legendaNoTelao'] is bool ? corpo['legendaNoTelao'] as bool : null;
      return await _salvarImagensPalavra(palavra, [
        for (final i in palavra.imagens) i.id == img ? i.copiar(legenda: legenda, legendaNoTelao: noTelao) : i,
      ]);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _excluirImagemPalavra(Request req, String id, String img) async {
    final palavra = _palavraVisivel(req, id);
    if (palavra == null) return _erro(404, 'Palavra não encontrada.');
    final atual = palavra.imagens.where((i) => i.id == img).firstOrNull;
    if (atual == null) return _erro(404, 'Imagem não encontrada.');
    final r = await _salvarImagensPalavra(palavra, [for (final i in palavra.imagens) if (i.id != img) i]);
    await imagensPalavra.excluir([atual.arquivo, atual.miniatura]);
    return r;
  }

  /// GET /api/palavras/<id>/imagens/<arquivo> — imagem ou miniatura para o painel (quem edita a
  /// Palavra) e para o tablet (quem projeta, só de Palavra pronta).
  Response _arquivoImagemPalavra(Request req, String id, String arquivo) {
    final j = store.buscar('palavras', id);
    if (j == null) return _erro(404, 'Palavra não encontrada.');
    final palavra = Palavra.fromJson(j);
    final conta = Auth.contaDa(req);
    final pode = _palavraVisivel(req, id) != null || (palavra.pronta && (conta?.pode(Permissao.projetar) ?? false));
    if (!pode) return _erro(404, 'Palavra não encontrada.');
    if (!palavra.imagens.any((i) => i.arquivo == arquivo || i.miniatura == arquivo)) return _erro(404, 'Imagem não encontrada.');
    return _arquivo(imagensPalavra.arquivo(arquivo));
  }

  /// POST /api/palavras/analisar {texto, decisoes} — prévia dos trechos e versículos no editor.
  Future<Response> _analisarPalavra(Request req) async {
    try {
      final corpo = await _corpo(req);
      final texto = corpo['texto'] as String? ?? '';
      if (texto.length > Palavra.tamanhoMaximo) return _erro(400, 'Texto muito longo.');
      final palavra = Palavra.fromJson({
        'id': '',
        'titulo': '',
        'texto': texto,
        'decisoes': corpo['decisoes'] ?? const {},
        'imagens': corpo['imagens'] ?? const [],
      });
      return _json({'trechos': [for (final t in palavra.trechos) t.toJson()], 'minutosTopicos': minutosDosTopicos(texto)});
    } on TypeError {
      return _erro(400, 'Dados inválidos.');
    }
  }

  /// POST /api/palavras/resumo {titulo, data, serie, texto, decisoes, autorNome} — resumo do sermão
  /// para o WhatsApp, com o que está no editor (sem precisar salvar antes).
  Future<Response> _resumoWhatsappPalavra(Request req) async {
    try {
      final corpo = await _corpo(req);
      final texto = corpo['texto'] as String? ?? '';
      if (texto.length > Palavra.tamanhoMaximo) return _erro(400, 'Texto muito longo.');
      final palavra = Palavra.fromJson({
        'id': '',
        'titulo': corpo['titulo'] ?? '',
        'data': corpo['data'] ?? '',
        'serie': corpo['serie'] ?? '',
        'autorNome': corpo['autorNome'] ?? Auth.contaDa(req)?.nome ?? '',
        'texto': texto,
        'decisoes': corpo['decisoes'] ?? const {},
      });
      return _json({'texto': resumoDaPalavra(palavra)});
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on TypeError {
      return _erro(400, 'Dados inválidos.');
    }
  }

  /// POST /api/palavras/importar?nome=sermao.docx (corpo: o arquivo) — devolve o texto para o editor.
  Future<Response> _importarPalavra(Request req) async {
    final nome = req.url.queryParameters['nome'] ?? '';
    final bytes = await _lerBytes(req, tamanhoMaximoImportacao);
    if (bytes == null) return _erro(413, 'Arquivo muito grande (máximo 10 MB).');
    try {
      final texto = textoDoArquivo(nome, bytes);
      if (texto.trim().isEmpty) return _erro(400, 'Não achei texto neste arquivo.');
      if (texto.length > Palavra.tamanhoMaximo) return _erro(400, 'Texto muito longo.');
      return _json({'texto': texto});
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// POST /api/palavras/google {link} — texto de um documento do Google Docs compartilhado com a
  /// conta de serviço do Google (a mesma da agenda).
  Future<Response> _importarGoogleDocs(Request req) async {
    final conta = agenda?.conta;
    if (conta == null || !conta.configurada) {
      return _erro(400, 'Para importar do Google Docs, ligue a conta de serviço do Google em Administração › Agenda.');
    }
    try {
      final link = (await _corpo(req))['link'] as String? ?? '';
      final texto = await DocumentosGoogle.daConta(conta.dados!).texto(link);
      if (texto.trim().isEmpty) return _erro(400, 'O documento está vazio.');
      if (texto.length > Palavra.tamanhoMaximo) return _erro(400, 'Texto muito longo.');
      return _json({'texto': texto});
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// GET /api/palavras/hoje — a Palavra para o tablet, como ele usa no culto. Sem parâmetros,
  /// a pronta de hoje (com mais de uma, a ligada ao culto pedido; senão, a atualizada por
  /// último). Com ?data=aaaa-mm-dd, a dessa data; ?listar=1 devolve só o resumo das prontas
  /// dela; ?id=<id> escolhe uma delas.
  Response _palavraDeHoje(Request req) {
    final q = req.url.queryParameters;
    final data = q['data'] ?? diaIso(_agora());
    final dia = DateTime.tryParse(data);
    if (dia == null || diaIso(dia) != data) return _erro(400, 'Data inválida.');
    final culto = q['culto'] ?? '';
    final prontas = [
      for (final j in store.listar('palavras'))
        if (j['pronta'] == true && j['data'] == data) Palavra.fromJson(j),
    ]..sort((a, b) => (b.atualizadoEm ?? DateTime(2000)).compareTo(a.atualizadoEm ?? DateTime(2000)));
    if (q['listar'] == '1') {
      return _json({
        'palavras': [for (final p in prontas) {'id': p.id, 'titulo': p.titulo, 'minutos': p.minutos}],
      });
    }
    // A troca feita no Modo Culto (POST /api/palavras/escolha-dia) vale para o dia, sem ?id.
    // A escolha pode ser uma Palavra pronta de qualquer data (já usada em outro dia).
    final salva = q['id'] == null ? (store.buscar('escolhasPalavra', data)?['palavraId'] as String?) : null;
    final daSalva = salva == null ? null : store.buscar('palavras', salva);
    final salvaPronta = daSalva != null && daSalva['pronta'] == true ? Palavra.fromJson(daSalva) : null;
    // Com ?id, a Palavra pedida pode ser de outra data (a troca aceita qualquer pronta).
    final pedida = q['id'] == null ? null : store.buscar('palavras', q['id']!);
    final escolhida = q['id'] != null
        ? (pedida != null && pedida['pronta'] == true ? Palavra.fromJson(pedida) : null)
        : salvaPronta ??
            prontas.where((p) => culto.isNotEmpty && p.cultoId == culto).firstOrNull ??
            prontas.firstOrNull;
    return _json({'palavra': escolhida == null ? null : PalavraDoCulto.de(escolhida).toJson()});
  }

  /// POST /api/palavras/escolha-dia  {data: aaaa-mm-dd, id: <Palavra pronta desse dia> | ""}
  /// Troca a Palavra atribuída ao dia (id vazio volta à escolha automática).
  Future<Response> _escolherPalavraDoDia(Request req) async {
    final corpo = await _corpo(req);
    final data = corpo['data'] as String? ?? '';
    final id = corpo['id'] as String? ?? '';
    final dia = DateTime.tryParse(data);
    if (dia == null || diaIso(dia) != data) return _erro(400, 'Data inválida.');
    if (id.isEmpty) {
      await store.excluir('escolhasPalavra', data);
      return _json({'data': data, 'palavraId': ''});
    }
    final palavra = store.buscar('palavras', id);
    if (palavra == null || palavra['pronta'] != true) {
      return _erro(400, 'Essa Palavra não está pronta.');
    }
    await store.salvar('escolhasPalavra', {'id': data, 'palavraId': id});
    return _json({'data': data, 'palavraId': id});
  }

  /// GET /api/palavras/prontas?busca=…&data=aaaa-mm-dd — todas as Palavras prontas (sem o texto),
  /// para o tablet listar por nome ou por dia. Mais recentes primeiro.
  Response _palavrasProntas(Request req) {
    final q = req.url.queryParameters;
    final data = q['data'] ?? '';
    final busca = q['busca'] ?? '';
    final lista = [
      for (final j in store.listar('palavras'))
        if (j['pronta'] == true)
          if (Palavra.fromJson(j) case final p
              when (data.isEmpty || p.data == data) && palavraCorresponde(p, busca))
            p,
    ]..sort((a, b) {
        final d = b.data.compareTo(a.data);
        return d != 0 ? d : a.titulo.compareTo(b.titulo);
      });
    return _json({
      'palavras': [
        for (final p in lista)
          {'id': p.id, 'titulo': p.titulo, 'data': p.data, 'serie': p.serie, 'autorNome': p.autorNome, 'minutos': p.minutos},
      ],
    });
  }

  // ---------- Modelos de roteiro do Modo Culto ----------

  List<ModeloRoteiro> _modelosRoteiro() => [
        for (final j in store.listar('roteiros'))
          if (_modeloValido(j) case final m?) m,
      ];

  static ModeloRoteiro? _modeloValido(Map<String, dynamic> j) {
    try {
      return ModeloRoteiro.fromJson(j);
    } on FormatException {
      return null;
    }
  }

  bool _podeEditarRoteiros(Request req) => Auth.contaDa(req)?.pode(Permissao.escalaPastoral) ?? false;

  Response _listarRoteiros(Request _) => _json([
        for (final m in _modelosRoteiro()..sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()))) m.toJson(),
      ]);

  /// Salva o modelo; se ele é o padrão, os outros deixam de ser.
  Future<Response> _salvarRoteiro(Request req, String id, {required bool novo}) async {
    if (!_podeEditarRoteiros(req)) return _erro(403, 'Só quem monta a escala pastoral altera os roteiros.');
    if (!novo && store.buscar('roteiros', id) == null) return _erro(404, 'Modelo não encontrado.');
    try {
      final modelo = ModeloRoteiro.fromJson({...await _corpo(req), 'id': id});
      final outros = _modelosRoteiro().where((m) => m.id != id);
      if (outros.any((m) => m.nome.toLowerCase() == modelo.nome.toLowerCase())) {
        return _erro(409, 'Já existe um modelo com este nome.');
      }
      for (final culto in modelo.cultos) {
        final dono = outros.where((m) => m.valePara(culto)).firstOrNull;
        if (dono != null) return _erro(409, 'O culto "$culto" já está no modelo "${dono.nome}".');
      }
      await store.salvarVarios('roteiros', [
        modelo.toJson(),
        if (modelo.padrao)
          for (final m in outros)
            if (m.padrao) ModeloRoteiro(id: m.id, nome: m.nome, itens: m.itens, cultos: m.cultos).toJson(),
      ]);
      await _auditar(req, tipo: 'roteiro', acao: novo ? 'roteiro-criado' : 'roteiro-editado',
          alvo: modelo.nome, detalhe: '${modelo.itens.length} item(ns)${modelo.padrao ? ' · modelo padrão' : ''}');
      return _json(modelo.toJson(), status: novo ? 201 : 200);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    } on TypeError {
      return _erro(400, 'Dados inválidos.');
    }
  }

  Future<Response> _criarRoteiro(Request req) => _salvarRoteiro(req, novoId(), novo: true);
  Future<Response> _editarRoteiro(Request req, String id) => _salvarRoteiro(req, id, novo: false);

  Future<Response> _excluirRoteiro(Request req, String id) async {
    if (!_podeEditarRoteiros(req)) return _erro(403, 'Só quem monta a escala pastoral altera os roteiros.');
    final atual = store.buscar('roteiros', id);
    if (!await store.excluir('roteiros', id)) return _erro(404, 'Modelo não encontrado.');
    await _auditar(req, tipo: 'roteiro', acao: 'roteiro-excluido',
        alvo: atual?['nome'] as String? ?? id, detalhe: 'Modelo excluído');
    return _json({'ok': true});
  }

  // ---------- Escalas (pastoral e louvor) ----------

  bool _podeEditarRepertorio(Request req) => Auth.contaDa(req)?.pode(Permissao.escalaLouvor) ?? false;

  /// As observações internas só vão para quem edita o repertório.
  Response _listarRepertorio(Request req) {
    final editor = _podeEditarRepertorio(req);
    return _json([
      for (final m in store.listar('repertorio')) editor ? m : ({...m}
        ..remove('observacoesInternas')..remove('biografiaCantor')..remove('biografiaCompositor')
        ..remove('cantorIds')..remove('compositorIds')..remove('sugestao')),
    ]);
  }

  Response _listarArtistasRepertorio(Request req) {
    if (!_podeEditarRepertorio(req)) return _semPermissaoEscala(TipoEscala.louvor);
    return _json(store.listar('artistasRepertorio'));
  }

  Future<Response> _criarArtistaRepertorio(Request req) => _salvarArtistaRepertorio(req, novoId(), novo: true);
  Future<Response> _editarArtistaRepertorio(Request req, String id) => _salvarArtistaRepertorio(req, id, novo: false);

  Future<Response> _salvarArtistaRepertorio(Request req, String id, {required bool novo}) =>
      store.serializarRepertorio(() => _salvarArtistaRepertorioSerializado(req, id, novo: novo));

  /// Exclusão administrativa: remove o perfil e desvincula das músicas, sem apagar o nome cantado.
  Future<Response> _excluirArtistaRepertorio(Request req, String id) => store.serializarRepertorio(() async {
    if (!(Auth.contaDa(req)?.pode(Permissao.admin) ?? false)) {
      return _erro(403, 'Só a Administração exclui artistas do repertório.');
    }
    final atual = store.buscar('artistasRepertorio', id);
    if (atual == null) return _erro(404, 'Artista não encontrado.');
    final alteradas = <Map<String, dynamic>>[];
    for (final m in store.listar('repertorio')) {
      final cantores = (m['cantorIds'] as List? ?? const []).whereType<String>().toList();
      final compositores = (m['compositorIds'] as List? ?? const []).whereType<String>().toList();
      if (!cantores.contains(id) && !compositores.contains(id)) continue;
      final nova = {...m,
        'cantorIds': [for (final v in cantores) if (v != id) v],
        'compositorIds': [for (final v in compositores) if (v != id) v]};
      if ((nova['cantorIds'] as List).isEmpty) nova.remove('cantorIds');
      if ((nova['compositorIds'] as List).isEmpty) nova.remove('compositorIds');
      alteradas.add(nova);
    }
    if (alteradas.isNotEmpty) await store.salvarVarios('repertorio', alteradas);
    await store.excluir('artistasRepertorio', id);
    await _auditar(req, tipo: 'repertorio', acao: 'artista-excluido', alvo: atual['nome'] as String,
        detalhe: 'Perfil excluído pela Administração; vínculo removido de ${alteradas.length} música(s)');
    return _json({'ok': true, 'musicas': alteradas.length});
  });

  Future<Response> _salvarArtistaRepertorioSerializado(Request req, String id, {required bool novo}) async {
    if (!_podeEditarRepertorio(req)) return _semPermissaoEscala(TipoEscala.louvor);
    final anterior = store.buscar('artistasRepertorio', id);
    if (!novo && anterior == null) return _erro(404, 'Artista não encontrado.');
    try {
      final artista = validarArtistaRepertorio({...?anterior, ...await _corpo(req), 'id': id});
      await store.salvar('artistasRepertorio', artista);
      await _auditar(req, tipo: 'repertorio', acao: novo ? 'artista-cadastrado' : 'artista-editado',
          alvo: artista['nome'] as String, detalhe: 'Perfil interno do artista ${novo ? 'cadastrado' : 'atualizado'}');
      return _json(artista, status: novo ? 201 : 200);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  void _validarArtistasDaMusica(RepertorioMusica musica) {
    for (final id in {...musica.cantorIds, ...musica.compositorIds}) {
      if (store.buscar('artistasRepertorio', id) == null) throw const FormatException('Artista vinculado não encontrado.');
    }
  }

  /// Repertório por id; um registro que não abre mais (editado à mão) só fica de fora.
  Map<String, RepertorioMusica> _repertorioPorId() => {
        for (final d in store.listar('repertorio'))
          if (_musicaOuNulo(d) case final m?) m.id: m,
      };

  static RepertorioMusica? _musicaOuNulo(Map<String, dynamic> d) {
    try {
      return RepertorioMusica.fromJson(d);
    } on FormatException {
      return null;
    }
  }

  /// Primeira nota da música no tom em que o culto vai cantar ('' se ninguém cadastrou).
  static String _primeiraNota(Musica m, Map<String, RepertorioMusica> repertorio) {
    final r = repertorio[m.repertorioId];
    return r == null ? '' : primeiraNotaNoTom(r.primeiraNota, r.tomPadrao, m.tom);
  }

  static List<Map<String, dynamic>> _musicasParaTela(List<Musica> musicas, Map<String, RepertorioMusica> repertorio) => [
        for (final m in musicas)
          {...m.toJson(), if (_primeiraNota(m, repertorio) case final nota when nota.isNotEmpty) 'primeiraNota': nota},
      ];

  /// Uso de cada música em cultos até hoje: a data mais recente e quantas vezes nos últimos 12 meses.
  /// Com [ministroId], conta só os cultos em que essa pessoa foi ministro.
  Map<String, ({String ultima, int vezes})> _usoDoRepertorio({String? ministroId}) {
    final hoje = diaEscala(_agora());
    final umAno = diaEscala(_agora().subtract(const Duration(days: 365)));
    final uso = <String, ({String ultima, int vezes})>{};
    for (final c in _cultosVisiveis()) {
      if (!c.escalaLouvor || c.data.compareTo(hoje) > 0) continue;
      if (ministroId != null && !(c.da(TipoEscala.louvor)['Ministro'] ?? const <String>[]).contains(ministroId)) continue;
      for (final id in {for (final m in c.musicas) if (m.repertorioId.isNotEmpty) m.repertorioId}) {
        final atual = uso[id];
        uso[id] = (
          ultima: atual == null || c.data.compareTo(atual.ultima) > 0 ? c.data : atual.ultima,
          vezes: (atual?.vezes ?? 0) + (c.data.compareTo(umAno) >= 0 ? 1 : 0),
        );
      }
    }
    return uso;
  }

  /// GET /api/repertorio/uso — {id: {ultima, vezes}} para o seletor de músicas da escala.
  Response _listarUsoRepertorio(Request _) => _json({
        for (final e in _usoDoRepertorio().entries) e.key: {'ultima': e.value.ultima, 'vezes': e.value.vezes},
      });

  /// Cultos com escala do louvor até hoje, do mais recente para o mais antigo.
  List<CultoEscala> _cultosLouvorAteHoje() {
    final hoje = diaEscala(_agora());
    return _cultosVisiveis()
        .where((c) => c.escalaLouvor && c.data.compareTo(hoje) <= 0)
        .toList()
      ..sort((a, b) {
        final ordem = '${b.data} ${b.hora}'.compareTo('${a.data} ${a.hora}');
        return ordem != 0 ? ordem : a.id.compareTo(b.id);
      });
  }

  /// Último tom (não vazio) em que cada música foi cantada com [ministroId] como ministro.
  Map<String, ({String tom, String data})> _tonsDoMinistro(String ministroId) {
    final tons = <String, ({String tom, String data})>{};
    for (final c in _cultosLouvorAteHoje()) {
      if (!(c.da(TipoEscala.louvor)['Ministro'] ?? const <String>[]).contains(ministroId)) continue;
      for (final m in c.musicas) {
        if (m.repertorioId.isEmpty || m.tom.trim().isEmpty) continue;
        tons.putIfAbsent(m.repertorioId, () => (tom: m.tom.trim(), data: c.data));
      }
    }
    return tons;
  }

  /// GET /api/repertorio/tons?ministro=<id> — {repertorioId: {tom, data}} do ministro do culto.
  Response _tonsDoMinistroRepertorio(Request req) {
    final ministro = req.url.queryParameters['ministro'] ?? '';
    if (ministro.isEmpty) return _json(<String, dynamic>{});
    return _json({
      for (final e in _tonsDoMinistro(ministro).entries) e.key: {'tom': e.value.tom, 'data': e.value.data},
    });
  }

  /// GET /api/minha-escala/repertorio/<id>/historico — o mesmo histórico, para o ministro escolher as músicas.
  Response _historicoTonsMinistro(Request req, String id) {
    if (!_podeNaConta(req, Permissao.musicasMinistro)) return _erro(403, 'Somente o ministro pode consultar o histórico aqui.');
    return _historicoTonsRepertorio(req, id);
  }

  /// Tons das ocorrências vinculadas à música nas escalas até hoje.
  Response _historicoTonsRepertorio(Request _, String id) {
    if (store.buscar('repertorio', id) == null) return _erro(404, 'Música não encontrada.');
    final nomes = _nomesEscala();
    final cultos = _cultosLouvorAteHoje();
    return _json([
      for (final c in cultos)
        for (final m in c.musicas.where((m) => m.repertorioId == id))
          {
            'cultoId': c.id, 'data': c.data, 'hora': c.hora, 'nome': c.nome, 'tom': m.tom,
            'ministros': [
              for (final pessoa in c.da(TipoEscala.louvor)['Ministro'] ?? const <String>[])
                {'id': pessoa, 'nome': _nomeDe(nomes)(pessoa)},
            ],
          },
    ]);
  }

  /// GET /api/repertorio/youtube?link=… — título e cantor sugeridos pelo vídeo, para a ficha da música.
  Future<Response> _infoYoutubeRepertorio(Request req) async {
    if (!_podeEditarRepertorio(req)) return _semPermissaoEscala(TipoEscala.louvor);
    return _buscarInfoYoutube(req.url.queryParameters['link'] ?? '');
  }

  /// GET /api/minha-escala/sugestoes/youtube?link=… — mesmo preenchimento para quem sugere,
  /// sem exigir a permissão de editar o repertório.
  Future<Response> _infoYoutubeSugestao(Request req) async {
    if (!_podeSugerirLouvor(req)) return _erro(403, 'Somente integrantes ativos do louvor com conta vinculada podem sugerir.');
    if (!_limiteYoutubeSugestao.permitir(Auth.contaDa(req)!.id)) {
      return _erro(429, 'Aguarde alguns minutos antes de buscar outro vídeo.');
    }
    return _buscarInfoYoutube(req.url.queryParameters['link'] ?? '');
  }

  Future<Response> _buscarInfoYoutube(String link) async {
    final id = idVideoYoutube(link);
    if (id == null) return _erro(400, 'Esse link não é de um vídeo do YouTube.');
    final info = await buscarInfoYoutube(id, cliente: clienteYoutube);
    if (info == null) return _erro(404, 'Não deu para ler os dados desse vídeo. Preencha o título e o cantor à mão.');
    return _json(info.toJson());
  }

  Map<String, dynamic> _statusEditadoRepertorio(Map<String, dynamic> corpo, {Map<String, dynamic>? anterior}) {
    if (!corpo.containsKey('status')) return corpo;
    final status = corpo['status'];
    if (status != 'OK' && status != 'Inativo' && status != 'Em análise' && status != 'Sugestão') {
      // Edições por clientes antigos que reenviam o registro inteiro não reclassificam o CSV.
      if (anterior != null && status == anterior['status']) return corpo;
      throw const FormatException('Escolha um status válido: OK, Inativo, Em análise ou Sugestão.');
    }
    if (status == 'Sugestão' && anterior?['sugestao'] == null) {
      throw const FormatException('O status Sugestão é exclusivo de músicas enviadas pelos integrantes.');
    }
    return {...corpo, 'ativo': status == 'OK'};
  }

  Future<Response> _criarMusicaRepertorio(Request req) => store.serializarRepertorio(() => _criarMusicaRepertorioSerializada(req));

  void _recusarBiografiasNaMusica(Map<String, dynamic> corpo) {
    if (corpo.containsKey('biografiaCantor') || corpo.containsKey('biografiaCompositor')) {
      throw const FormatException('Edite a biografia no cadastro de Cantores e compositores, não na música. Atualize a página.');
    }
  }

  Future<Response> _criarMusicaRepertorioSerializada(Request req) async {
    if (!_podeEditarRepertorio(req)) return _semPermissaoEscala(TipoEscala.louvor);
    try {
      final corpo = _statusEditadoRepertorio(await _corpo(req));
      _recusarBiografiasNaMusica(corpo);
      final musica = RepertorioMusica.fromJson({...corpo, 'id': novoId(), 'sugestao': null});
      _validarArtistasDaMusica(musica);
      final chave = chaveRepertorio(musica.titulo, musica.cantor);
      if (store.listar('repertorio').any((m) => chaveRepertorio(m['titulo'] as String, m['cantor'] as String) == chave)) {
        return _erro(409, 'Esta música já está no repertório.');
      }
      await store.salvar('repertorio', musica.toJson());
      await _auditar(req, tipo: 'repertorio', acao: 'musica-cadastrada',
          alvo: _alvoMusica(musica.titulo, musica.cantor), detalhe: 'Música cadastrada no repertório');
      return _json(musica.toJson(), status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _editarMusicaRepertorio(Request req, String id) async {
    RepertorioMusica? deliberada;
    final resposta = await store.serializarRepertorio(() =>
        _editarMusicaRepertorioSerializada(req, id, aoDeliberar: (musica) => deliberada = musica));
    if (deliberada != null) await _notificarSolicitanteSugestao(deliberada!, recebimento: false);
    return resposta;
  }

  Map<String, dynamic>? _analiseSugestao(Request req, Map<String, dynamic> atual, Map<String, dynamic> corpo) {
    final anterior = atual['sugestao'] as Map?;
    if (anterior == null) return null;
    final resultado = Map<String, dynamic>.from(anterior);
    final status = corpo['status'] ?? atual['status'];
    final situacao = switch (status) {
      'OK' => 'Aprovada', 'Em análise' || 'Sugestão' => 'Em análise',
      'Inativo' when anterior['situacao'] != 'Aprovada' => 'Não aprovada',
      _ => anterior['situacao'],
    };
    final mudou = situacao != anterior['situacao'];
    if (!mudou && !corpo.containsKey('justificativaSugestao')) return resultado;
    final justificativa = corpo['justificativaSugestao'] ?? (mudou ? '' : anterior['justificativa']);
    if (justificativa is! String || justificativa.trim().length > 2000 ||
        (situacao == 'Não aprovada' && justificativa.trim().isEmpty)) {
      throw const FormatException('Informe uma justificativa (até 2000 caracteres) para não aprovar a sugestão.');
    }
    if (!mudou && justificativa.trim() == anterior['justificativa']) return resultado;
    return {...resultado, 'situacao': situacao, 'justificativa': justificativa.trim(),
      if (mudou) ...{'notificacaoDecisaoId': novoId(),
        'notificacaoDecisao': situacao == 'Em análise' ? 'nao_aplicavel' : 'pendente'},
      'avaliadaEm': situacao == 'Em análise' ? '' : _agora().toIso8601String(),
      'avaliadaPor': Auth.contaDa(req)!.id};
  }

  Future<Response> _editarMusicaRepertorioSerializada(Request req, String id,
      {void Function(RepertorioMusica)? aoDeliberar}) async {
    if (!_podeEditarRepertorio(req)) return _semPermissaoEscala(TipoEscala.louvor);
    final atual = store.buscar('repertorio', id);
    if (atual == null) return _erro(404, 'Música não encontrada.');
    try {
      final corpo = _statusEditadoRepertorio(await _corpo(req), anterior: atual);
      _recusarBiografiasNaMusica(corpo);
      final musica = RepertorioMusica.fromJson({...atual, ...corpo, 'id': id,
        if (atual['sugestao'] != null) 'ativo': (corpo['status'] ?? atual['status']) == 'OK',
        'sugestao': _analiseSugestao(req, atual, corpo)});
      _validarArtistasDaMusica(musica);
      final chave = chaveRepertorio(musica.titulo, musica.cantor);
      if (store.listar('repertorio').any((m) => m['id'] != id &&
          chaveRepertorio(m['titulo'] as String, m['cantor'] as String) == chave)) {
        return _erro(409, 'Esta música já está no repertório.');
      }
      await store.salvar('repertorio', musica.toJson());
      final detalhe = Auditoria.diffRepertorio(atual, musica.toJson());
      if (detalhe != null) {
        await _auditar(req, tipo: 'repertorio', acao: 'musica-editada',
            alvo: _alvoMusica(musica.titulo, musica.cantor), detalhe: detalhe);
      }
      final situacao = musica.sugestao?['situacao'];
      if (musica.sugestao != null && situacao != (atual['sugestao'] as Map?)?['situacao'] &&
          (situacao == 'Aprovada' || situacao == 'Não aprovada')) {
        aoDeliberar?.call(musica);
      }
      return _json(store.buscar('repertorio', id)!);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Exclusão administrativa de música ou sugestão; cultos que já usam a música preservam o histórico.
  Future<Response> _excluirMusicaRepertorio(Request req, String id) => store.serializarRepertorio(() async {
    if (!(Auth.contaDa(req)?.pode(Permissao.admin) ?? false)) {
      return _erro(403, 'Só a Administração exclui músicas ou sugestões do repertório.');
    }
    final atual = store.buscar('repertorio', id);
    if (atual == null) return _erro(404, 'Música não encontrada.');
    final usos = store.listar('escalas').where((c) =>
        (c['musicas'] as List? ?? const []).any((m) => m is Map && m['repertorioId'] == id)).length;
    if (usos > 0) {
      return _erro(409, 'Esta música está em $usos culto(s) da escala. Marque como Inativo em vez de excluir.');
    }
    final eraSugestao = atual['sugestao'] != null;
    await store.excluir('repertorio', id);
    await _auditar(req, tipo: 'repertorio', acao: eraSugestao ? 'sugestao-excluida' : 'musica-excluida',
        alvo: _alvoMusica(atual['titulo'] as String, atual['cantor'] as String),
        detalhe: eraSugestao ? 'Sugestão excluída pela Administração' : 'Música excluída pela Administração');
    return _json({'ok': true, 'sugestao': eraSugestao});
  });

  /// Prévia e importação usam a mesma identificação (título + cantor), sem sobrescrever registros existentes;
  /// a única exceção é preencher o link de uma música já cadastrada sem link (ou só com o título do vídeo,
  /// que é o que sobra da coluna "Link Versão" quando a planilha é exportada).
  Future<Response> _processarImportacaoRepertorio(Request req, {required bool salvar}) =>
      store.serializarRepertorio(() => _processarImportacaoRepertorioSerializada(req, salvar: salvar));

  Future<Response> _processarImportacaoRepertorioSerializada(Request req, {required bool salvar}) async {
    if (!_podeEditarRepertorio(req)) return _semPermissaoEscala(TipoEscala.louvor);
    final csv = (await _corpo(req))['csv'];
    if (csv is! String || csv.length > 2 * 1024 * 1024) return _erro(400, 'CSV inválido ou grande demais.');
    try {
      final lidas = lerRepertorioCsv(csv);
      final existentes = {
        for (final m in store.listar('repertorio'))
          chaveRepertorio(m['titulo'] as String, m['cantor'] as String): m,
      };
      final chaves = {...existentes.keys};
      final novas = <RepertorioMusica>[];
      final comLink = <Map<String, dynamic>>[];
      var repetidas = 0;
      for (final m in lidas) {
        final chave = chaveRepertorio(m.titulo, m.cantor);
        final atual = existentes.remove(chave);
        bool link(String? r) => RegExp(r'^https?://', caseSensitive: false).hasMatch(r ?? '');
        if (atual != null && !link(atual['referencia'] as String?) && link(m.referencia)) {
          comLink.add({...atual, 'referencia': m.referencia});
        } else if (!chaves.add(chave)) {
          repetidas++;
        } else {
          novas.add(m.comId(novoId()));
        }
      }
      if (salvar && (novas.isNotEmpty || comLink.isNotEmpty)) {
        await store.salvarVarios('repertorio', [for (final m in novas) m.toJson(), ...comLink]);
        await _auditar(req, tipo: 'repertorio', acao: 'repertorio-importado', alvo: 'Importação de planilha',
            detalhe: '${novas.length} música(s) nova(s), ${comLink.length} link(s) preenchido(s), '
                '$repetidas já no repertório');
      }
      // Também retoma uma migração interrompida quando o CSV só contém músicas repetidas.
      if (salvar) await migrarBiografiasSerializadas(store);
      return _json({
        if (salvar) 'importadas': novas.length else 'novas': novas.length,
        'links': comLink.length,
        'repetidas': repetidas,
        'musicas': [for (final m in novas) salvar ? store.buscar('repertorio', m.id)! : m.toJson()],
      });
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _previaRepertorio(Request req) => _processarImportacaoRepertorio(req, salvar: false);
  Future<Response> _importarRepertorio(Request req) => _processarImportacaoRepertorio(req, salvar: true);

  List<CultoEscala> _cultos() => [for (final d in store.listar('escalas')) CultoEscala.fromJson(d)]
    ..sort((a, b) => '${a.data} ${a.hora}'.compareTo('${b.data} ${b.hora}'));

  /// Regras atuais só afetam hoje em diante; passado usa a participação registrada.
  CultoEscala _participacaoCulto(CultoEscala c) {
    final configuracoes = cfg;
    if (configuracoes == null || c.data.compareTo(diaEscala(_agora())) < 0) return c;
    final regras = configuracoes.cultosEscalas;
    var regra = regras['${c.dia.weekday}@${c.hora}'] as Map?;
    if (regra == null) {
      final horarios = horariosDosCultos(configuracoes.siteCultos).where((h) => h.diaSemana == c.dia.weekday).toList();
      // O horário do site pode ter mudado depois de gerar o mês. Só associa
      // pelo dia/nome quando é inequívoco; encontros extras com outro nome e
      // dias com vários horários não herdam a configuração de outro culto.
      if (horarios.length == 1 && horarios.single.nome == c.nome) {
        final horario = horarios.single;
        regra = regras['${horario.diaSemana}@${horario.hora}'] as Map?;
      }
    }
    return c.copiar(participacao: {for (final t in TipoEscala.values) t: regra?[t.name] != false});
  }

  /// Persiste a participação vigente sem alterar alocações, músicas ou passado.
  /// Também roda ao iniciar, para alcançar configurações salvas antes da atualização.
  Future<void> sincronizarParticipacaoCultos() async {
    if (cfg == null) return;
    final hoje = diaEscala(_agora());
    final alterados = <Map<String, dynamic>>[];
    for (final culto in _cultos().where((c) => c.data.compareTo(hoje) >= 0)) {
      final novo = _participacaoCulto(culto);
      if (TipoEscala.values.any((t) => novo.participa(t) != culto.participa(t))) {
        alterados.add(novo.toJson());
      }
    }
    if (alterados.isNotEmpty) await store.salvarVarios('escalas', alterados);
  }

  List<CultoEscala> _cultosVisiveis() => [
    for (final c in _cultos().map(_participacaoCulto))
      if (c.participaDeAlguma) c,
  ];

  List<Indisponibilidade> _indisponibilidades() =>
      [for (final d in store.listar('indisponibilidades')) Indisponibilidade.fromJson(d)];

  Map<String, Membro> _membrosPorId() => {for (final m in _membros()) m.id: m};

  /// Quem pode aparecer numa escala: membros (pelo cadastro) e convidados escritos pelo nome.
  Map<String, String> _nomesEscala() => {
        for (final d in store.listar('convidados')) d['id'] as String: d['nome'] as String,
        for (final m in _membros()) m.id: m.nome,
      };

  static String Function(String) _nomeDe(Map<String, String> nomes) => (id) => nomes[id] ?? '(pessoa removida)';

  static Permissao _permissaoVer(TipoEscala tipo) => switch (tipo) {
        TipoEscala.pastoral => Permissao.verPastoral,
        TipoEscala.louvor => Permissao.verLouvor,
        TipoEscala.infantil => Permissao.verInfantil,
        TipoEscala.recepcao => Permissao.verRecepcao,
      };

  static Permissao _permissaoMontar(TipoEscala tipo) => switch (tipo) {
        TipoEscala.pastoral => Permissao.escalaPastoral,
        TipoEscala.louvor => Permissao.escalaLouvor,
        TipoEscala.infantil => Permissao.escalaInfantil,
        TipoEscala.recepcao => Permissao.escalaRecepcao,
      };

  /// Montar esta escala (quem serve em cada função; no louvor, também as músicas).
  bool _podeEscala(Request req, TipoEscala tipo) => Auth.contaDa(req)?.pode(_permissaoMontar(tipo)) ?? false;

  /// Escalas que a conta pode ver: as outras não saem do servidor (nem nomes, nem avisos, nem PDF).
  Set<TipoEscala> _escalasVisiveis(Request req) => {
        for (final t in TipoEscala.values)
          if (Auth.contaDa(req)?.pode(_permissaoVer(t)) ?? false) t,
      };

  /// Gerar os cultos do mês, criar culto extra e editar os dados do culto (excluir fica com a pastoral).
  bool _podeCultos(Request req) => Auth.contaDa(req)?.pode(Permissao.cultos) ?? false;

  static Response get _semPermissaoCultos => _erro(403, 'Seu perfil não pode gerar, criar ou editar cultos.');

  bool _podeAlgumaEscala(Request req) => TipoEscala.values.any((t) => _podeEscala(req, t));

  static Response _semPermissaoEscala(TipoEscala? tipo) => _erro(403,
      tipo == null ? 'Seu perfil não pode montar escalas.' : 'Seu perfil não pode alterar a escala ${tipo.complemento}.');

  /// "2026-11" → (2026, 11).
  static ({int ano, int mes})? _mesDe(Object? v) {
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(v is String ? v : '');
    if (m == null) return null;
    final mes = int.parse(m.group(2)!);
    return mes < 1 || mes > 12 ? null : (ano: int.parse(m.group(1)!), mes: mes);
  }

  static String _prefixoMes(int ano, int mes) => '$ano-${mes.toString().padLeft(2, '0')}';

  /// Culto como o painel e o tablet mostram: nomes e avisos já resolvidos por função, só nas
  /// escalas [visiveis] (as outras nem aparecem no JSON).
  /// [internas]: escalas cuja observação interna a conta vê (as que ela monta); vazio no Modo Culto.
  Map<String, dynamic> _cultoParaTela(CultoEscala original, Map<String, String> nomes, List<Indisponibilidade> ind,
      {required Set<TipoEscala> visiveis, Set<TipoEscala> internas = const {}, Map<String, RepertorioMusica>? repertorio}) {
    final c = original.soComEscalas(visiveis);
    final notasInternas = {
      for (final e in c.observacoesInternas.entries) if (internas.contains(e.key)) e.key.name: e.value,
    };
    return {
        ...c.toJson()
          ..removeWhere((k, _) => TipoEscala.values.any((t) => k == t.name && !visiveis.contains(t)))
          ..remove('observacoesInternas'),
        if (notasInternas.isNotEmpty) 'observacoesInternas': notasInternas,
        'musicas': c.escalaLouvor && visiveis.contains(TipoEscala.louvor)
            ? _musicasParaTela(c.musicas, repertorio ?? _repertorioPorId())
            : [],
        'rotulo': rotuloDia(c.data),
        'horaTexto': horaCurtaEscala(c.hora),
        'funcoes': {for (final t in TipoEscala.values) if (visiveis.contains(t)) t.name: c.funcoes(t)},
        for (final t in TipoEscala.values)
          if (visiveis.contains(t))
          t.name: {
            for (final f in c.funcoes(t))
              f: [
                for (final id in c.da(t)[f] ?? const <String>[])
                  {
                    'id': id,
                    'nome': nomes[id] ?? '(pessoa removida)',
                    if (id.startsWith(prefixoConvidado)) 'convidado': true,
                    if (avisoDaPessoa(c, t, f, id, ind) case final aviso?) 'aviso': aviso,
                  },
              ],
          },
      };
  }

  /// GET /api/escalas?mes=aaaa-mm — cultos do mês com as escalas que a conta pode ver, avisos e
  /// textos do WhatsApp.
  Response _listarEscalas(Request req) {
    final agora = _agora();
    final mes = _mesDe(req.url.queryParameters['mes']) ?? (ano: agora.year, mes: agora.month);
    final prefixo = _prefixoMes(mes.ano, mes.mes);
    final membros = _membrosPorId();
    final nomes = _nomesEscala();
    final ind = _indisponibilidades();
    final nome = _nomeDe(nomes);
    final visiveis = _escalasVisiveis(req);
    final cultosDoMes = _cultosVisiveis().where((c) => c.data.startsWith(prefixo)).toList();
    // Avisos de conflito ("também na porta") só entre as escalas que a conta vê.
    final cultos = [for (final c in cultosDoMes) c.soComEscalas(visiveis)];
    final repertorio = _repertorioPorId();
    final estadosSemanas = _estadosSemanas();
    final editor = _podeAlgumaEscala(req);
    final monta = [for (final t in TipoEscala.values) if (_podeEscala(req, t)) t];
    return _json({
      'mes': prefixo,
      'titulo': '${nomesMeses[mes.mes - 1]} de ${mes.ano}',
      'horariosConfigurados': horariosDosCultos(cfg?.siteCultos ?? '').isNotEmpty,
      // Controle do DiakoPlayer: o painel mostra "Abrir no DiakoPlayer" nas músicas do louvor.
      if ((cfg?.diakoPlayerUrl ?? '').isNotEmpty) 'diakoPlayerUrl': cfg!.diakoPlayerUrl,
      'cultos': [for (final c in cultos) _cultoParaTela(c, nomes, ind, visiveis: visiveis, internas: monta.toSet(), repertorio: repertorio)],
      'avisos': {
        for (final t in TipoEscala.values)
          if (visiveis.contains(t))
            t.name: [for (final a in avisosDoMes(cultos, t, nome, ind)) {'tipo': a.tipo, 'titulo': a.titulo, 'texto': a.texto}],
      },
      'whatsapp': {
        for (final t in TipoEscala.values)
          if (visiveis.contains(t))
            t.name: textoEscalaWhatsapp(cultos, t, mes.mes, nome),
      },
      // Em elaboração ou firme, por escala e semana (segunda-feira); sem registro é firme.
      'semanas': {
        for (final t in TipoEscala.values)
          if (visiveis.contains(t))
            t.name: {
              for (final semana in {for (final c in cultos) segundaDaSemana(c.data)})
                semana: _semanaFirmeEm(estadosSemanas, t, semana) ? _semanaFirme : _semanaElaboracao,
            },
      },
      // As escalas que a conta vê, na ordem das abas.
      'escalas': [for (final t in TipoEscala.values) if (visiveis.contains(t)) {'id': t.name, 'nome': t.nome, 'titulo': t.titulo}],
      // Nomes de quem pode ser escalado: só para quem monta escala, e só nas escalas que monta.
      'pessoas': editor
          ? ([
              for (final m in membros.values)
                if (m.ativo) {'id': m.id, 'nome': m.nome, for (final t in monta) t.name: podeServir(m, t)},
              // Convidados já escalados no mês, para continuar marcados (ou sair) no seletor.
              for (final id in {for (final c in cultos) for (final s in c.servindo) s.membroId})
                if (id.startsWith(prefixoConvidado) && nomes[id] != null)
                  {'id': id, 'nome': nomes[id], 'convidado': true, for (final t in monta) t.name: true},
            ]..sort((a, b) => (a['nome'] as String).compareTo(b['nome'] as String)))
          : const [],
      'indisponibilidades': [
        for (final i in ind)
          if (i.ate.compareTo('$prefixo-01') >= 0 && i.de.compareTo('$prefixo-31') <= 0) {...i.toJson(), 'nome': nome(i.membroId)},
      ],
      'pode': {
        for (final t in TipoEscala.values) t.name: _podeEscala(req, t),
        'cultos': _podeCultos(req),
      },
    });
  }

  /// GET /api/escalas/hoje — cultos de hoje para o tablet; sem culto hoje, o próximo em até 7
  /// dias. Com ?todos=1, todos os de hoje em diante (para o tablet escolher qual operar).
  /// Com ?data=aaaa-mm-dd, os cultos desse dia (passado ou futuro), para consultar a escala.
  Response _escalaDeHoje(Request req) {
    final hoje = diaEscala(_agora());
    final limite = diaEscala(_agora().add(const Duration(days: 7)));
    final cultos = _cultosVisiveis();
    final dataPedida = req.url.queryParameters['data'];
    var lista = cultos.where((c) => c.data == hoje).toList();
    var ehHoje = lista.isNotEmpty;
    if (dataPedida != null) {
      final dia = DateTime.tryParse(dataPedida);
      if (dia == null || diaIso(dia) != dataPedida) return _erro(400, 'Data inválida.');
      lista = cultos.where((c) => c.data == dataPedida).toList()..sort((a, b) => a.hora.compareTo(b.hora));
      ehHoje = dataPedida == hoje;
    } else if (req.url.queryParameters['todos'] == '1') {
      lista = cultos.where((c) => c.data.compareTo(hoje) >= 0).toList()
        ..sort((a, b) => a.data == b.data ? a.hora.compareTo(b.hora) : a.data.compareTo(b.data));
    } else if (!ehHoje) {
      final proximo = cultos.where((c) => c.data.compareTo(hoje) > 0 && c.data.compareTo(limite) <= 0).firstOrNull;
      lista = [if (proximo != null) ...cultos.where((c) => c.data == proximo.data)];
    }
    final nomes = _nomesEscala();
    final ind = _indisponibilidades();
    final modelos = _modelosRoteiro();
    final padrao = modelos.where((m) => m.padrao).firstOrNull;
    return _json({
      'hoje': ehHoje,
      'cultos': [
        for (final c in lista)
          {
            ..._cultoParaTela(c, nomes, ind, visiveis: _escalasVisiveis(req)),
            // Modelo de roteiro do Modo Culto (o do culto, senão o padrão; sem nenhum, o do sistema).
            if (modeloDoCulto(modelos, c.nome) case final m?) 'roteiro': [for (final i in m.itens) i.toJson()],
          },
      ],
      if (padrao != null) 'roteiroPadrao': [for (final i in padrao.itens) i.toJson()],
    });
  }

  /// GET /api/escalas/pdf?mes=aaaa-mm&tipo=...&formato=paisagem|retrato — PDF pronto para baixar.
  /// Valem as regras da impressão: só cultos com pelo menos uma pessoa na escala pedida.
  Future<Response> _escalaPdf(Request req) async {
    final q = req.url.queryParameters;
    final tipo = TipoEscala.porNome(q['tipo']);
    final formato = q['formato'];
    final mes = _mesDe(q['mes']);
    if (tipo == null || mes == null || (formato != 'paisagem' && formato != 'retrato')) {
      return _erro(400, 'Mês, escala ou formato inválidos.');
    }
    if (!_escalasVisiveis(req).contains(tipo)) return _erro(403, 'Seu perfil não pode ver a ${tipo.titulo.toLowerCase()}.');
    final prefixo = _prefixoMes(mes.ano, mes.mes);
    final nomes = _nomesEscala();
    final repertorio = _repertorioPorId();
    final cultos = _cultosVisiveis()
        .where((c) =>
            c.data.startsWith(prefixo) &&
            c.funcoes(tipo).any((f) => (c.da(tipo)[f] ?? const <String>[]).isNotEmpty))
        .toList()
      ..sort((a, b) => a.data == b.data ? a.hora.compareTo(b.hora) : a.data.compareTo(b.data));
    if (cultos.isEmpty) return _erro(400, 'Nenhuma pessoa escalada nesta escala para gerar o PDF.');
    // Só o primeiro nome, como na grade e no WhatsApp (inicial do sobrenome quando repete no mês).
    final curtos = nomesCurtosEscala({
      for (final c in cultos)
        for (final ids in c.da(tipo).values)
          for (final id in ids) if (nomes[id] case final nome?) id: nome,
    });
    final logo = File(p.join(pastaWeb, 'logo.png'));
    final pdf = await gerarEscalaPdf(
      cultos: [
        for (final c in cultos)
          CultoEscalaPdf(
            rotulo: rotuloDia(c.data),
            hora: horaCurtaEscala(c.hora),
            nome: c.nome,
            ceia: c.ceia,
            funcoes: [
              for (final f in c.funcoes(tipo))
                FuncaoEscalaPdf(f, [
                  for (final id in c.da(tipo)[f] ?? const <String>[]) curtos[id] ?? '(pessoa removida)',
                ]),
            ],
            musicas: [for (final m in c.musicas) MusicaEscalaPdf(m.titulo, m.tom, _primeiraNota(m, repertorio))],
            observacao: c.observacoes[tipo] ?? '',
            observacaoDestaque: c.observacoesDestaque.contains(tipo),
          ),
      ],
      tipo: tipo.name,
      formato: formato!,
      tituloMes: '${nomesMeses[mes.mes - 1]} de ${mes.ano}',
      igreja: nomeIgreja,
      logo: logo.existsSync() ? logo.readAsBytesSync() : null,
      emissao: _agora(),
    );
    return Response.ok(pdf, headers: {
      'content-type': 'application/pdf',
      'content-disposition': 'attachment; filename="escala-${tipo.name}-$prefixo-$formato.pdf"',
      'cache-control': 'private, no-store',
    });
  }

  /// POST /api/escalas/gerar {mes} — cria os cultos do mês a partir dos horários da página inicial.
  // ---------- Semanas: em elaboração ou firme ----------

  static const _semanaElaboracao = 'elaboracao', _semanaFirme = 'firme';

  /// Situação gravada de cada escala e semana ('louvor@2026-12-07' → 'elaboracao'). Sem registro, firme.
  Map<String, String> _estadosSemanas() => {
        for (final d in store.listar('semanasEscala')) d['id'] as String: d['estado'] as String,
      };

  static bool _semanaFirmeEm(Map<String, String> estados, TipoEscala t, String segunda) =>
      estados['${t.name}@$segunda'] != _semanaElaboracao;

  /// POST /api/escalas/semana {tipo, semana (segunda-feira aaaa-mm-dd), estado: firme|elaboracao} —
  /// libera a semana dessa escala para a Minha Escala ou volta para em elaboração. Só quem monta a escala.
  Future<Response> _situacaoSemana(Request req) async {
    final corpo = await _corpo(req);
    final tipo = TipoEscala.porNome(corpo['tipo']);
    if (tipo == null) return _erro(400, 'Escala inválida.');
    if (!_podeEscala(req, tipo)) return _semPermissaoEscala(tipo);
    final semana = corpo['semana'];
    final dia = semana is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(semana) ? DateTime.tryParse(semana) : null;
    if (dia == null || diaIso(dia) != semana || dia.weekday != DateTime.monday) return _erro(400, 'Semana inválida.');
    final estado = corpo['estado'];
    if (estado != _semanaFirme && estado != _semanaElaboracao) return _erro(400, 'Situação inválida.');
    final chave = '${tipo.name}@$semana';
    final antes = _semanaFirmeEm(_estadosSemanas(), tipo, semana as String) ? _semanaFirme : _semanaElaboracao;
    if (antes != estado) {
      await store.salvar('semanasEscala', {
        'id': chave, 'tipo': tipo.name, 'semana': semana, 'estado': estado,
        'alteradoEm': _agora().toIso8601String(), 'alteradoPor': Auth.contaDa(req)?.nome ?? '',
      });
      await _auditar(req, tipo: 'escala', acao: estado == _semanaFirme ? 'semana-liberada' : 'semana-em-elaboracao',
          alvo: 'Semana de ${rotuloSemana(semana)}',
          detalhe: '${tipo.titulo}: ${estado == _semanaFirme ? 'firme, liberada na Minha Escala' : 'voltou para em elaboração'}');
    }
    return _json({'tipo': tipo.name, 'semana': semana, 'estado': estado});
  }

  Future<Response> _gerarCultos(Request req) async {
    if (!_podeCultos(req)) return _semPermissaoCultos;
    final mes = _mesDe((await _corpo(req))['mes']);
    if (mes == null) return _erro(400, 'Mês inválido.');
    final horarios = horariosDosCultos(cfg?.siteCultos ?? '');
    if (horarios.isEmpty) {
      return _erro(400, 'Cadastre os horários dos cultos em /admin › Página inicial (um por linha, ex.: "Domingo — 19h").');
    }
    final existentes = {for (final c in _cultos()) '${c.data} ${c.hora}'};
    final novos = [
      for (final c in cultosDoMes(mes.ano, mes.mes, horarios))
        if (!existentes.contains('${c.data} ${c.hora}'))
          for (final culto in [_participacaoCulto(CultoEscala(id: novoId(), data: c.data, hora: c.hora, nome: c.nome, ceia: c.ceia))])
            if (culto.participaDeAlguma) culto.toJson(),
    ];
    if (novos.isNotEmpty) {
      // Semana que só tem cultos novos começa em elaboração em cada escala do culto; semana que
      // já tinha culto (virada do mês) fica como estava.
      final semanasAntigas = {for (final e in existentes) segundaDaSemana(e.substring(0, 10))};
      final estados = _estadosSemanas();
      final emElaboracao = <String, Map<String, dynamic>>{};
      for (final n in novos) {
        final culto = CultoEscala.fromJson(n);
        final semana = segundaDaSemana(culto.data);
        if (semanasAntigas.contains(semana)) continue;
        for (final t in TipoEscala.values) {
          final chave = '${t.name}@$semana';
          if (!culto.participa(t) || estados.containsKey(chave)) continue;
          emElaboracao[chave] = {'id': chave, 'tipo': t.name, 'semana': semana, 'estado': _semanaElaboracao, 'alteradoEm': _agora().toIso8601String()};
        }
      }
      await store.salvarVarios('escalas', novos);
      if (emElaboracao.isNotEmpty) await store.salvarVarios('semanasEscala', emElaboracao.values.toList());
      await _auditar(req, tipo: 'escala', acao: 'cultos-gerados', alvo: _nomeMes(mes.ano, mes.mes),
          detalhe: '${novos.length} culto(s) criado(s) a partir dos horários da página inicial');
    }
    return _json({'criados': novos.length});
  }

  /// POST /api/escalas/repetir {mes, tipo} — preenche as funções vazias com quem serviu no mesmo
  /// culto do mês anterior (mesmo dia da semana, hora e ocorrência no mês: 1ª quarta com 1ª quarta).
  Future<Response> _repetirEscala(Request req) async {
    final corpo = await _corpo(req);
    final tipo = TipoEscala.porNome(corpo['tipo']);
    final mes = _mesDe(corpo['mes']);
    if (tipo == null || mes == null) return _erro(400, 'Mês ou escala inválidos.');
    if (!_podeEscala(req, tipo)) return _semPermissaoEscala(tipo);
    final anterior = DateTime(mes.ano, mes.mes - 1);
    final prefixoAnterior = _prefixoMes(anterior.year, anterior.month);
    final todos = _cultos();
    final atuais = todos.where((c) => c.data.startsWith(_prefixoMes(mes.ano, mes.mes))).toList();
    if (atuais.isEmpty) return _erro(400, 'Gere os cultos do mês antes de repetir a escala.');
    final anteriores = todos.where((c) => c.data.startsWith(prefixoAnterior) && _participacaoCulto(c).participa(tipo)).toList();
    var preenchidas = 0;
    final alterados = <Map<String, dynamic>>[];
    for (final c in atuais) {
      if (!_participacaoCulto(c).participa(tipo)) continue;
      final parecidos = anteriores.where((a) => a.dia.weekday == c.dia.weekday && a.hora == c.hora).toList();
      // 5ª quarta sem par no mês anterior: usa a última.
      final base = parecidos.where((a) => ocorrenciaNoMes(a.data) == ocorrenciaNoMes(c.data)).firstOrNull ?? parecidos.lastOrNull;
      if (base == null) continue;
      final escala = {...c.da(tipo)};
      var mudou = false;
      for (final f in c.funcoes(tipo)) {
        final origem = base.da(tipo)[f] ?? const <String>[];
        if ((escala[f] ?? const []).isNotEmpty || origem.isEmpty) continue;
        escala[f] = [...origem];
        mudou = true;
        preenchidas++;
      }
      if (mudou) alterados.add(c.copiar(escalas: {tipo: escala}).toJson());
    }
    if (alterados.isNotEmpty) {
      await store.salvarVarios('escalas', alterados);
      await _auditar(req, tipo: 'escala', acao: 'escala-repetida',
          alvo: '${tipo.titulo} — ${_nomeMes(mes.ano, mes.mes)}',
          detalhe: '$preenchidas função(ões) preenchida(s) com quem serviu em ${_nomeMes(anterior.year, anterior.month)}');
    }
    return _json({'preenchidas': preenchidas});
  }

  /// POST /api/escalas {data, hora, nome?, ceia?} — culto extra (fora dos horários de sempre).
  Future<Response> _criarCulto(Request req) async {
    if (!_podeCultos(req)) return _semPermissaoCultos;
    final corpo = await _corpo(req);
    final CultoEscala culto;
    try {
      culto = _participacaoCulto(CultoEscala.fromJson({'id': novoId(), 'data': corpo['data'], 'hora': corpo['hora'], 'nome': corpo['nome'], 'ceia': corpo['ceia']}));
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    if (_cultos().any((c) => c.data == culto.data && c.hora == culto.hora)) {
      return _erro(409, 'Já existe um culto nesse dia e horário.');
    }
    await store.salvar('escalas', culto.toJson());
    await _auditar(req, tipo: 'escala', acao: 'culto-criado', alvo: _alvoCulto(culto.toJson()),
        detalhe: 'Culto extra criado (${culto.nome}${culto.ceia ? ', com Santa Ceia' : ''})');
    return _json(_cultoParaTela(culto, _nomesEscala(), _indisponibilidades(), visiveis: _escalasVisiveis(req), internas: _escalasQueMonta(req)),
        status: 201);
  }

  /// PUT /api/escalas/<id> — {tipo, funcao, membros: [ids]} (quem serve numa função), {musicas} (louvor)
  /// ou {nome, hora, ceia, tema} (dados do culto: pastoral). Cada parte confere a permissão da sua
  /// escala e só entra na auditoria quando muda alguma coisa.
  Future<Response> _atualizarCulto(Request req, String id) async {
    final atual = store.buscar('escalas', id);
    if (atual == null) return _erro(404, 'Culto não encontrado.');
    final corpo = await _corpo(req);
    final doc = {...atual};
    final participacao = _participacaoCulto(CultoEscala.fromJson(atual));
    final eventos = <({String tipo, String acao, String detalhe})>[];
    if (corpo.containsKey('funcao')) {
      final tipo = TipoEscala.porNome(corpo['tipo']);
      if (tipo == null) return _erro(400, 'Escala inválida.');
      if (!_podeEscala(req, tipo)) return _semPermissaoEscala(tipo);
      if (!participacao.participa(tipo)) return _erro(400, 'Este culto não participa desta escala. Altere em Administração → Página inicial.');
      final membros = corpo['membros'];
      final existentes = _nomesEscala();
      if (membros is! List || membros.any((m) => !existentes.containsKey(m))) return _erro(400, 'Pessoa não encontrada no cadastro.');
      final funcao = corpo['funcao'] as String;
      doc[tipo.name] = {...Map<String, dynamic>.from(doc[tipo.name] as Map? ?? const {}), funcao: membros};
      final detalhe = Auditoria.diffFuncao(funcao,
          [for (final i in ((atual[tipo.name] as Map?)?[funcao] as List? ?? const []).cast<String>()) existentes[i] ?? '(pessoa removida)'],
          [for (final i in membros.cast<String>()) existentes[i] ?? '(pessoa removida)']);
      if (detalhe != null) eventos.add((tipo: 'escala', acao: 'funcao-alterada', detalhe: detalhe));
    }
    if (corpo.containsKey('observacao')) {
      final tipo = TipoEscala.porNome(corpo['tipo']);
      if (tipo == null) return _erro(400, 'Escala inválida.');
      if (!_podeEscala(req, tipo)) return _semPermissaoEscala(tipo);
      final texto = corpo['observacao'];
      if (texto is! String) return _erro(400, 'Observação inválida.');
      final novo = texto.trim();
      if (novo.length > CultoEscala.maximoObservacao) return _erro(400, 'Observação longa demais (até 500 letras).');
      final antes = ((atual['observacoes'] as Map?)?[tipo.name] as String? ?? '').trim();
      doc['observacoes'] = {
        for (final e in Map<String, dynamic>.from(atual['observacoes'] as Map? ?? const {}).entries)
          if (e.key != tipo.name) e.key: e.value,
        if (novo.isNotEmpty) tipo.name: novo,
      };
      if (novo.isEmpty) {
        // Observação apagada leva o destaque junto (não volta sozinho numa observação nova).
        final destaques = [for (final n in (atual['observacoesDestaque'] as List? ?? const [])) if (n != tipo.name) n];
        if (destaques.isEmpty) {
          doc.remove('observacoesDestaque');
        } else {
          doc['observacoesDestaque'] = destaques;
        }
      }
      if (antes != novo) {
        eventos.add((tipo: 'escala', acao: 'observacao-alterada',
            detalhe: '${tipo.titulo}: ${novo.isEmpty ? 'observação apagada' : '"$novo"'}'));
      }
    }
    if (corpo.containsKey('observacaoDestaque')) {
      // Opcional: a observação sai em negrito e vermelho em todos os lugares da escala.
      final tipo = TipoEscala.porNome(corpo['tipo']);
      if (tipo == null) return _erro(400, 'Escala inválida.');
      if (!_podeEscala(req, tipo)) return _semPermissaoEscala(tipo);
      final destacar = corpo['observacaoDestaque'];
      if (destacar is! bool) return _erro(400, 'Destaque da observação inválido.');
      final texto = ((doc['observacoes'] ?? atual['observacoes']) as Map?)?[tipo.name] as String? ?? '';
      final antes = (atual['observacoesDestaque'] as List? ?? const []).cast<String>();
      final novos = [
        for (final t in TipoEscala.values)
          if (t == tipo ? destacar && texto.trim().isNotEmpty : antes.contains(t.name)) t.name
      ];
      if (novos.isEmpty) {
        doc.remove('observacoesDestaque');
      } else {
        doc['observacoesDestaque'] = novos;
      }
      if (antes.contains(tipo.name) != novos.contains(tipo.name)) {
        eventos.add((tipo: 'escala', acao: 'observacao-alterada',
            detalhe: '${tipo.titulo}: observação ${novos.contains(tipo.name) ? 'em destaque' : 'sem destaque'}'));
      }
    }
    if (corpo.containsKey('observacaoInterna')) {
      // Só para quem monta a escala; não sai para os integrantes em lugar nenhum.
      final tipo = TipoEscala.porNome(corpo['tipo']);
      if (tipo == null) return _erro(400, 'Escala inválida.');
      if (!_podeEscala(req, tipo)) return _semPermissaoEscala(tipo);
      final texto = corpo['observacaoInterna'];
      if (texto is! String) return _erro(400, 'Observação interna inválida.');
      final novo = texto.trim();
      if (novo.length > CultoEscala.maximoObservacaoInterna) {
        return _erro(400, 'Observação interna longa demais (até ${CultoEscala.maximoObservacaoInterna} letras).');
      }
      final antes = ((atual['observacoesInternas'] as Map?)?[tipo.name] as String? ?? '').trim();
      doc['observacoesInternas'] = {
        for (final e in Map<String, dynamic>.from(atual['observacoesInternas'] as Map? ?? const {}).entries)
          if (e.key != tipo.name) e.key: e.value,
        if (novo.isNotEmpty) tipo.name: novo,
      };
      if (antes != novo) {
        eventos.add((tipo: 'escala', acao: 'observacao-interna-alterada',
            detalhe: '${tipo.titulo}: ${novo.isEmpty ? 'observação interna apagada' : 'observação interna alterada'}'));
      }
    }
    if (corpo.containsKey('musicas')) {
      if (!_podeEscala(req, TipoEscala.louvor)) return _semPermissaoEscala(TipoEscala.louvor);
      if (!participacao.escalaLouvor) return _erro(400, 'Este culto não participa da escala de louvor.');
      try {
        doc['musicas'] = _selecionarMusicas(atual, corpo['musicas']);
      } on FormatException catch (e) {
        return _erro(400, e.message);
      }
      final detalhe = Auditoria.diffMusicas(
          [for (final m in CultoEscala.fromJson(atual).musicas) m.toJson()],
          [for (final m in doc['musicas'] as List) Map<String, dynamic>.from(m as Map)]);
      if (detalhe != null) eventos.add((tipo: 'musicas', acao: 'musicas-alteradas', detalhe: detalhe));
    }
    for (final k in const ['nome', 'hora', 'ceia', 'tema']) {
      if (!corpo.containsKey(k)) continue;
      if (!_podeCultos(req)) return _semPermissaoCultos;
      doc[k] = corpo[k];
    }
    final CultoEscala culto;
    try {
      culto = _participacaoCulto(CultoEscala.fromJson(doc));
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    // Dados do culto que o pedido incluiu e que realmente mudaram em relação ao que estava salvo.
    final salvo = culto.toJson();
    final detalhesDados = <String>[];
    for (final k in const ['nome', 'hora', 'ceia', 'tema']) {
      if (!corpo.containsKey(k)) continue;
      final padrao = k == 'ceia' ? false : (k == 'nome' ? 'Culto' : '');
      final antes = atual[k] ?? padrao, depois = salvo[k] ?? padrao;
      if (antes == depois) continue;
      String valor(Object? v) => switch (k) {
            'ceia' => v == true ? 'com Santa Ceia' : 'sem Santa Ceia',
            _ => v is String && v.isNotEmpty ? v : '—',
          };
      detalhesDados.add('${k == 'hora' ? 'horário' : k}: ${valor(antes)} → ${valor(depois)}');
    }
    if (detalhesDados.isNotEmpty) {
      eventos.add((tipo: 'escala', acao: 'culto-alterado', detalhe: detalhesDados.join(' · ')));
    }
    await store.salvar('escalas', salvo);
    for (final e in eventos) {
      await _auditar(req, tipo: e.tipo, acao: e.acao, alvo: _alvoCulto(atual), detalhe: e.detalhe);
    }
    return _json(_cultoParaTela(culto, _nomesEscala(), _indisponibilidades(), visiveis: _escalasVisiveis(req), internas: _escalasQueMonta(req)));
  }

  Set<TipoEscala> _escalasQueMonta(Request req) => {for (final t in TipoEscala.values) if (_podeEscala(req, t)) t};

  Future<Response> _excluirCulto(Request req, String id) async {
    if (!_podeEscala(req, TipoEscala.pastoral)) return _semPermissaoEscala(TipoEscala.pastoral);
    final atual = store.buscar('escalas', id);
    final r = await _excluir('escalas', id);
    if (r.statusCode == 200 && atual != null) {
      await _auditar(req, tipo: 'escala', acao: 'culto-excluido', alvo: _alvoCulto(atual), detalhe: 'Culto excluído');
    }
    return r;
  }

  /// POST /api/escalas/indisponibilidades {membroId, de, ate, motivo?} — avisado à secretaria ou ao líder.
  Response _listarTodasIndisponibilidades(Request req) {
    if (!(Auth.contaDa(req)?.pode(Permissao.escalasVer) ?? false)) return _semPermissaoEscala(null);
    final membros = _membrosPorId();
    final lista = store.listar('indisponibilidades').map((d) => {
      ...d,
      'nome': membros[d['membroId']]?.nome ?? '(pessoa removida)',
    }).toList()
      ..sort((a, b) => '${b['de']}'.compareTo('${a['de']}'));
    return _json(lista);
  }

  /// Reutiliza as mesmas regras do painel para ordem, tom e músicas inativas.
  List<Map<String, dynamic>> _selecionarMusicas(Map<String, dynamic> atual, Object? entradas) {
    if (entradas is! List) throw const FormatException('Lista de músicas inválida.');
    final anteriores = CultoEscala.fromJson(atual).musicas;
    final selecionadas = <Map<String, dynamic>>[];
    for (final entrada in entradas) {
      if (entrada is! Map) throw const FormatException('Música inválida.');
      final idMusica = entrada['repertorioId'];
      if (idMusica is! String || idMusica.isEmpty) {
        final titulo = entrada['titulo'];
        final tom = entrada['tom'] ?? '';
        if (titulo is! String || tom is! String || !anteriores.any((m) =>
            m.repertorioId.isEmpty && m.titulo == titulo && m.tom == tom)) {
          throw const FormatException('Escolha uma música do repertório.');
        }
        selecionadas.add({'titulo': titulo, 'tom': tom});
        continue;
      }
      final musica = store.buscar('repertorio', idMusica);
      if (musica == null) throw const FormatException('Música não encontrada no repertório.');
      final anterior = anteriores.where((m) => m.repertorioId == idMusica).firstOrNull;
      if (musica['ativo'] != true && anterior == null) throw const FormatException('Música inativa no repertório.');
      final tom = entrada['tom'] ?? RepertorioMusica.fromJson(musica).tomPadrao;
      if (tom is! String) throw const FormatException('Tom inválido.');
      selecionadas.add({'repertorioId': idMusica, 'titulo': anterior?.titulo ?? musica['titulo'], 'tom': tom});
    }
    return selecionadas;
  }

  Future<Response> _criarIndisponibilidade(Request req) async {
    if (!_podeAlgumaEscala(req)) return _semPermissaoEscala(null);
    final corpo = await _corpo(req);
    if (store.buscar('membros', corpo['membroId'] as String? ?? '') == null) return _erro(400, 'Pessoa não encontrada no cadastro.');
    return _salvarIndisponibilidade(req, corpo['membroId'] as String, corpo);
  }

  Future<Response> _salvarIndisponibilidade(Request req, String membroId, Map<String, dynamic> corpo) async {
    final Indisponibilidade ind;
    try {
      ind = Indisponibilidade.fromJson({'id': novoId(), 'membroId': membroId, 'de': corpo['de'], 'ate': corpo['ate'] ?? corpo['de'], 'motivo': corpo['motivo']});
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    final doc = {...ind.toJson(), 'enviadoEm': _agora().toUtc().toIso8601String(),
      'enviadoPor': Auth.contaDa(req)?.nome ?? ''};
    await store.salvar('indisponibilidades', doc);
    await _auditar(req, tipo: 'indisponibilidade', acao: 'indisponibilidade-criada', alvo: _nomeMembro(membroId),
        detalhe: 'Indisponível de ${ind.de} a ${ind.ate}${ind.motivo.isEmpty ? '' : ' — ${ind.motivo}'}');
    return _json(doc, status: 201);
  }

  Future<Response> _excluirIndisponibilidade(Request req, String id) async {
    if (!_podeAlgumaEscala(req)) return _semPermissaoEscala(null);
    final atual = store.buscar('indisponibilidades', id);
    final r = await _excluir('indisponibilidades', id);
    if (r.statusCode == 200 && atual != null) {
      await _auditar(req, tipo: 'indisponibilidade', acao: 'indisponibilidade-removida',
          alvo: _nomeMembro(atual['membroId'] as String),
          detalhe: 'Aviso de ${atual['de']} a ${atual['ate']} removido');
    }
    return r;
  }

  /// Identifica o membro exclusivamente pela sessão; IDs enviados pelo cliente são ignorados.
  String? _membroDaConta(Request req) {
    final id = _usuarios?.buscar(Auth.contaDa(req)?.id ?? '')?.membroId;
    return id != null && store.buscar('membros', id) != null ? id : null;
  }

  bool _podeNaConta(Request req, Permissao p) => Auth.contaDa(req)?.pode(p) ?? false;

  bool _podeSugerirLouvor(Request req) {
    final id = _membroDaConta(req);
    return id != null && podeServir(Membro.fromJson(store.buscar('membros', id)!), TipoEscala.louvor);
  }

  Map<String, dynamic> _sugestaoParaIntegrante(Map<String, dynamic> musica) {
    final sugestao = musica['sugestao'] as Map;
    return {for (final c in ['id', 'titulo', 'cantor', 'compositor', 'tomOriginal', 'referencia']) c: musica[c] ?? '',
      'enviadaEm': sugestao['enviadaEm'], 'situacao': sugestao['situacao'],
      'justificativa': sugestao['situacao'] == 'Em análise' ? '' : sugestao['justificativa'], 'avaliadaEm': sugestao['avaliadaEm'] ?? ''};
  }

  Response _minhasSugestoesLouvor(Request req) {
    if (_membroDaConta(req) == null) return _erro(403, 'Vincule sua conta a um membro para acompanhar sugestões.');
    final id = Auth.contaDa(req)!.id;
    final lista = [for (final m in store.listar('repertorio'))
      if ((m['sugestao'] as Map?)?['usuarioId'] == id) _sugestaoParaIntegrante(m)];
    lista.sort((a, b) => (b['enviadaEm'] as String).compareTo(a['enviadaEm'] as String));
    return _json(lista);
  }

  Future<Response> _sugerirLouvor(Request req) async {
    if (!_podeSugerirLouvor(req)) return _erro(403, 'Somente integrantes ativos do louvor com conta vinculada podem sugerir.');
    final conta = Auth.contaDa(req)!;
    if (!_limiteSugestoesLouvor.permitir(conta.id)) return _erro(429, 'Aguarde alguns minutos antes de enviar outra sugestão.');
    try {
      final corpo = await _corpo(req);
      final musica = RepertorioMusica.fromJson({
        for (final campo in ['titulo', 'cantor', 'compositor', 'tomOriginal', 'referencia', 'observacoes']) campo: corpo[campo],
        'id': novoId(), 'status': 'Sugestão', 'ativo': false,
        'solicitadoPor': _nomeMembro(_membroDaConta(req)!),
        'sugestao': {'usuarioId': conta.id, 'membroId': _membroDaConta(req), 'nome': _nomeMembro(_membroDaConta(req)!),
          'enviadaEm': _agora().toIso8601String(), 'situacao': 'Em análise', 'justificativa': '',
          'notificacao': 'pendente', 'notificacaoRecebimento': 'pendente'},
      });
      final video = idVideoYoutube(musica.referencia);
      if (video == null) return _erro(400, 'Informe o link HTTPS de um vídeo válido do YouTube.');
      final criada = await store.serializarRepertorio(() async {
        if (store.listar('repertorio').any((m) =>
            chaveRepertorio(m['titulo'] as String, m['cantor'] as String) == chaveRepertorio(musica.titulo, musica.cantor) ||
            idVideoYoutube(m['referencia'] as String? ?? '') == video)) return false;
        await store.salvar('repertorio', musica.toJson());
        return true;
      });
      if (!criada) return _erro(409, 'Esta música ou vídeo já está no repertório ou aguarda análise.');
      await _auditar(req, tipo: 'repertorio', acao: 'louvor-sugerido', alvo: musica.titulo, detalhe: 'Nova sugestão de louvor em análise');
      await _notificarSolicitanteSugestao(musica, recebimento: true);
      await _notificarSugestaoLouvor(musica);
      return _json(_sugestaoParaIntegrante(store.buscar('repertorio', musica.id)!), status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<void> _notificarSugestaoLouvor(RepertorioMusica musica) async {
    final configuracao = cfg;
    final destinatarios = configuracao?.destinatariosSugestoesLouvor ?? const <String>[];
    var estado = 'nao_configurado';
    if (destinatarios.isNotEmpty && (enviarAvisoSugestaoLouvor != null || configuracao?.avisoSugestaoLouvorConfigurado == true)) {
      try {
        final resumo = {'titulo': musica.titulo, 'cantor': musica.cantor, 'referencia': musica.referencia,
          'nome': musica.sugestao!['nome'], 'enviadaEm': musica.sugestao!['enviadaEm']};
        final url = '$_urlBase/painel?aba=repertorio&musica=${Uri.encodeQueryComponent(musica.id)}';
        final enviar = enviarAvisoSugestaoLouvor;
        await (enviar != null ? enviar(resumo, destinatarios, url)
            : enviarEmailSugestaoLouvor(configuracao!, resumo, destinatarios, url,
                arquivoLogo: p.join(pastaWeb, 'logo.png'))).timeout(const Duration(seconds: 20));
        estado = 'enviado';
      } catch (_) {
        // SMTP pode ter aceitado antes de uma desconexão: não repetir automaticamente.
        estado = 'falha';
      }
    }
    try {
      await store.serializarRepertorio(() async {
        final atual = store.buscar('repertorio', musica.id);
        if (atual == null || atual['sugestao'] == null) return;
        await store.salvar('repertorio', {...atual, 'sugestao': {...atual['sugestao'] as Map, 'notificacao': estado}});
      });
    } catch (_) {
      // A sugestão já está persistida; mantém "pendente" para conferência, sem reenvio automático.
    }
  }

  /// A tentativa é reservada junto da gravação; SMTP roda fora da fila do repertório.
  /// O registro já foi salvo; falha de SMTP ou do diagnóstico não desfaz o trabalho da comissão.
  Future<void> _notificarSolicitanteSugestao(RepertorioMusica musica, {required bool recebimento}) async {
    final sugestao = musica.sugestao!;
    final membro = store.buscar('membros', sugestao['membroId'] as String);
    final email = (membro?['email'] as String? ?? '').trim();
    final configuracao = cfg;
    final enviar = enviarRetornoSugestaoLouvor;
    var estado = 'sem_email';
    if (email.length <= 254 && _emailValido.hasMatch(email)) {
      estado = 'nao_configurado';
      if (enviar != null || configuracao?.retornoSugestaoLouvorConfigurado == true) {
        // Lista explícita: nunca repassar o cadastro inteiro nem notas internas ao remetente.
        final resumo = <String, dynamic>{'titulo': musica.titulo, 'cantor': musica.cantor,
          'nome': sugestao['nome'], 'enviadaEm': sugestao['enviadaEm'], 'situacao': sugestao['situacao'],
          'justificativa': recebimento ? '' : sugestao['justificativa'], 'avaliadaEm': sugestao['avaliadaEm'] ?? ''};
        final url = '$_urlBase/minha-escala';
        try {
          await (enviar != null ? enviar(resumo, email, url)
              : enviarEmailRetornoSugestaoLouvor(configuracao!, resumo, email, url,
                  arquivoLogo: p.join(pastaWeb, 'logo.png'))).timeout(const Duration(seconds: 20));
          estado = 'enviado';
        } catch (_) {
          // A desconexão pode ocorrer depois do aceite: não repetir automaticamente.
          estado = 'falha';
        }
      }
    }
    try {
      await store.serializarRepertorio(() async {
        final atual = store.buscar('repertorio', musica.id);
        if (atual == null) return;
        final ultima = atual['sugestao'] as Map;
        // Um retorno lento não altera o diagnóstico de outra decisão ou de uma reabertura.
        if (!recebimento && ultima['notificacaoDecisaoId'] != sugestao['notificacaoDecisaoId']) return;
        await store.salvar('repertorio', {...atual, 'sugestao': {...ultima,
          recebimento ? 'notificacaoRecebimento' : 'notificacaoDecisao': estado}});
      });
    } catch (_) {
      // A sugestão/decisão está persistida mesmo se não for possível gravar o diagnóstico.
    }
  }

  /// Apenas o ministro escalado pode alterar as músicas; nunca recebe permissão para montar a escala.
  Future<Response> _musicasDoMinistro(Request req, String cultoId) async {
    if (!_podeNaConta(req, Permissao.musicasMinistro)) return _erro(403, 'Somente o ministro pode escolher as músicas aqui.');
    final membroId = _membroDaConta(req);
    if (membroId == null) return _erro(403, 'Sua conta ainda não está vinculada a um membro.');
    final atual = store.buscar('escalas', cultoId);
    if (atual == null) return _erro(404, 'Culto não encontrado.');
    final culto = CultoEscala.fromJson(atual);
    final hoje = diaEscala(_agora());
    if (!_participacaoCulto(culto).escalaLouvor || culto.data.compareTo(hoje) < 0 ||
        !(culto.da(TipoEscala.louvor)['Ministro'] ?? const <String>[]).contains(membroId)) {
      return _erro(403, 'Você não está escalado como ministro neste culto.');
    }
    final corpo = await _corpo(req);
    if (corpo.length != 1 || !corpo.containsKey('musicas')) return _erro(400, 'Envie apenas a lista de músicas.');
    try {
      final doc = {...atual, 'musicas': _selecionarMusicas(atual, corpo['musicas'])};
      final editado = CultoEscala.fromJson(doc);
      await store.salvar('escalas', editado.toJson());
      final detalhe = Auditoria.diffMusicas(
          [for (final m in culto.musicas) m.toJson()],
          [for (final m in editado.musicas) m.toJson()]);
      if (detalhe != null) {
        await _auditar(req, tipo: 'musicas', acao: 'musicas-escolhidas', alvo: _alvoCulto(atual), detalhe: detalhe);
      }
      return _json({'musicas': [for (final m in editado.musicas) m.toJson()]});
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  // ---------- Convidados (nome livre na escala) ----------

  /// Nome do convidado: só o texto, sem quebras, até 60 letras.
  static String? _nomeConvidado(Object? v) {
    final nome = (v is String ? v : '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return nome.isEmpty || nome.length > 60 ? null : nome;
  }

  /// POST /api/convidados {nome} — alguém de fora da igreja para escalar pelo nome (pregador,
  /// músico convidado). O mesmo nome reaproveita o convidado que já existe.
  Future<Response> _criarConvidado(Request req) async {
    if (!_podeAlgumaEscala(req)) return _semPermissaoEscala(null);
    final nome = _nomeConvidado((await _corpo(req))['nome']);
    if (nome == null) return _erro(400, 'Escreva o nome do convidado (até 60 letras).');
    final chave = nome.toLowerCase();
    final existente = store.listar('convidados').where((d) => (d['nome'] as String).toLowerCase() == chave).firstOrNull;
    if (existente != null) return _json({'id': existente['id'], 'nome': existente['nome']});
    final doc = {'id': '$prefixoConvidado${novoId()}', 'nome': nome, 'criadoEm': _agora().toIso8601String()};
    await store.salvar('convidados', doc);
    return _json({'id': doc['id'], 'nome': nome}, status: 201);
  }

  /// Cultos de hoje em diante em que o convidado está escalado.
  List<CultoEscala> _cultosDoConvidado(String id) {
    final hoje = diaEscala(_agora());
    return [
      for (final c in _cultosVisiveis())
        if (c.data.compareTo(hoje) >= 0 && c.servindo.any((s) => s.membroId == id)) c,
    ];
  }

  /// POST /api/convidados/<id>/link — link temporário para o convidado ver os cultos dele, a equipe
  /// e as músicas. Vale até o fim do dia seguinte ao último culto em que está escalado; gerar de
  /// novo troca o link (o anterior deixa de abrir).
  Future<Response> _linkConvidado(Request req, String id) async {
    if (!_podeAlgumaEscala(req)) return _semPermissaoEscala(null);
    final atual = store.buscar('convidados', id);
    if (atual == null) return _erro(410, 'Convidado não encontrado.');
    final cultos = _cultosDoConvidado(id);
    if (cultos.isEmpty) return _erro(400, 'Salve a escala com o convidado antes de gerar o link.');
    final ultimo = DateTime.parse(cultos.map((c) => c.data).reduce((a, b) => a.compareTo(b) >= 0 ? a : b));
    final validoAte = DateTime(ultimo.year, ultimo.month, ultimo.day + 1);
    final expira = DateTime(ultimo.year, ultimo.month, ultimo.day + 2);
    final token = novoTokenLgpd();
    await store.salvar('convidados', {
      ...atual,
      'link': {'hash': hashTokenLgpd(token), 'expiraEm': expira.toIso8601String(), 'criadoEm': _agora().toIso8601String()},
    });
    await _auditar(req, tipo: 'escala', acao: 'link-convidado', alvo: atual['nome'] as String,
        detalhe: 'Link do convidado válido até ${diaIso(validoAte)}');
    return _json({'link': '$_urlBase/convidado#$token', 'validoAte': diaIso(validoAte), 'nome': atual['nome']});
  }

  /// Equipe completa das escalas [tipos] de um culto, como a pessoa [id] vê na Minha Escala e na
  /// página do convidado: só o primeiro nome (inicial do sobrenome quando repete na equipe) e
  /// "voce" no nome dela. Sem contatos nem avisos dos outros.
  static List<Map<String, dynamic>> _equipesDoCulto(CultoEscala c, String id, Set<TipoEscala> tipos, Map<String, String> nomes) {
    final curtos = nomesCurtosEscala({
      for (final t in tipos)
        for (final ids in c.da(t).values)
          for (final p in ids) p: nomes[p] ?? '(pessoa removida)',
    });
    return [
      for (final t in TipoEscala.values)
        if (tipos.contains(t))
          {
            'tipo': t.name,
            'titulo': t.titulo,
            'funcoes': [
              for (final f in c.funcoes(t))
                if ((c.da(t)[f] ?? const <String>[]).isNotEmpty)
                  {
                    'funcao': f,
                    'pessoas': [
                      for (final p in c.da(t)[f]!) {'nome': curtos[p] ?? '(pessoa removida)', if (p == id) 'voce': true},
                    ],
                  },
            ],
          },
    ];
  }

  /// Observações das escalas [tipos] do culto, na ordem das abas.
  static List<Map<String, dynamic>> _observacoesDoCulto(CultoEscala c, Set<TipoEscala> tipos) => [
        for (final t in TipoEscala.values)
          if (tipos.contains(t) && c.observacoes[t] != null)
            {'tipo': t.name, 'titulo': t.titulo, 'texto': c.observacoes[t], if (c.observacoesDestaque.contains(t)) 'destaque': true},
      ];

  /// POST /api/public/convidado {token} — a página /convidado: cultos do convidado, a equipe de cada
  /// escala em que ele está (só o primeiro nome) e, no louvor, as músicas.
  Future<Response> _escalaDoConvidado(Request req) async {
    if (!_limiteLgpd.permitir(_ip(req))) return _erro(429, 'Muitas tentativas. Aguarde alguns minutos.');
    final token = (await _corpo(req))['token'];
    if (token is! String || token.length < 20 || token.length > 100) return _erro(400, 'Link incompleto. Abra de novo o link que você recebeu.');
    final hash = hashTokenLgpd(token);
    final doc = store.listar('convidados').where((d) => d['link'] is Map && (d['link'] as Map)['hash'] == hash).firstOrNull;
    if (doc == null) return _erro(410, 'Este link não vale mais. Peça um novo a quem montou a escala.');
    final expira = DateTime.tryParse((doc['link'] as Map)['expiraEm'] as String? ?? '');
    if (expira == null || !expira.isAfter(_agora())) return _erro(410, 'Este link expirou. Peça um novo a quem montou a escala.');
    final id = doc['id'] as String;
    final nomes = _nomesEscala();
    final repertorio = _repertorioPorId();
    String? youtube(String repertorioId) => switch (idVideoYoutube(repertorio[repertorioId]?.referencia ?? '')) {
          final video? => 'https://www.youtube.com/watch?v=$video',
          null => null,
        };
    final cultos = _cultosDoConvidado(id);
    return _json({
      'igreja': _termo.igreja,
      'nome': primeiroNomeEscala(doc['nome'] as String),
      'validoAte': diaIso(expira.subtract(const Duration(days: 1))),
      'cultos': [
        for (final c in cultos)
          {
            'id': c.id,
            'data': c.data,
            'hora': c.hora,
            'rotulo': rotuloDia(c.data),
            'horaTexto': horaCurtaEscala(c.hora),
            'nome': c.nome,
            'ceia': c.ceia,
            'funcoes': [for (final s in c.servindo) if (s.membroId == id) {'tipo': s.tipo.name, 'funcao': s.funcao}],
            'equipes': _equipesDoCulto(c, id, {for (final s in c.servindo) if (s.membroId == id) s.tipo}, nomes),
            'observacoes': _observacoesDoCulto(c, {for (final s in c.servindo) if (s.membroId == id) s.tipo}),
            'musicas': [
              if (c.escalaLouvor && c.servindo.any((s) => s.membroId == id && s.tipo == TipoEscala.louvor))
                for (final m in c.musicas)
                  {
                    ...m.toJson(),
                    if (_primeiraNota(m, repertorio) case final nota when nota.isNotEmpty) 'primeiraNota': nota,
                    if (youtube(m.repertorioId) case final link?) 'youtube': link,
                    // "Observações para a banda" da ficha da música no repertório.
                    if (repertorio[m.repertorioId]?.observacoes.trim() case final obs? when obs.isNotEmpty) 'observacoes': obs,
                    if (repertorio[m.repertorioId] case final r? when r.observacoesDestaque) 'observacoesDestaque': true,
                  },
            ],
          },
      ],
    });
  }

  /// GET /api/minha-escala — os cultos da pessoa nos próximos 60 dias (só os dela).
  Future<Response> _minhaEscala(Request req) async {
    final id = _membroDaConta(req);
    if (id == null) return _erro(403, 'Sua conta ainda não está vinculada a um membro. Procure a Secretaria.');
    final hoje = diaEscala(_agora());
    final limite = diaEscala(_agora().add(const Duration(days: 60)));
    final membro = Membro.fromJson(store.buscar('membros', id)!);
    final repertorio = _repertorioPorId();
    String? youtube(String repertorioId) => switch (idVideoYoutube(repertorio[repertorioId]?.referencia ?? '')) {
          final video? => 'https://www.youtube.com/watch?v=$video',
          null => null,
        };
    final ministro = _podeNaConta(req, Permissao.musicasMinistro);
    final estados = _estadosSemanas();
    // Semanas com alguma função da pessoa ainda em elaboração: só o aviso, sem nomes.
    final semanasEmElaboracao = <String>{};
    final meus = <({CultoEscala c, List<({TipoEscala tipo, String funcao, String membroId})> funcoes, bool emElaboracao, bool louvorVisivel})>[];
    for (final c in _cultosVisiveis()) {
      if (c.data.compareTo(hoje) < 0 || c.data.compareTo(limite) > 0) continue;
      final minhas = [for (final s in c.servindo) if (s.membroId == id) s];
      if (minhas.isEmpty) continue;
      bool firme(TipoEscala t) => _semanaFirmeEm(estados, t, segundaDaSemana(c.data));
      // O ministro vê o culto dele em elaboração, para escolher as músicas.
      final visiveis = [for (final s in minhas) if (firme(s.tipo) || (s.tipo == TipoEscala.louvor && s.funcao == 'Ministro')) s];
      if (visiveis.length < minhas.length) semanasEmElaboracao.add(segundaDaSemana(c.data));
      if (visiveis.isEmpty) continue;
      meus.add((
        c: c,
        funcoes: visiveis,
        emElaboracao: visiveis.any((s) => !firme(s.tipo)),
        louvorVisivel: firme(TipoEscala.louvor) || visiveis.any((s) => s.tipo == TipoEscala.louvor),
      ));
    }
    final nomesEquipe = _nomesEscala();
    final uso = ministro ? _usoDoRepertorio() : const <String, ({String ultima, int vezes})>{};
    final meuUso = ministro ? _usoDoRepertorio(ministroId: id) : const <String, ({String ultima, int vezes})>{};
    final meusTons = ministro ? _tonsDoMinistro(id) : const <String, ({String tom, String data})>{};
    return _json({
      'igreja': _termo.igreja,
      'nome': membro.nome.split(' ').first,
      if (ministro) 'membroId': id,
      'podeAvisarIndisponibilidade': _podeNaConta(req, Permissao.indisponibilidade),
      'podeSugerirLouvor': _podeSugerirLouvor(req),
      'temSugestoesLouvor': store.listar('repertorio').any((m) => (m['sugestao'] as Map?)?['usuarioId'] == Auth.contaDa(req)!.id),
      // Para o seletor de músicas do ministro: tom e primeira nota padrão, andamento e histórico.
      if (ministro)
        'repertorio': [
          for (final m in repertorio.values)
            if (m.ativo)
              {
                'id': m.id, 'titulo': m.titulo, 'cantor': m.cantor, 'tom': m.tomPadrao, 'bpm': m.bpm,
                if (m.primeiraNota.isNotEmpty) 'primeiraNota': m.primeiraNota,
                if (uso[m.id] case final u?) 'ultima': u.ultima,
                'vezes': uso[m.id]?.vezes ?? 0,
                if (meuUso[m.id] case final u?) 'minhaUltima': u.ultima,
                // Último tom em que a própria pessoa ministrou a música (coluna "Seu tom").
                if (meusTons[m.id] case final t?) ...{'tomMinistro': t.tom, 'dataTomMinistro': t.data},
                if (youtube(m.id) case final link?) 'youtube': link,
              },
        ],
      'cultos': [
        for (final (:c, :funcoes, :emElaboracao, :louvorVisivel) in meus)
            {
              'id': c.id,
              if (emElaboracao) 'emElaboracao': true,
              'podeEscolherMusicas': c.escalaLouvor && _podeNaConta(req, Permissao.musicasMinistro) &&
                  (c.da(TipoEscala.louvor)['Ministro'] ?? const <String>[]).contains(id),
              'data': c.data,
              'hora': c.hora,
              'rotulo': rotuloDia(c.data),
              'horaTexto': horaCurtaEscala(c.hora),
              'nome': c.nome,
              'ceia': c.ceia,
              'funcoes': [for (final s in funcoes) {'tipo': s.tipo.name, 'funcao': s.funcao}],
              // Quem serve junto, só nas escalas firmes da pessoa (em elaboração a equipe ainda muda).
              'equipes': _equipesDoCulto(c, id, {
                for (final s in funcoes)
                  if (_semanaFirmeEm(estados, s.tipo, segundaDaSemana(c.data))) s.tipo,
              }, nomesEquipe),
              'observacoes': _observacoesDoCulto(c, {for (final s in funcoes) s.tipo}),
              'musicas': [
                for (final m in c.escalaLouvor && louvorVisivel ? c.musicas : <Musica>[])
                  {
                    ...m.toJson(),
                    if (_primeiraNota(m, repertorio) case final nota when nota.isNotEmpty) 'primeiraNota': nota,
                    if (youtube(m.repertorioId) case final link?) 'youtube': link,
                    // "Observações para a banda" da ficha da música no repertório.
                    if (repertorio[m.repertorioId]?.observacoes.trim() case final obs? when obs.isNotEmpty) 'observacoes': obs,
                    if (repertorio[m.repertorioId] case final r? when r.observacoesDestaque) 'observacoesDestaque': true,
                  },
              ],
            },
      ],
      'semanasEmElaboracao': [
        for (final semana in semanasEmElaboracao.toList()..sort()) {'semana': semana, 'rotulo': rotuloSemana(semana)},
      ],
      'indisponibilidades': [
        if (_podeNaConta(req, Permissao.indisponibilidade))
          for (final i in _indisponibilidades())
            if (i.membroId == id && i.ate.compareTo(hoje) >= 0) {'id': i.id, 'de': i.de, 'ate': i.ate, 'motivo': i.motivo},
      ],
    });
  }

  /// POST /api/minha-escala/indisponivel {de, ate?, motivo?}
  Future<Response> _minhaIndisponibilidade(Request req) async {
    if (!_podeNaConta(req, Permissao.indisponibilidade)) return _erro(403, 'Seu perfil só pode consultar a escala.');
    final corpo = await _corpo(req);
    final id = _membroDaConta(req);
    if (id == null) return _erro(403, 'Sua conta ainda não está vinculada a um membro.');
    if ((dataEscala(corpo['de']) ?? '').compareTo(diaEscala(_agora())) < 0) return _erro(400, 'Escolha uma data a partir de hoje.');
    return _salvarIndisponibilidade(req, id, corpo);
  }

  /// POST /api/minha-escala/indisponivel/remover {id} — só uma indisponibilidade da própria pessoa.
  Future<Response> _removerMinhaIndisponibilidade(Request req) async {
    if (!_podeNaConta(req, Permissao.indisponibilidade)) return _erro(403, 'Seu perfil só pode consultar a escala.');
    final corpo = await _corpo(req);
    final id = _membroDaConta(req);
    if (id == null) return _erro(403, 'Sua conta ainda não está vinculada a um membro.');
    final ind = store.buscar('indisponibilidades', corpo['id'] as String? ?? '');
    if (ind == null || ind['membroId'] != id) return _erro(404, 'Aviso não encontrado.');
    await store.excluir('indisponibilidades', ind['id'] as String);
    await _auditar(req, tipo: 'indisponibilidade', acao: 'indisponibilidade-removida', alvo: _nomeMembro(id),
        detalhe: 'Aviso de ${ind['de']} a ${ind['ate']} removido pela própria pessoa');
    return _json({'ok': true});
  }

  // ---------- Cartazes ----------

  Future<Response> _listarCartazes(Request _) async {
    final lista = await cartazes.listar();
    return _json([
      for (final c in lista)
        {
          'nome': c.nome,
          'holyrics': '${Config.subpastaHolyrics}/${c.nome}',
          'url': '/cartazes/${Uri.encodeComponent(c.nome)}',
          'tamanho': c.tamanho,
          'modificado': c.modificado.toIso8601String(),
        }
    ]);
  }

  /// Corpo: bytes da imagem; nome em ?nome=arquivo.jpg
  Future<Response> _enviarCartaz(Request req) async {
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > Cartazes.tamanhoMaximo) return _erro(413, 'Imagem maior que 10 MB.');
    final bytes = await _lerBytes(req, Cartazes.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Imagem maior que 10 MB.');
    try {
      final nome = await cartazes.salvar(req.url.queryParameters['nome'] ?? 'cartaz', bytes);
      store.avisar('cartazes');
      return _json({'nome': nome, 'holyrics': '${Config.subpastaHolyrics}/$nome'}, status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  Future<Response> _excluirCartaz(Request _, String nome) async {
    if (!await cartazes.excluir(Uri.decodeComponent(nome))) return _erro(404, 'Cartaz não encontrado.');
    store.avisar('cartazes');
    return _json({'ok': true});
  }

  // ---------- Galeria do site (carrossel da página inicial) ----------

  /// Fotos na ordem do carrossel.
  List<Map<String, dynamic>> _fotos() => [...store.listar('galeria')]
    ..sort((a, b) => ((a['ordem'] as num?) ?? 0).compareTo((b['ordem'] as num?) ?? 0));

  static Map<String, dynamic> _fotoJson(Map<String, dynamic> f) => {
        ...f,
        'url': '/galeria/${f['arquivo']}',
        'urlMiniatura': '/galeria/${f['miniatura']}',
      };

  static String? _validarLegenda(Object? v) =>
      v is String && v.trim().length > 140 ? 'Legenda muito longa (máximo 140 letras).' : null;

  static String? _validarLink(Object? v) {
    if (v is! String || v.trim().isEmpty) return null;
    return RegExp(r'^https://\S+$').hasMatch(v.trim()) ? null : 'O link precisa começar com https://';
  }

  /// Corpo: bytes da foto; legenda opcional em ?legenda=
  Future<Response> _enviarFoto(Request req) async {
    if (store.listar('galeria').length >= Galeria.maximoFotos) {
      return _erro(400, 'A galeria já tem ${Galeria.maximoFotos} fotos. Exclua alguma antes de enviar outra.');
    }
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > Galeria.tamanhoMaximo) return _erro(413, 'Foto maior que 15 MB.');
    final bytes = await _lerBytes(req, Galeria.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Foto maior que 15 MB.');
    final legenda = (req.url.queryParameters['legenda'] ?? '').trim();
    final erro = _validarLegenda(legenda);
    if (erro != null) return _erro(400, erro);
    try {
      final r = await galeria.salvar(bytes);
      final ordens = [for (final f in store.listar('galeria')) (f['ordem'] as num?)?.toInt() ?? 0];
      final doc = <String, dynamic>{
        'id': novoId(),
        'arquivo': r.arquivo,
        'miniatura': r.miniatura,
        'largura': r.largura,
        'altura': r.altura,
        'legenda': legenda,
        'link': '',
        'ativo': true,
        'ordem': ordens.isEmpty ? 0 : ordens.reduce((a, b) => a > b ? a : b) + 1,
        'criadoEm': _agora().toIso8601String(),
      };
      await store.salvar('galeria', doc);
      return _json(_fotoJson(doc), status: 201);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Corpo: {"legenda", "link", "ativo"} (só os campos a mudar).
  Future<Response> _atualizarFoto(Request req, String id) async {
    final atual = store.buscar('galeria', id);
    if (atual == null) return _erro(404, 'Foto não encontrada.');
    final corpo = await _corpo(req);
    final erro = _validarLegenda(corpo['legenda']) ?? _validarLink(corpo['link']);
    if (erro != null) return _erro(400, erro);
    if (corpo.containsKey('ativo') && corpo['ativo'] is! bool) return _erro(400, '"ativo" deve ser verdadeiro ou falso.');
    final doc = {
      ...atual,
      if (corpo['legenda'] is String) 'legenda': (corpo['legenda'] as String).trim(),
      if (corpo['link'] is String) 'link': (corpo['link'] as String).trim(),
      if (corpo['ativo'] is bool) 'ativo': corpo['ativo'],
    };
    await store.salvar('galeria', doc);
    return _json(_fotoJson(doc));
  }

  /// Corpo: lista de ids na nova ordem (a primeira é a capa).
  Future<Response> _ordenarGaleria(Request req) async {
    final ids = jsonDecode(await req.readAsString());
    if (ids is! List) return _erro(400, 'Envie a lista de ids.');
    final docs = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i++) {
      final atual = store.buscar('galeria', ids[i] as String);
      if (atual != null) docs.add({...atual, 'ordem': i});
    }
    await store.salvarVarios('galeria', docs);
    return _json({'ok': true});
  }

  Future<Response> _excluirFoto(Request _, String id) async {
    final atual = store.buscar('galeria', id);
    if (atual == null) return _erro(404, 'Foto não encontrada.');
    await galeria.excluir([atual['arquivo'] as String, atual['miniatura'] as String]);
    await store.excluir('galeria', id);
    return _json({'ok': true});
  }

  /// GET /galeria/<arquivo> — foto pública (o nome é aleatório e muda a cada envio: cache longo).
  Future<Response> _fotoGaleria(Request _, String arquivo) async {
    final f = galeria.arquivo(arquivo);
    if (f == null || !await f.exists()) return Response.notFound('Não encontrado');
    return Response.ok(f.openRead(),
        headers: {'content-type': 'image/jpeg', 'cache-control': 'public, max-age=31536000, immutable'});
  }

  // ---------- Momentos (fotos e vídeos dos eventos) ----------

  static Map<String, dynamic> _midiaJson(Map<String, dynamic> m) => {
        ...m,
        'url': '/momentos/${m['arquivo']}',
        if (m['miniatura'] != null) 'urlMiniatura': '/momentos/${m['miniatura']}',
        if (m['capa'] != null) 'urlCapa': '/momentos/${m['capa']}',
      };

  Map<String, dynamic> _momentoJson(Map<String, dynamic> m, {Set<String> naFaixa = const {}}) => {
        ...m,
        'midias': [for (final x in _midiasDe(m)) _midiaJson(x)],
        'naFaixa': naFaixa.contains(m['id']),
      };

  static List<Map<String, dynamic>> _midiasDe(Map<String, dynamic> m) =>
      [for (final x in (m['midias'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  Future<void> _filaMomentos = Future.value();

  /// Lê o momento atual, aplica [mudar] e grava, um de cada vez (envios simultâneos não se
  /// sobrescrevem). [mudar] devolve o documento novo, ou null para não gravar nada.
  /// Devolve o documento gravado, ou null se o momento não existe ou nada mudou.
  Future<Map<String, dynamic>?> _mudarMomento(String id, Map<String, dynamic>? Function(Map<String, dynamic> atual) mudar) {
    final operacao = _filaMomentos.then((_) async {
      final atual = store.buscar('momentos', id);
      if (atual == null) return null;
      final doc = mudar(atual);
      if (doc != null) await store.salvar('momentos', doc);
      return doc;
    });
    _filaMomentos = operacao.then((_) {}, onError: (_) {});
    return operacao;
  }

  /// Todos os momentos para o painel, mais recentes primeiro.
  List<Map<String, dynamic>> _listaMomentos() {
    final todos = store.listar('momentos').toList();
    final naFaixa = {for (final m in momentosDaFaixa(todos, _agora())) m['id'] as String};
    todos.sort((a, b) {
      final c = ((b['data'] as String?) ?? '').compareTo((a['data'] as String?) ?? '');
      return c != 0 ? c : ((b['criadoEm'] as String?) ?? '').compareTo((a['criadoEm'] as String?) ?? '');
    });
    return [for (final m in todos) _momentoJson(m, naFaixa: naFaixa)];
  }

  /// Valida título e data do corpo; devolve a mensagem de erro ou null.
  static String? _validarMomento(Map<String, dynamic> corpo, {required bool novo}) {
    final titulo = corpo['titulo'];
    if (novo || corpo.containsKey('titulo')) {
      if (titulo is! String || titulo.trim().isEmpty) return 'Informe o nome do evento.';
      if (titulo.trim().length > Momentos.tituloMaximo) return 'Nome muito longo (máximo ${Momentos.tituloMaximo} letras).';
    }
    if ((novo || corpo.containsKey('data')) && lerDataMomento(corpo['data']) == null) return 'Data inválida.';
    if (corpo.containsKey('ativo') && corpo['ativo'] is! bool) return '"ativo" deve ser verdadeiro ou falso.';
    return null;
  }

  /// Corpo: {"titulo", "data": "AAAA-MM-DD"}.
  Future<Response> _criarMomento(Request req) async {
    final corpo = await _corpo(req);
    final erro = _validarMomento(corpo, novo: true);
    if (erro != null) return _erro(400, erro);
    final doc = <String, dynamic>{
      'id': novoId(),
      'titulo': (corpo['titulo'] as String).trim(),
      'data': corpo['data'],
      'ativo': true,
      'midias': <Map<String, dynamic>>[],
      'criadoEm': _agora().toIso8601String(),
    };
    await store.salvar('momentos', doc);
    return _json(_momentoJson(doc), status: 201);
  }

  /// Corpo: {"titulo", "data", "ativo"} (só os campos a mudar).
  Future<Response> _atualizarMomento(Request req, String id) async {
    if (store.buscar('momentos', id) == null) return _erro(404, 'Momento não encontrado.');
    final corpo = await _corpo(req);
    final erro = _validarMomento(corpo, novo: false);
    if (erro != null) return _erro(400, erro);
    final doc = await _mudarMomento(id, (atual) => {
          ...atual,
          if (corpo['titulo'] is String) 'titulo': (corpo['titulo'] as String).trim(),
          if (corpo.containsKey('data')) 'data': corpo['data'],
          if (corpo['ativo'] is bool) 'ativo': corpo['ativo'],
        });
    if (doc == null) return _erro(404, 'Momento não encontrado.');
    return _json(_momentoJson(doc));
  }

  Future<Response> _excluirMomento(Request _, String id) async {
    Map<String, dynamic>? removido;
    final operacao = _filaMomentos.then((_) async {
      removido = store.buscar('momentos', id);
      if (removido != null) await store.excluir('momentos', id);
    });
    _filaMomentos = operacao.then((_) {}, onError: (_) {});
    await operacao;
    if (removido == null) return _erro(404, 'Momento não encontrado.');
    await momentos.excluir([for (final x in _midiasDe(removido!)) ...Momentos.arquivosDa(x)]);
    return _json({'ok': true});
  }

  /// Corpo: o arquivo (foto JPG/PNG ou vídeo MP4/WebM). ?legenda= e ?duracao= (segundos) opcionais.
  Future<Response> _enviarMidia(Request req, String id) async {
    final atual = store.buscar('momentos', id);
    if (atual == null) return _erro(404, 'Momento não encontrado.');
    final cheio = 'Este momento já tem ${Momentos.midiasPorMomento} fotos e vídeos. Exclua algum antes de enviar outro.';
    if (_midiasDe(atual).length >= Momentos.midiasPorMomento) return _erro(400, cheio);
    final legenda = (req.url.queryParameters['legenda'] ?? '').trim();
    if (legenda.length > Momentos.legendaMaxima) return _erro(400, 'Legenda muito longa (máximo ${Momentos.legendaMaxima} letras).');
    final duracao = double.tryParse(req.url.queryParameters['duracao'] ?? '');
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > Momentos.videoMaximo) return _erro(413, 'Arquivo maior que 80 MB.');

    // Lê o começo para saber se é foto ou vídeo; o vídeo vai direto para o disco.
    final partes = StreamIterator(req.read());
    final inicio = BytesBuilder(copy: false);
    while (inicio.length < 12 && await partes.moveNext()) {
      inicio.add(partes.current);
    }
    final primeiro = inicio.takeBytes();
    Stream<List<int>> resto() async* {
      while (await partes.moveNext()) {
        yield partes.current;
      }
    }

    final Map<String, dynamic> midia;
    try {
      if (Momentos.tipoVideo(primeiro) != null) {
        final nome = await momentos.salvarVideo(primeiro, resto());
        midia = {
          'tipo': 'video',
          'arquivo': nome,
          if (duracao != null && duracao.isFinite && duracao > 0) 'duracao': (duracao * 10).round() / 10,
        };
      } else {
        final b = BytesBuilder(copy: false)..add(primeiro);
        await for (final parte in resto()) {
          b.add(parte);
          if (b.length > Momentos.fotoMaxima) return _erro(413, 'Foto maior que 15 MB.');
        }
        final r = await momentos.salvarFoto(b.takeBytes());
        midia = {'tipo': 'foto', 'arquivo': r.arquivo, 'miniatura': r.miniatura, 'largura': r.largura, 'altura': r.altura};
      }
    } on FormatException catch (e) {
      return _erro(e.message.startsWith('Vídeo maior') ? 413 : 400, e.message);
    }
    midia
      ..['id'] = novoId()
      ..['legenda'] = legenda
      ..['criadoEm'] = _agora().toIso8601String();
    var lotado = false;
    final doc = await _mudarMomento(id, (atual) {
      final lista = _midiasDe(atual);
      if (lista.length >= Momentos.midiasPorMomento) {
        lotado = true;
        return null;
      }
      return {...atual, 'midias': [...lista, midia]};
    });
    if (doc == null) {
      await momentos.excluir(Momentos.arquivosDa(midia));
      return lotado ? _erro(400, cheio) : _erro(404, 'Momento não encontrado.');
    }
    return _json(_midiaJson(midia), status: 201);
  }

  /// Mídia [mid] do momento [id], ou null.
  Map<String, dynamic>? _midia(String id, String mid) {
    final m = store.buscar('momentos', id);
    return m == null ? null : _midiasDe(m).where((x) => x['id'] == mid).firstOrNull;
  }

  /// Troca a mídia [mid] por [mudar] dela, na fila. Devolve a mídia nova (null: não existe).
  Future<Map<String, dynamic>?> _mudarMidia(String id, String mid, Map<String, dynamic> Function(Map<String, dynamic>) mudar) async {
    Map<String, dynamic>? nova;
    await _mudarMomento(id, (atual) {
      final lista = _midiasDe(atual);
      final i = lista.indexWhere((x) => x['id'] == mid);
      if (i < 0) return null;
      lista[i] = nova = mudar(lista[i]);
      return {...atual, 'midias': lista};
    });
    return nova;
  }

  /// Corpo: JPEG com um quadro do vídeo (gerado no navegador), usado como capa.
  Future<Response> _capaMidia(Request req, String id, String mid) async {
    final midia = _midia(id, mid);
    if (midia == null) return _erro(404, 'Vídeo não encontrado.');
    if (midia['tipo'] != 'video') return _erro(400, 'Só vídeos têm capa.');
    final bytes = await _lerBytes(req, Momentos.fotoMaxima);
    if (bytes == null) return _erro(413, 'Capa maior que 15 MB.');
    final String nome;
    try {
      nome = await momentos.salvarCapa(bytes);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    String? antiga;
    final nova = await _mudarMidia(id, mid, (x) {
      antiga = x['capa'] as String?;
      return {...x, 'capa': nome};
    });
    await momentos.excluir([nova == null ? nome : antiga]);
    if (nova == null) return _erro(404, 'Vídeo não encontrado.');
    return _json(_midiaJson(nova));
  }

  /// Corpo: {"legenda"}.
  Future<Response> _atualizarMidia(Request req, String id, String mid) async {
    if (_midia(id, mid) == null) return _erro(404, 'Foto ou vídeo não encontrado.');
    final legenda = (await _corpo(req))['legenda'];
    if (legenda is! String) return _erro(400, 'Envie a legenda.');
    if (legenda.trim().length > Momentos.legendaMaxima) {
      return _erro(400, 'Legenda muito longa (máximo ${Momentos.legendaMaxima} letras).');
    }
    final nova = await _mudarMidia(id, mid, (x) => {...x, 'legenda': legenda.trim()});
    if (nova == null) return _erro(404, 'Foto ou vídeo não encontrado.');
    return _json(_midiaJson(nova));
  }

  Future<Response> _excluirMidia(Request _, String id, String mid) async {
    Map<String, dynamic>? removida;
    await _mudarMomento(id, (atual) {
      final lista = _midiasDe(atual);
      removida = lista.where((x) => x['id'] == mid).firstOrNull;
      if (removida == null) return null;
      return {...atual, 'midias': lista.where((x) => x['id'] != mid).toList()};
    });
    if (removida == null) return _erro(404, 'Foto ou vídeo não encontrado.');
    await momentos.excluir(Momentos.arquivosDa(removida!));
    return _json({'ok': true});
  }

  /// Corpo: lista com os ids das mídias na nova ordem (as que faltarem vão para o fim).
  Future<Response> _ordenarMidias(Request req, String id) async {
    if (store.buscar('momentos', id) == null) return _erro(404, 'Momento não encontrado.');
    final ids = jsonDecode(await req.readAsString());
    if (ids is! List) return _erro(400, 'Envie a lista de ids.');
    int pos(Map<String, dynamic> x) {
      final i = ids.indexOf(x['id']);
      return i < 0 ? ids.length : i;
    }

    await _mudarMomento(id, (atual) => {...atual, 'midias': _midiasDe(atual)..sort((a, b) => pos(a).compareTo(pos(b)))});
    return _json({'ok': true});
  }

  /// GET /momentos/<arquivo> — foto ou vídeo público (nome aleatório: cache longo; vídeo com Range).
  Future<Response> _arquivoMomento(Request req, String arquivo) async {
    final f = momentos.arquivo(arquivo);
    if (f == null || !await f.exists()) return Response.notFound('Não encontrado');
    final tipo = arquivo.endsWith('.mp4') ? 'video/mp4' : arquivo.endsWith('.webm') ? 'video/webm' : 'image/jpeg';
    return respostaComRange(req, f, tipo);
  }

  /// Endereço público para links completos (prévia do WhatsApp exige endereço absoluto).
  String _enderecoPublico(Request req) {
    final base = _urlBase;
    if (base.startsWith('http')) return base.replaceFirst(RegExp(r'/+$'), '');
    final u = req.requestedUri;
    return '${u.scheme}://${u.authority}';
  }

  /// Momento da faixa (público) pelo id, ou null.
  Map<String, dynamic>? _momentoPublico(String? id) => id == null || id.isEmpty
      ? null
      : momentosDaFaixa(store.listar('momentos'), _agora()).where((m) => m['id'] == id).firstOrNull;

  /// GET / — página inicial. Com ?momento=<id>, já vem com a prévia do link (WhatsApp etc.)
  /// daquele momento; sem, a prévia mostra o nome da igreja e a imagem padrão.
  Response _paginaInicial(Request req) {
    if (cfg?.siteAtivo != true) return Response.found('/painel');
    final origem = _enderecoPublico(req);
    final m = _momentoPublico(req.url.queryParameters['momento']);
    if (m == null) {
      return _pagina('inicio.html',
          previa: _etiquetasPadrao(origem,
              titulo: nomeIgreja, descricao: 'Avisos, agenda, horários dos cultos e pedidos de oração.', url: '$origem/'));
    }
    final temImagem = _midiasDe(m).any((x) => x['tipo'] == 'foto' || x['capa'] != null);
    return _pagina('inicio.html',
        titulo: '${m['titulo']} · $nomeIgreja',
        previa: etiquetasPrevia(
          titulo: m['titulo'] as String,
          descricao: '${descricaoMomento(m)} · $nomeIgreja',
          url: '$origem/?momento=${Uri.encodeQueryComponent(m['id'] as String)}',
          site: nomeIgreja,
          imagem: temImagem ? '$origem/momentos/${m['id']}/previa.jpg' : '$origem/previa.jpg',
          largura: larguraPrevia,
          altura: alturaPrevia,
        ));
  }

  /// Prévias já geradas, pela foto de origem (a foto muda de nome quando é trocada).
  final Map<String, Uint8List> _previas = {};

  /// GET /momentos/<id>/previa.jpg — 1200×630 da primeira foto (ou capa do vídeo) do momento.
  Future<Response> _imagemPreviaMomento(Request req, String id) async {
    final m = _momentoPublico(id);
    final origem = m == null
        ? null
        : _midiasDe(m)
            .map((x) => x['tipo'] == 'foto' ? x['arquivo'] as String? : x['capa'] as String?)
            .whereType<String>()
            .firstOrNull;
    final f = origem == null ? null : momentos.arquivo(origem);
    if (f == null || !await f.exists()) return Response.notFound('Não encontrado');
    final jpeg = await f.readAsBytes();
    return _previaDe('mom:$origem', () => Isolate.run(() => imagemPrevia(jpeg)));
  }

  /// Momentos da faixa da página inicial, só com o que é público.
  List<Map<String, dynamic>> _momentosPublicos() => [
        for (final m in momentosDaFaixa(store.listar('momentos'), _agora()))
          {
            'id': m['id'],
            'titulo': m['titulo'],
            'data': m['data'],
            'midias': [
              for (final x in _midiasDe(m))
                {
                  'id': x['id'],
                  'tipo': x['tipo'],
                  'url': '/momentos/${x['arquivo']}',
                  if (x['miniatura'] != null) 'miniatura': '/momentos/${x['miniatura']}',
                  if (x['capa'] != null) 'capa': '/momentos/${x['capa']}',
                  'legenda': x['legenda'] ?? '',
                  if (x['duracao'] != null) 'duracao': x['duracao'],
                },
            ],
          },
      ];

  // ---------- Holyrics / backup / tempo real ----------

  Future<Response> _holyrics(Request req, String acao) async {
    if (!acoesPermitidas.contains(acao)) return _erro(403, 'Ação não permitida: $acao');
    return _chamarHolyrics(acao, await req.readAsString(), usuario: Auth.contaDa(req)?.nome ?? '');
  }

  /// Catálogo para o seletor administrativo; nunca inclui token nem objetos de tema completos.
  Future<Response> _adminTemas(Request req) async {
    final forcar = req.url.queryParameters['atualizar'] == '1';
    if (!forcar && _temasAtualizados != null &&
        DateTime.now().difference(_temasAtualizados!) < const Duration(minutes: 5)) {
      return _json({'temas': _temasCache, 'atualizadoEm': _temasAtualizados!.toIso8601String(),
        'desatualizado': false, 'miniaturasDisponiveis': _temasCache.any((t) => t.containsKey('thumbnail'))});
    }
    try {
      final r = await holyrics.chamar('GetThemes', '{}');
      final j = jsonDecode(r.corpo) as Map;
      if (j['status'] != 'ok' || j['data'] is! List) throw const FormatException('Temas indisponíveis');
      final temas = <Map<String, String>>[];
      // Lista inteira: o Holyrics pode ter bem mais que algumas dezenas de temas. O teto é só proteção.
      for (final t in (j['data'] as List).take(maximoTemas)) {
        if (t is! Map || t['id'] is! String || t['name'] is! String) continue;
        final id = t['id'] as String;
        final name = t['name'] as String;
        if (id.isEmpty || id.length > 100 || name.isEmpty || name.length > 120) continue;
        temas.add({'id': id, 'name': name});
      }
      // Em lotes pequenos para não ultrapassar o timeout da ponte WebSocket.
      for (var i = 0; i < temas.length; i += 10) {
        final grupo = temas.skip(i).take(10).toList();
        try {
          final imagem = await holyrics.chamar('GetThumbnail', jsonEncode({
            'type': 'theme', 'ids': [for (final t in grupo) t['id']]
          }));
          final mini = jsonDecode(imagem.corpo) as Map;
          if (mini['status'] != 'ok' || mini['data'] is! List) continue;
          for (final item in mini['data'] as List) {
            if (item is! Map || item['id'] is! String || item['image'] is! String) continue;
            final base64 = item['image'] as String;
            if (base64.length > 90000 || !RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(base64)) continue;
            try { base64Decode(base64); } catch (_) { continue; }
            for (final t in grupo.where((t) => t['id'] == item['id'])) { t['thumbnail'] = base64; }
          }
        } catch (_) {
          // Sem permissão de miniatura: nomes continuam selecionáveis.
        }
      }
      _temasCache = temas;
      _temasAtualizados = DateTime.now();
      return _json({'temas': temas, 'atualizadoEm': _temasAtualizados!.toIso8601String(),
        'desatualizado': false, 'miniaturasDisponiveis': temas.any((t) => t.containsKey('thumbnail'))});
    } catch (_) {
      return _temasAtualizados == null ? _erro(503, 'Holyrics indisponível ou sem permissão GetThemes.')
          : _json({'temas': _temasCache, 'atualizadoEm': _temasAtualizados!.toIso8601String(),
              'desatualizado': true, 'miniaturasDisponiveis': _temasCache.any((t) => t.containsKey('thumbnail'))});
    }
  }

  /// Chama o Holyrics e, se deu certo, registra no histórico (com o nome de quem projetou).
  Future<Response> _chamarHolyrics(String acao, String corpo, {String usuario = ''}) async {
    final r = await holyrics.chamar(acao, corpo);
    if (_ok(r.corpo) && Historico.acoes.contains(acao)) {
      await historico.registrar(acao, corpo, usuario: usuario);
      store.avisar('historico');
    }
    return Response(r.status, body: r.corpo, headers: jsonHeaders);
  }

  static bool _ok(String corpo) {
    try {
      return (jsonDecode(corpo) as Map)['status'] == 'ok';
    } catch (_) {
      return false;
    }
  }

  /// Corpo opcional: {"tema": "...", "segundos": 10, "porSlide": 3, "dias": 30}
  Future<Response> _projetarRespondidas(Request req) async {
    final corpo = await _corpo(req);
    final dias = (corpo['dias'] as num?)?.toInt() ?? cfg?.diasRespondidas ?? 30;
    final respondidas = oracoesRespondidas(_motivos(), _agora(), dias: dias);
    if (respondidas.isEmpty) return _erro(400, 'Nenhuma oração respondida (pública) nos últimos $dias dias.');
    final slides = montarSlidesGratidao(respondidas,
        porSlide: (corpo['porSlide'] as num?)?.toInt() ?? 3, comTexto: cfg?.textoMotivos ?? true);
    final segundos = (corpo['segundos'] as num?)?.toInt() ?? cfg?.segundosPorSlide ?? 10;
    final tema = corpo['tema'] as String? ?? cfg?.temaPadrao ?? '';
    return _chamarHolyrics(
      usuario: Auth.contaDa(req)?.nome ?? '',
      'ShowQuickPresentation',
      jsonEncode({
        'slides': [for (final s in slides) {'text': s, 'duration': segundos}],
        if (slides.length > 1) 'automatic': {'seconds': segundos, 'repeat': true},
        if (tema.isNotEmpty) 'theme': {'name': tema},
      }),
    );
  }

  Future<Response> _historico(Request req) async {
    final limite = int.tryParse(req.url.queryParameters['limite'] ?? '') ?? 300;
    return _json(await historico.listar(limite: limite.clamp(1, 2000)));
  }

  /// GET /api/auditoria?tipo=escala|musicas|repertorio|roteiro|indisponibilidade&limite=n
  /// — trilha de quem alterou escalas, repertório, músicas escolhidas, roteiros e
  /// indisponibilidades (permissão admin, conferida em [permissaoDaRota]).
  Future<Response> _listarAuditoria(Request req) async {
    final tipo = req.url.queryParameters['tipo'] ?? '';
    if (tipo.isNotEmpty && !Auditoria.tipos.contains(tipo)) return _erro(400, 'Tipo inválido.');
    // Com "pagina": uma página com o total (a tela da Auditoria). Sem ela: a lista simples de sempre.
    if (req.url.queryParameters.containsKey('pagina')) {
      final porPagina = (int.tryParse(req.url.queryParameters['porPagina'] ?? '') ?? 25).clamp(5, 100);
      final r = await auditoria.pagina(
          tipo: tipo, busca: req.url.queryParameters['q'] ?? '',
          pagina: int.tryParse(req.url.queryParameters['pagina'] ?? '') ?? 1, porPagina: porPagina);
      return _json({'eventos': r.eventos, 'total': r.total, 'porPagina': porPagina});
    }
    final limite = int.tryParse(req.url.queryParameters['limite'] ?? '') ?? 300;
    return _json(await auditoria.listar(tipo: tipo, limite: limite.clamp(1, 2000)));
  }

  /// Registra na auditoria a alteração feita nesta requisição (quem fez vem da sessão).
  /// "Bazar de Natal · Caixa 1": o alvo dos eventos de caixa na auditoria.
  String _alvoCaixaBazar(Map<String, dynamic> caixa) =>
      '${store.buscar('bazarEdicoes', '${caixa['edicaoId']}')?['nome'] ?? 'Edição do Bazar'} · ${caixa['nome'] ?? 'Caixa'}';

  Future<void> _auditar(Request req,
      {required String tipo, required String acao, required String alvo, String detalhe = ''}) {
    final conta = Auth.contaDa(req);
    return auditoria.registrar(
        tipo: tipo, acao: acao, alvo: alvo, detalhe: detalhe,
        usuario: conta?.nome ?? '', perfil: conta?.perfil.id ?? '');
  }

  /// "Dom 15/11 · 19h" — cabeçalho dos eventos de auditoria de um culto.
  static String _alvoCulto(Map<String, dynamic> doc) =>
      '${rotuloDia(doc['data'] as String)} · ${horaCurtaEscala(doc['hora'] as String)}';

  static String _alvoMusica(String titulo, String cantor) => '$titulo — $cantor';

  /// "novembro de 2026" para os eventos de gerar/repetir escalas.
  static String _nomeMes(int ano, int mes) => '${nomesMeses[mes - 1]} de $ano';

  String _nomeMembro(String id) => store.buscar('membros', id)?['nome'] as String? ?? '(pessoa removida)';

  Response _resumoSemanal(Request _) => _json({
        'texto': montarResumoSemanal(
          recados: _recadosComAuto(),
          motivos: _motivos(),
          membros: _membros(),
          agora: _agora(),
          igreja: nomeIgreja,
          urlPedidos: urlOracao,
          eventos: _eventosDaSemana(),
          visitas: _visitas(),
          textoMotivos: cfg?.textoMotivos ?? true,
        ),
      });

  /// Eventos de hoje até o fim da próxima semana (o resumo filtra até sábado).
  List<Evento> _eventosDaSemana() {
    final a = agenda;
    if (a == null) return const [];
    final hoje = DateTime(_agora().year, _agora().month, _agora().day);
    return a.eventos(de: hoje, ate: hoje.add(const Duration(days: 8)));
  }

  // ---------- Agenda (Google) ----------

  /// GET /api/agenda?dias=30 — próximos eventos e o estado da sincronização.
  Response _agenda(Request req) {
    final a = agenda;
    final dias = (int.tryParse(req.url.queryParameters['dias'] ?? '') ?? 30).clamp(1, 120);
    return _json({
      ...?a?.estado(),
      'configurada': a?.configurada ?? false,
      'eventos': [for (final e in a?.proximos(dias: dias) ?? const <Evento>[]) _eventoJson(e)],
    });
  }

  static Map<String, dynamic> _eventoJson(Evento e) => {
        ...e.toJson(),
        // Textos prontos para o painel web.
        'dia': diaPorExtenso(e.inicio),
        'horario': horario(e),
        'textoRecado': textoRecadoDoEvento(e),
      };

  /// Resposta de erro do Google, com o link da ajuda que explica como resolver.
  static Response _erroGoogle(ErroGoogle e, {Map<String, dynamic> extra = const {}}) =>
      _json({'erro': e.mensagem, 'ajuda': e.ajuda, ...extra}, status: e.status);

  Future<Response> _naAgenda(Future<Response> Function(AgendaGoogle a) acao) async {
    final a = agenda;
    if (a == null) return _erro(501, 'Agenda indisponível.');
    try {
      return await acao(a);
    } on ErroGoogle catch (e) {
      return _erroGoogle(e);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Corpo: {"titulo", "inicio", "fim", "diaInteiro", "local", "descricao"} (fim exclusivo no dia inteiro).
  Future<Response> _criarEvento(Request req) => _naAgenda((a) async {
        final dados = DadosEvento.fromJson(await _corpo(req));
        return _json(_eventoJson(await a.criar(dados)), status: 201);
      });

  Future<Response> _atualizarEvento(Request req, String id) => _naAgenda((a) async {
        final dados = DadosEvento.fromJson(await _corpo(req));
        return _json(_eventoJson(await a.atualizar(Uri.decodeComponent(id), dados)));
      });

  Future<Response> _excluirEvento(Request req, String id) => _naAgenda((a) async {
        await a.excluir(Uri.decodeComponent(id));
        return _json({'ok': true});
      });

  /// Corpo: {"chave": <conteúdo do arquivo JSON>, "calendarioId": "..." (opcional)}.
  /// Testa o acesso à agenda e só então guarda a chave em data/.
  Future<Response> _adminContaServico(Request req) async {
    final a = agenda, c = cfg, conta = agenda?.conta;
    if (a == null || c == null || conta == null) return _erro(501, 'Agenda indisponível.');
    final corpo = await _corpo(req);
    final Map<String, dynamic> chave;
    try {
      final bruta = corpo['chave'];
      chave = ContaServicoGoogle.validar(bruta is String ? bruta : jsonEncode(bruta));
    } on FormatException catch (e) {
      return _json({'erro': e.message, 'ajuda': '$ajudaAgenda#erro-chave'}, status: 400);
    }
    final idInformado = (corpo['calendarioId'] as String? ?? '').trim();
    if (idInformado.contains(RegExp(r'[\s/]')) || idInformado.length > 300) {
      return _json({'erro': 'ID da agenda inválido.', 'ajuda': '$ajudaAgenda#id-agenda'}, status: 400);
    }
    final id = idInformado.isNotEmpty ? idInformado : c.agendaCalendarioId;
    if (id.isEmpty) {
      return _json({
        'erro': 'Informe o ID da agenda (Google Agenda › Configurações e compartilhamento › Integrar agenda).',
        'ajuda': '$ajudaAgenda#id-agenda',
      }, status: 400);
    }
    final email = chave['client_email'] as String;
    try {
      final acesso = await a.testarConta(chave, id);
      if (idInformado.isNotEmpty) await c.atualizar({'agendaCalendarioId': idInformado});
      await conta.salvar(chave);
      await a.atualizarAgora();
      return _json({'agenda': acesso.nome, 'permissao': acesso.permissao, 'contaServico': email, 'estado': a.estado()});
    } on ErroGoogle catch (e) {
      return _erroGoogle(e, extra: {'contaServico': email});
    }
  }

  /// Testa a chave já guardada (útil depois de mudar o compartilhamento da agenda).
  Future<Response> _adminTestarContaServico(Request _) => _naAgenda((a) async {
        final cal = a.calendario;
        if (cal == null) return _erro(400, 'Nenhuma conta de serviço ligada.');
        final acesso = await cal.testarAcesso();
        await a.atualizarAgora();
        return _json({'agenda': acesso.nome, 'permissao': acesso.permissao, 'contaServico': a.conta?.email, 'estado': a.estado()});
      });

  /// Volta para o modo só leitura (iCal, se houver endereço). A chave é apagada do servidor.
  Future<Response> _adminRemoverContaServico(Request _) => _naAgenda((a) async {
        await a.conta?.remover();
        await a.atualizarAgora();
        return _json({'estado': a.estado()});
      });

  Future<Response> _adminAgendaAtualizar(Request req) async {
    final a = agenda;
    if (a == null || !a.configurada) return _erro(400, 'Informe o endereço da agenda primeiro.');
    await a.atualizarAgora();
    return _agenda(req);
  }

  /// Corpo: {"url": "..."} — testa sem salvar.
  Future<Response> _adminAgendaTestar(Request req) async {
    final url = ((await _corpo(req))['url'] as String? ?? '').trim();
    if (!enderecoAgendaValido(url)) return _erro(400, 'Endereço inválido. Cole o "Endereço secreto no formato iCal".');
    try {
      final eventos = await AgendaGoogle.testar(url, cliente: clienteAgenda, agora: _agora());
      return _json({
        'eventos': eventos.length,
        'proximos': [for (final e in eventos.take(5)) '${diaCurto(e.inicio)} ${horario(e)} — ${e.titulo}'],
      });
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  /// Slides do mural da recepção: só dados públicos (sem quem enviou, sem pedidos particulares).
  /// `?tela=boas-vindas` é a TV de boas-vindas: só os nomes de hoje de quem autorizou a menção.
  Response _mural(Request req) {
    final nomes = nomesParaBoasVindas(_visitas(), _agora());
    if (req.url.queryParameters['tela'] == 'boas-vindas') {
      return _json({
        'tela': 'boas-vindas',
        'atualizado': _agora().toIso8601String(),
        'igreja': _termo.igreja,
        'nomes': nomes,
        'qr': cfg?.visitanteQrAtivo == false ? null : '/qr-visitante.png',
        'fundo': _fundoTv('boas-vindas'),
      });
    }
    final slides = montarMural(
      visitantesHoje: cfg?.muralBoasVindas == true ? nomes : const [],
      recados: _recadosComAuto(),
      motivos: _motivos(),
      agora: _agora(),
      urlCartaz: _urlCartaz,
      urlQr: '/mural/qr-oracao.png',
      urlQrMensagens: '/mural/qr-mensagens.png',
      motivosPorSlide: cfg?.motivosPorSlide ?? 5,
      eventos: _eventosDoMural(),
      diasEventos: cfg?.agendaDiasMural ?? 7,
      mostrarDescricao: cfg?.agendaMostrarDescricao ?? true,
      textoMotivos: cfg?.textoMotivos ?? true,
    );
    // Bazar perto (ou acontecendo): primeiro slide, com o QR da vitrine.
    final slideBazar = bazar.slideTv();
    return _json({
      'atualizado': _agora().toIso8601String(),
      'slides': [
        if (slideBazar != null) SlideMural.qr(slideBazar.titulo, slideBazar.texto, '/bazar/qr.png').toJson(),
        for (final s in slides) s.toJson(),
      ],
      'fundo': _fundoTv('mural'),
    });
  }

  /// Fundo da TV para o mural.html; a imagem só vai quando o arquivo existe.
  Map<String, dynamic> _fundoTv(String tela) {
    final f = cfg?.fundoTv(FundosTv.telas[tela]!);
    final imagem = f == null || f.imagem.isEmpty || !fundosTv.existe(f.imagem) ? null : '/fundo-tv/${f.imagem}';
    return {'cor': f?.cor ?? Configuracoes.corFundoPadrao, 'imagem': imagem, 'escurecer': f?.escurecer ?? 55};
  }

  /// POST /api/admin/fundo-tv?tela=mural|boas-vindas — corpo: bytes da imagem. Troca e apaga a anterior.
  Future<Response> _enviarFundoTv(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final tela = req.url.queryParameters['tela'] ?? '';
    final prefixo = FundosTv.telas[tela];
    if (prefixo == null) return _erro(400, 'Escolha a TV: mural ou boas-vindas.');
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > Galeria.tamanhoMaximo) return _erro(413, 'Imagem maior que 15 MB.');
    final bytes = await _lerBytes(req, Galeria.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Imagem maior que 15 MB.');
    final String nome;
    try {
      nome = await fundosTv.salvar(tela, bytes);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    final anterior = c.fundoTv(prefixo).imagem;
    await c.definirImagemFundo(prefixo, nome);
    if (anterior.isNotEmpty) await fundosTv.excluir(anterior);
    return _json(_fundoTv(tela));
  }

  /// DELETE /api/admin/fundo-tv?tela=… — a TV volta a usar só a cor.
  Future<Response> _removerFundoTv(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final tela = req.url.queryParameters['tela'] ?? '';
    final prefixo = FundosTv.telas[tela];
    if (prefixo == null) return _erro(400, 'Escolha a TV: mural ou boas-vindas.');
    final anterior = c.fundoTv(prefixo).imagem;
    await c.definirImagemFundo(prefixo, '');
    if (anterior.isNotEmpty) await fundosTv.excluir(anterior);
    return _json(_fundoTv(tela));
  }

  /// Arquivo projetado de cada QR (o que o Holyrics abre e o agente copia).
  static const _arquivoDoQr = {
    'oracao': arquivoQr,
    'mensagens': arquivoQrMensagens,
    'pix': arquivoQrPix,
    'visitante': arquivoQrVisitante,
    'devocional': arquivoQrDevocional,
    'agenda': arquivoQrAgenda,
  };

  /// POST /api/admin/arte-qr?qr=oracao|mensagens|pix|visitante|devocional&modo=automatico|arte — corpo: bytes da imagem
  /// (sem o QR). Troca a arte, apaga a anterior e refaz o QR projetado.
  Future<Response> _enviarArteQr(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final qr = req.url.queryParameters['qr'] ?? '';
    final modo = req.url.queryParameters['modo'] ?? '';
    if (!qrsComArte.contains(qr)) return _erro(400, 'Escolha o QR: oracao, mensagens, pix, visitante, devocional ou agenda.');
    if (modo != 'automatico' && modo != 'arte') return _erro(400, 'Modo inválido: automatico ou arte.');
    // A biblioteca envia fundo e geometria juntos. Clientes antigos continuam usando só o PNG.
    final posicao = req.url.queryParameters['posicao'];
    final tamanhoQr = req.url.queryParameters['tamanho'];
    final layout = req.url.queryParameters['layout'];
    if (posicao != null && !posicoesQr.contains(posicao)) return _erro(400, 'Posição do QR inválida.');
    if (tamanhoQr != null && !tamanhosQr.contains(tamanhoQr)) return _erro(400, 'Tamanho do QR inválido.');
    if (layout != null) {
      if (layout.length > 4000) return _erro(400, 'Layout do QR muito longo.');
      try {
        if (jsonDecode(layout) is! Map) return _erro(400, 'Layout do QR inválido.');
      } on FormatException {
        return _erro(400, 'Layout do QR inválido.');
      }
    }
    final tamanho = req.contentLength;
    if (tamanho != null && tamanho > Galeria.tamanhoMaximo) return _erro(413, 'Imagem maior que 15 MB.');
    final bytes = await _lerBytes(req, Galeria.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Imagem maior que 15 MB.');
    final String nome;
    try {
      nome = await artesQr.salvar(qr, bytes);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    final anterior = c.arteQr(qr).fundo;
    await c.definirArteQr(qr, modo: modo, fundo: nome, posicao: posicao, tamanho: tamanhoQr, layout: layout);
    if (anterior.isNotEmpty && anterior != nome) await artesQr.excluir(anterior);
    await gravarQrsProjetados(cartazes.pasta, c, artesQr);
    store.avisar('cartazes');
    return _json(_estadoArteQr(c, qr));
  }

  /// DELETE /api/admin/arte-qr?qr=… — volta ao QR padrão (fundo branco).
  Future<Response> _removerArteQr(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final qr = req.url.queryParameters['qr'] ?? '';
    if (!qrsComArte.contains(qr)) return _erro(400, 'Escolha o QR: oracao, mensagens, pix, visitante, devocional ou agenda.');
    final anterior = c.arteQr(qr).fundo;
    final foto = c.fotoArteQr(qr);
    await c.definirArteQr(qr, modo: 'padrao', fundo: '');
    await c.definirFotoArteQr(qr, '');
    if (anterior.isNotEmpty) await artesQr.excluir(anterior);
    if (foto.isNotEmpty) await artesQr.excluir(foto);
    await gravarQrsProjetados(cartazes.pasta, c, artesQr);
    store.avisar('cartazes');
    return _json(_estadoArteQr(c, qr));
  }

  Map<String, dynamic> _estadoArteQr(Configuracoes c, String qr) {
    final a = c.arteQr(qr);
    return {
      'qr': qr,
      'modo': a.modo,
      'posicao': a.posicao,
      'tamanho': a.tamanho,
      'temFundo': a.fundo.isNotEmpty,
      'temFoto': c.fotoArteQr(qr).isNotEmpty,
    };
  }

  /// POST /api/admin/arte-qr/foto?qr=… — foto de fundo do editor automático (o navegador desenha a
  /// arte por cima dela). Não muda o que está no telão até a arte ser salva.
  Future<Response> _enviarFotoArteQr(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final qr = req.url.queryParameters['qr'] ?? '';
    if (!qrsComArte.contains(qr)) return _erro(400, 'Escolha o QR: oracao, mensagens, pix, visitante, devocional ou agenda.');
    final bytes = await _lerBytes(req, Galeria.tamanhoMaximo);
    if (bytes == null) return _erro(413, 'Imagem maior que 15 MB.');
    final String nome;
    try {
      nome = await artesQr.salvar(qr, bytes, foto: true);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    final anterior = c.fotoArteQr(qr);
    await c.definirFotoArteQr(qr, nome);
    if (anterior.isNotEmpty) await artesQr.excluir(anterior);
    return _json(_estadoArteQr(c, qr));
  }

  /// DELETE /api/admin/arte-qr/foto?qr=… — o editor automático volta a usar só a cor.
  Future<Response> _removerFotoArteQr(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final qr = req.url.queryParameters['qr'] ?? '';
    if (!qrsComArte.contains(qr)) return _erro(400, 'Escolha o QR: oracao, mensagens, pix, visitante, devocional ou agenda.');
    final anterior = c.fotoArteQr(qr);
    await c.definirFotoArteQr(qr, '');
    if (anterior.isNotEmpty) await artesQr.excluir(anterior);
    return _json(_estadoArteQr(c, qr));
  }

  /// GET /api/admin/arte-qr/foto?qr=… — a foto de fundo do editor automático.
  Future<Response> _fotoArteQr(Request req) async {
    final c = cfg;
    final qr = req.url.queryParameters['qr'] ?? '';
    if (c == null || !qrsComArte.contains(qr)) return Response.notFound('Não encontrado');
    final f = artesQr.arquivo(c.fotoArteQr(qr));
    if (f == null || !await f.exists()) return Response.notFound('Sem foto.');
    return Response.ok(f.openRead(), headers: {'content-type': 'image/jpeg', 'cache-control': 'no-store'});
  }

  /// GET /api/admin/arte-qr/fundo?qr=… — a arte sem o QR, para a prévia do editor.
  Future<Response> _fundoArteQr(Request req) async {
    final c = cfg;
    final qr = req.url.queryParameters['qr'] ?? '';
    if (c == null || !qrsComArte.contains(qr)) return Response.notFound('Não encontrado');
    final f = artesQr.arquivo(c.arteQr(qr).fundo);
    if (f == null || !await f.exists()) return Response.notFound('Sem arte.');
    return Response.ok(f.openRead(), headers: {'content-type': 'image/png', 'cache-control': 'no-store'});
  }

  /// GET /api/admin/arte-qr/previa?qr=… — o PNG final, exatamente o que vai ao telão.
  Future<Response> _previaArteQr(Request req) async {
    final qr = req.url.queryParameters['qr'] ?? '';
    final nome = _arquivoDoQr[qr];
    if (nome == null) return Response.notFound('Não encontrado');
    final f = File(p.join(cartazes.pasta, nome));
    if (!await f.exists()) {
      return Response.notFound(switch (qr) {
        'pix' => 'Configure a chave PIX.',
        'visitante' => 'O cadastro pela recepção está desligado.',
        _ => 'QR indisponível.',
      });
    }
    return Response.ok(f.openRead(), headers: {'content-type': 'image/png', 'cache-control': 'no-store'});
  }

  /// GET /fundo-tv/<arquivo> — público (a TV abre sem login); o nome muda a cada envio: cache longo.
  Future<Response> _imagemFundoTv(Request _, String arquivo) async {
    final f = fundosTv.arquivo(arquivo);
    if (f == null || !await f.exists()) return Response.notFound('Não encontrado');
    return Response.ok(f.openRead(),
        headers: {'content-type': 'image/jpeg', 'cache-control': 'public, max-age=31536000, immutable'});
  }

  List<Evento> _eventosDoMural() {
    final a = agenda;
    if (a == null) return const [];
    final hoje = DateTime(_agora().year, _agora().month, _agora().day);
    return a.eventos(de: hoje, ate: hoje.add(Duration(days: (cfg?.agendaDiasMural ?? 7) + 1)));
  }

  /// Endereço público da imagem de um cartaz do Holyrics ("Diako/retiro.jpg"), se o arquivo existir.
  String? _urlCartaz(String caminho) {
    const prefixo = '${Config.subpastaHolyrics}/';
    if (!caminho.startsWith(prefixo)) return null;
    final nome = caminho.substring(prefixo.length);
    return cartazes.arquivo(nome)?.existsSync() == true ? '/cartazes/${Uri.encodeComponent(nome)}' : null;
  }

  // ---------- Página inicial pública ----------

  /// Eventos que podem aparecer no site (só com a agenda liberada no /admin).
  List<Evento> _eventosDoSite() =>
      cfg?.siteAgenda == true ? (agenda?.proximos(dias: 30) ?? const <Evento>[]) : const <Evento>[];

  /// Agenda publicada no site: página inicial ligada, agenda liberada nela e calendário configurado.
  bool get _agendaNoSite => cfg?.siteAtivo == true && cfg?.siteAgenda == true && agenda?.configurada == true;

  /// GET /agenda.ics — assinatura da agenda da igreja (último mês e próximos 12 meses), com os
  /// mesmos eventos que o site publica. O celular volta a buscar sozinho: fica sincronizada.
  Response _icsAgenda(Request _) {
    if (!_agendaNoSite) return Response.notFound('A agenda da igreja não está publicada no site.');
    final agora = _agora();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    final eventos = agenda!.eventos(de: hoje.subtract(const Duration(days: 31)), ate: hoje.add(const Duration(days: 366)));
    return Response.ok(icsDaAgenda(eventos, igreja: nomeIgreja, agora: agora), headers: {
      'content-type': 'text/calendar; charset=utf-8',
      'content-disposition': 'inline; filename="agenda.ics"',
      'cache-control': 'no-cache',
    });
  }

  /// GET /api/public/inicio — só dados públicos: recados marcados "no site", agenda (se liberada),
  /// cultos, endereço, PIX e redes. Nada de pedidos de oração, mensagens ou aniversariantes.
  Response _inicio(Request _) {
    final c = cfg;
    if (c == null || !c.siteAtivo) return _erro(404, 'Página inicial desligada.');
    final agora = _agora();
    final noSite = store
        .listar('recados')
        .map(Recado.fromJson)
        .where((r) => (r.site || r.urgente) && !r.expirado(agora))
        .toList()
      // Mesma ordem do tablet: fixos primeiro, depois a ordem da lista.
      ..sort((a, b) => a.fixo != b.fixo ? (a.fixo ? -1 : 1) : a.ordem.compareTo(b.ordem));
    Map<String, dynamic> aviso(Recado r) => {
          'titulo': r.titulo,
          'texto': r.texto,
          if (r.validoAte != null) 'validoAte': r.validoAte!.toIso8601String(),
          if (r.ehImagem && _urlCartaz(r.imagemHolyrics!) != null) 'imagem': _urlCartaz(r.imagemHolyrics!),
        };
    final eventos = _eventosDoSite();
    final pix = c.pixNoSite;
    return _json({
      'igreja': nomeIgreja,
      'urgentes': [for (final r in noSite.where((r) => r.urgente)) aviso(r)],
      'avisos': [for (final r in noSite.where((r) => !r.urgente)) aviso(r)],
      'agenda': c.siteAgenda && agenda?.configurada == true,
      'eventos': [
        for (final e in eventos.take(8))
          {
            'id': e.id,
            'titulo': e.titulo,
            'inicio': e.inicio.toIso8601String(),
            'fim': e.fim.toIso8601String(),
            'diaInteiro': e.diaInteiro,
            'horario': horario(e),
            'local': e.local,
            'ics': '/api/public/eventos/${Uri.encodeComponent(e.id)}.ics',
            'google': linkGoogleAgenda(e, igreja: nomeIgreja),
          },
      ],
      // Assinar a agenda inteira no celular (fica sincronizada); só com a agenda do site ligada.
      if (_agendaNoSite) 'assinatura': enderecosAssinatura(_urlBase),
      'galeria': [
        if (c.siteGaleria)
          for (final f in _fotos().where((f) => f['ativo'] != false))
            {
              'url': '/galeria/${f['arquivo']}',
              'legenda': f['legenda'] ?? '',
              'link': f['link'] ?? '',
              'largura': f['largura'],
              'altura': f['altura'],
            },
      ],
      'momentos': _momentosPublicos(),
      'cultos': lerCultos(c.siteCultos),
      // Devocional da semana: o mais recente publicado (some se não houver nenhum).
      if (devocionais.destaque() case final d?) 'devocional': d,
      'endereco': c.siteEndereco,
      if (c.siteEndereco.isNotEmpty) 'mapa': linkMapa(c.siteEndereco),
      if (pix)
        'pix': {
          'chave': c.sitePixChave,
          'chaveFormatada': formatarChavePix(c.sitePixChave),
          'nome': c.sitePixNome,
          'qr': '/pix.png',
          // Código "Pix copia e cola": funciona em qualquer banco (Pix › Pix copia e cola).
          'copiaECola': payloadPix(chave: c.sitePixChave, nome: c.sitePixNome, cidade: c.sitePixCidade),
        },
      'redes': {
        if (c.siteInstagram.isNotEmpty) 'instagram': c.siteInstagram,
        if (c.siteYoutube.isNotEmpty) 'youtube': c.siteYoutube,
        if (c.siteWhatsapp.isNotEmpty) 'whatsapp': linkWhatsapp(c.siteWhatsapp),
      },
    });
  }

  /// GET /api/public/eventos/<id>.ics — convite para a pessoa salvar o evento no próprio calendário.
  Response _icsEvento(Request _, String arquivo) {
    final id = Uri.decodeComponent(arquivo).replaceFirst(RegExp(r'\.ics$'), '');
    final e = _eventosDoSite().where((e) => e.id == id).firstOrNull;
    if (e == null) return Response.notFound('Evento não encontrado.');
    final nome = e.titulo.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    return Response.ok(icsDoEvento(e, igreja: nomeIgreja, agora: _agora()), headers: {
      'content-type': 'text/calendar; charset=utf-8',
      // inline: o iPhone abre direto em "Adicionar ao Calendário" (com attachment, vai para Arquivos).
      'content-disposition': 'inline; filename="${nome.isEmpty ? 'evento' : nome}.ics"',
      'cache-control': 'no-cache',
    });
  }

  /// GET /pix.png — QR do PIX (copia e cola) para a página inicial.
  Response _pngPix(Request _) {
    final c = cfg;
    if (c == null || !c.siteAtivo || !c.pixNoSite) {
      return Response.notFound('PIX não configurado.');
    }
    final payload = payloadPix(chave: c.sitePixChave, nome: c.sitePixNome, cidade: c.sitePixCidade);
    return Response.ok(gerarPngQrQuadrado(payload), headers: {'content-type': 'image/png', 'cache-control': 'no-cache'});
  }

  /// Textos públicos do site (formulário de pedidos).
  Response _site(Request _) => _json({
        'nomeIgreja': nomeIgreja,
        'pedidoTitulo': cfg?.pedidoTitulo ?? 'Pedido de oração',
        'pedidoIntro': cfg?.pedidoIntro ?? '',
        'pedidoObrigado': cfg?.pedidoObrigado ?? 'Estaremos orando por você.',
      });

  // ---------- Backup e restauração ----------

  Future<Response> _backupAgora(Request _) async {
    final f = await backup.executar(sufixo: '');
    return _json({'arquivo': f.path, 'nome': p.basename(f.path)});
  }

  /// PUT /api/backup/senha {senha}: liga (ou troca) a cópia cifrada no PC da igreja.
  Future<Response> _definirSenhaBackup(Request req) async {
    final senha = (await _corpo(req))['senha'];
    if (senha is! String) return _erro(400, 'Informe a senha do backup.');
    try {
      await senhaBackup.definir(senha);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    agente?.pedirCopiaBackup();
    return _json({'definidaEm': senhaBackup.definidaEm?.toIso8601String()});
  }

  /// DELETE /api/backup/senha: desliga a cópia no PC (as cópias já feitas ficam lá, cifradas).
  Future<Response> _removerSenhaBackup(Request _) async {
    await senhaBackup.remover();
    return _json({'ok': true});
  }

  Future<Response> _listarBackups(Request _) async {
    final lista = await backup.listar();
    final situacao = await _situacaoBackup();
    return _json({
      'pasta': backup.pastaDestino,
      'horario': backup.horario,
      'ultimo': (await backup.ultimo())?.toIso8601String(),
      'modoAgente': agente != null,
      'alertas': situacao.alertas,
      'copiaPc': situacao.copiaPc,
      'senhaDefinidaEm': senhaBackup.definida ? senhaBackup.definidaEm?.toIso8601String() ?? '' : null,
      'backups': [
        for (final b in lista) {'nome': b.nome, 'tamanho': b.tamanho, 'criado': b.criado.toIso8601String()},
      ],
    });
  }

  /// Gera um backup na hora e devolve o .zip para download (sem gravar no servidor).
  Future<Response> _baixarBackupAgora(Request _) async {
    final agora = _agora();
    final bytes = await backup.gerarZip(agora: agora);
    final nome = 'diako-backup-${agora.toIso8601String().substring(0, 19).replaceAll(':', '')}.zip';
    return _zip(bytes, nome);
  }

  Response _baixarBackup(Request _, String nome) {
    final f = backup.arquivo(Uri.decodeComponent(nome));
    if (f == null) return _erro(404, 'Backup não encontrado.');
    return _zip(f.readAsBytesSync(), p.basename(f.path));
  }

  Future<Response> _excluirBackup(Request _, String nome) async {
    if (!await backup.excluir(Uri.decodeComponent(nome))) return _erro(404, 'Backup não encontrado.');
    return _json({'ok': true});
  }

  /// Restaura um backup da lista do servidor. Corpo: {"configuracoes": true|false}
  Future<Response> _restaurarDaLista(Request req, String nome) async {
    final f = backup.arquivo(Uri.decodeComponent(nome));
    if (f == null) return _erro(404, 'Backup não encontrado.');
    final corpo = await _corpo(req);
    return _restaurar(await f.readAsBytes(), configuracoes: corpo['configuracoes'] == true);
  }

  /// Restaura um .zip enviado. Corpo: bytes; ?configuracoes=1 para restaurar também as configurações.
  Future<Response> _restaurarDeArquivo(Request req) async {
    var bytes = await _lerBytes(req, Restauracao.tamanhoMaximo + 64);
    if (bytes == null) return _erro(413, 'Arquivo grande demais.');
    // Cópia do PC da igreja (.cifrado): a senha vem no cabeçalho, nunca na URL.
    if (pareceBackupCifrado(bytes)) {
      final senha = req.headers['x-senha-backup'] ?? '';
      if (senha.isEmpty) return _erro(400, 'Este backup é cifrado: digite a senha do backup.');
      try {
        bytes = await decifrarBackupEmSegundoPlano(bytes, senha);
      } on FormatException catch (e) {
        return _erro(400, e.message);
      }
    }
    return _restaurar(bytes, configuracoes: req.url.queryParameters['configuracoes'] == '1');
  }

  Future<Response> _restaurar(List<int> bytes, {required bool configuracoes}) async {
    final r = restauracao;
    if (r == null) return _erro(501, 'Restauração indisponível.');
    try {
      final resumo = await r.restaurar(bytes, configuracoes: configuracoes);
      return _json(resumo.toJson());
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
  }

  static Response _zip(List<int> bytes, String nome) => Response.ok(bytes, headers: {
        'content-type': 'application/zip',
        'content-disposition': 'attachment; filename="$nome"',
        'cache-control': 'no-store',
      });

  // ---------- Administração ----------

  Future<Response> _adminConfiguracoes(Request _) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    return _json({
      ...c.publicas(),
      'modo': agente != null ? 'agente' : 'local',
      'chaveAgente': agente != null ? c.chaveAgente : null,
      'urlDetectada': c.urlDetectada,
      'pastaBackup': backup.pastaDestino,
      'sessoes': auth.quantidade,
      'senhaMinima': senhaMinima,
      'agenda': agenda?.estado(),
      'termoLgpdEmVigor': c.termoLgpdTexto,
    });
  }

  /// Corpo: os campos a alterar (ver Configuracoes.atualizar).
  Future<Response> _adminSalvar(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final corpo = await _corpo(req);
    final urlAntes = c.urlOracao;
    final agendaAntes = '${c.agendaUrl}|${c.agendaCalendarioId}';
    try {
      await c.atualizar(corpo, autor: Auth.contaDa(req)?.nome);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    if (corpo.containsKey('cultosEscalas')) {
      await sincronizarParticipacaoCultos();
    }
    // Agenda trocada ou removida: busca na hora (e descarta a cópia antiga).
    if ('${c.agendaUrl}|${c.agendaCalendarioId}' != agendaAntes) await agenda?.atualizarAgora();
    // Holyrics direto: aplica a nova conexão sem reiniciar.
    final h = holyrics;
    if (h is HolyricsDireto) h.atualizar(host: c.holyricsHost, porta: c.holyricsPorta, token: c.holyricsToken);
    // Endereço público, arte dos QR ou o cadastro de visitante mudou: refaz todos. Senão só o PIX, que pode ter mudado
    // (ou sumido). O agente copia para o PC da igreja.
    if (c.urlOracao != urlAntes || corpo.keys.any((k) => k.startsWith('arteQr') || k == 'visitanteQrAtivo')) {
      await gravarQrsProjetados(cartazes.pasta, c, artesQr);
    } else {
      await gravarQrPix(cartazes.pasta,
          chave: c.sitePixChave, nome: c.sitePixNome, cidade: c.sitePixCidade, arte: await artesQr.carregar(c, 'pix'));
    }
    store.avisar('cartazes');
    // Os apps relêem /api/eu (regra do texto dos motivos no telão).
    store.avisar('configuracoes');
    return _adminConfiguracoes(req);
  }

  /// Corpo: {"tipo": "mural" | "mural-desativar" | "agente"}
  Future<Response> _adminNovaChave(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final tipo = (await _corpo(req))['tipo'];
    switch (tipo) {
      case 'mural':
        return _json({'chaveMural': await c.novaChaveMural()});
      case 'mural-desativar':
        await c.novaChaveMural(desativar: true);
        return _json({'chaveMural': null});
      case 'agente':
        if (agente == null) return _erro(400, 'O servidor não está no modo agente.');
        final nova = await c.novaChaveAgente();
        agente!.desconectar(); // o agente antigo perde o acesso na hora
        return _json({'chaveAgente': nova});
    }
    return _erro(400, 'Tipo de chave inválido.');
  }

  /// Corpo: {"atual": "...", "nova": "...", "encerrarSessoes": true}
  Future<Response> _adminSenha(Request req) async {
    final c = cfg;
    if (c == null) return _erro(501, 'Configurações indisponíveis.');
    final corpo = await _corpo(req);
    if (!auth.conferir(corpo['atual'] as String? ?? '')) return _erro(403, 'Senha atual incorreta.');
    try {
      await c.trocarSenha(corpo['nova'] as String? ?? '', minimo: senhaMinima);
    } on FormatException catch (e) {
      return _erro(400, e.message);
    }
    final saiu = corpo['encerrarSessoes'] == false ? 0 : await auth.encerrarOutras(Auth.tokenDe(req));
    return _json({'ok': true, 'sessoesEncerradas': saiu});
  }

  Future<Response> _adminEncerrarSessoes(Request req) async {
    final saiu = await auth.encerrarOutras(Auth.tokenDe(req));
    return _json({'sessoesEncerradas': saiu});
  }

  Future<Response> _adminTestarHolyrics(Request _) async {
    final r = await holyrics.chamar('GetCPInfo', '{}');
    return Response.ok(r.corpo, headers: jsonHeaders);
  }

  Future<Response> _adminTestarEmail(Request _) async {
    if (cfg?.smtpConfigurado != true) return _erro(400, 'Configure o SMTP primeiro.');
    try {
      await enviarEmailTeste(cfg!).timeout(const Duration(seconds: 10));
      return _json({'ok': true});
    } catch (e) {
      stderr.writeln('Falha no teste de SMTP: ${e.runtimeType}');
      return _erro(502, 'Não foi possível enviar. Confira os dados do SMTP e a conexão do servidor.');
    }
  }

  /// O tablet se identifica com ?cliente=tablet: a equipe vê se ele está conectado. O ping derruba
  /// a conexão de um tablet que saiu da rede sem avisar.
  FutureOr<Response> _ws(Request req) {
    final tablet = req.url.queryParameters['cliente'] == 'tablet' &&
        (Auth.contaDa(req)?.perfil.pode(Permissao.falarComPastor) ?? false);
    return webSocketHandler((WebSocketChannel canal, String? _) => _conectarWs(canal, tablet: tablet),
        pingInterval: const Duration(seconds: 25))(req);
  }

  void _conectarWs(WebSocketChannel canal, {bool tablet = false}) {
    final sub = store.mudancas.listen((tipo) {
      canal.sink.add(jsonEncode({'tipo': tipo, 'versoes': store.versoes}));
    });
    if (tablet) conversaPastor.tabletEntrou();
    var aberto = true;
    void fechar() {
      if (!aberto) return;
      aberto = false;
      sub.cancel();
      if (tablet) conversaPastor.tabletSaiu();
    }

    canal.stream.listen((_) {}, onDone: fechar, onError: (_) => fechar());
  }

  // ---------- Agente do PC da igreja ----------

  /// Chave no cabeçalho X-Chave-Agente (não vai para logs de proxy). Na URL (?chave=) só nas rotas
  /// antigas, para agentes de versões anteriores; as de backup exigem o cabeçalho.
  bool _chaveAgenteOk(Request req, {bool aceitaUrl = true}) {
    final enviada = req.headers['x-chave-agente'] ?? (aceitaUrl ? req.url.queryParameters['chave'] : null) ?? '';
    return agente != null && chaveAgente.isNotEmpty && iguaisSeguro(enviada, chaveAgente);
  }

  static Response get _agenteNegado => _erro(401, 'Chave do agente inválida.');

  FutureOr<Response> _agenteWs(Request req) {
    if (!_chaveAgenteOk(req)) return _agenteNegado;
    return webSocketHandler((WebSocketChannel canal, String? _) => agente!.conectar(canal),
        pingInterval: const Duration(seconds: 25))(req);
  }

  /// Cartazes e QR que o agente deve manter na pasta de imagens do Holyrics.
  Future<Response> _agenteListarCartazes(Request req) async {
    if (!_chaveAgenteOk(req)) return _agenteNegado;
    final dir = Directory(cartazes.pasta);
    final lista = <Map<String, dynamic>>[];
    if (await dir.exists()) {
      await for (final e in dir.list()) {
        if (e is! File || !Cartazes.extensoes.contains(p.extension(e.path).toLowerCase())) continue;
        final s = await e.stat();
        lista.add({'nome': p.basename(e.path), 'tamanho': s.size, 'modificado': s.modified.toUtc().toIso8601String()});
      }
    }
    return _json(lista);
  }

  Future<Response> _agenteListarImagensPalavra(Request req) async {
    if (!_chaveAgenteOk(req)) return _agenteNegado;
    return _json([
      for (final f in await imagensPalavra.listar())
        {'nome': f.nome, 'tamanho': f.tamanho, 'modificado': f.modificado.toUtc().toIso8601String()},
    ]);
  }

  Future<Response> _agenteBaixarImagemPalavra(Request req, String nome) async {
    if (!_chaveAgenteOk(req)) return _agenteNegado;
    return _arquivo(imagensPalavra.arquivo(Uri.decodeComponent(nome)));
  }

  Future<Response> _agenteBaixarCartaz(Request req, String nome) async {
    if (!_chaveAgenteOk(req)) return _agenteNegado;
    nome = Uri.decodeComponent(nome);
    // O QR não é um "cartaz" para o painel, mas o agente precisa dele.
    final f = ehArquivoDeQr(nome) ? File(p.join(cartazes.pasta, nome)) : cartazes.arquivo(nome);
    return _arquivo(f);
  }

  static Response get _copiaDesligada => _erro(409,
      'Cópia no PC da igreja desligada: defina a senha do backup em /admin › Backup e restauração.');

  /// Backups gravados no servidor, mais novos primeiro: o agente guarda uma cópia cifrada no PC da igreja.
  Future<Response> _agenteListarBackups(Request req) async {
    if (!_chaveAgenteOk(req, aceitaUrl: false)) return _agenteNegado;
    if (!senhaBackup.definida) return _copiaDesligada;
    return _json([for (final b in await backup.listar()) {'nome': b.nome, 'tamanho': b.tamanho}]);
  }

  /// O backup [nome] cifrado com a senha do backup: o zip aberto nunca sai do servidor por aqui.
  Future<Response> _agenteBaixarBackup(Request req, String nome) async {
    if (!_chaveAgenteOk(req, aceitaUrl: false)) return _agenteNegado;
    if (!senhaBackup.definida) return _copiaDesligada;
    final f = backup.arquivo(Uri.decodeComponent(nome));
    if (f == null) return Response.notFound('Não encontrado');
    final Uint8List cifrado;
    try {
      cifrado = await senhaBackup.cifrarEmSegundoPlano(await f.readAsBytes());
    } on StateError {
      return _copiaDesligada; // a senha foi removida enquanto o arquivo era lido
    }
    return Response.ok(cifrado, headers: {'content-type': 'application/octet-stream', 'cache-control': 'no-store'});
  }

  /// Avisos do backup (falha, atraso, cópia no PC da igreja) para o painel e o /admin.
  Future<({List<String> alertas, String? copiaPc})> _situacaoBackup() async {
    final e = await backup.estado();
    return (
      alertas: alertasBackup(
          ultimo: e.ultimo,
          falha: e.falha,
          copiaPc: e.copiaPcEm,
          modoAgente: agente != null,
          copiaPcLigada: senhaBackup.definida,
          agora: _agora()),
      copiaPc: e.copiaPcEm?.toIso8601String(),
    );
  }

  // ---------- Utilitários ----------

  Future<Response> _excluir(String colecao, String id) async {
    if (!await store.excluir(colecao, id)) return _erro(404, 'Não encontrado.');
    return _json({'ok': true});
  }

  /// Página HTML com a prévia do link (WhatsApp etc.): [previa] troca a genérica da página.
  Response _pagina(String nome, {String? previa, String? titulo}) {
    final f = File(p.join(pastaWeb, nome));
    if (!f.existsSync()) return Response.notFound('Não encontrado');
    final html = f.readAsStringSync();
    final etiquetas = previa ?? _previaGenerica(nome, html);
    return Response.ok(etiquetas == null ? html : comPrevia(html, etiquetas, titulo: titulo),
        headers: {'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-cache'});
  }

  /// Origem absoluta do site para a prévia, ou null quando não se sabe (o WhatsApp exige absoluta).
  String? get _origemPrevia {
    final base = _urlBase;
    return base.startsWith('http') ? base.replaceFirst(RegExp(r'/+$'), '') : null;
  }

  String? _previaGenerica(String nome, String html) {
    final origem = _origemPrevia;
    if (origem == null) return null;
    final (titulo, descricao) = previasPaginas[nome] ?? (tituloDaPagina(html), nomeIgreja);
    return _etiquetasPadrao(origem, titulo: titulo.isEmpty ? nomeIgreja : titulo, descricao: descricao);
  }

  /// Etiquetas com a imagem padrão (/previa.jpg).
  String _etiquetasPadrao(String origem, {required String titulo, required String descricao, String? url}) =>
      etiquetasPrevia(
          titulo: titulo,
          descricao: descricao,
          url: url,
          site: nomeIgreja,
          imagem: '$origem/previa.jpg',
          largura: larguraPrevia,
          altura: alturaPrevia);

  /// GET /devocional?id=<id> — com a prévia do devocional publicado (título, referência e foto).
  Response _paginaDevocional(Request req) {
    final id = req.url.queryParameters['id'];
    final d = id == null ? null : devocionais.publicadoOuNulo(id);
    final origem = _origemPrevia;
    if (id == null || d == null || origem == null) return _pagina('devocional.html');
    final temFoto = devocionais.arquivoFoto(d) != null;
    final autor = '${d['autorNome'] ?? ''}'.trim();
    final descricao = [
      if ('${d['referencia'] ?? ''}'.trim().isNotEmpty) '${d['referencia']}'.trim(),
      autor.isEmpty ? 'Devocional' : 'Devocional por $autor',
      nomeIgreja,
    ].join(' · ');
    return _pagina('devocional.html',
        previa: etiquetasPrevia(
          titulo: '${d['titulo']}',
          descricao: descricao,
          url: '$origem/devocional?id=${Uri.encodeQueryComponent(id)}',
          site: nomeIgreja,
          imagem: temFoto ? '$origem/devocional/${Uri.encodeComponent(id)}/previa.jpg' : '$origem/previa.jpg',
          largura: larguraPrevia,
          altura: alturaPrevia,
        ));
  }

  /// GET /inscricao/<codigo> — com a prévia do encontro (nome, data e local) se o link está aberto.
  Response _paginaInscricao(Request req, String codigo) {
    final origem = _origemPrevia;
    Map<String, dynamic>? info;
    try {
      info = inscricoesLink.info(codigo);
    } catch (_) {}
    if (origem == null || info == null || info['aberto'] != true) return _pagina('inscricao.html');
    final inicio = DateTime.tryParse('${info['inicio'] ?? ''}');
    String dois(int n) => n.toString().padLeft(2, '0');
    final quando = inicio == null
        ? null
        : '${dois(inicio.day)}/${dois(inicio.month)} às ${inicio.hour}h${inicio.minute == 0 ? '' : dois(inicio.minute)}';
    final descricao = [
      'Inscrições abertas',
      if (quando != null) quando,
      if ('${info['local'] ?? ''}'.trim().isNotEmpty) '${info['local']}'.trim(),
    ].join(' · ');
    return _pagina('inscricao.html',
        previa: _etiquetasPadrao(origem,
            titulo: '${info['titulo'] ?? 'Inscrição'}',
            descricao: descricao,
            url: '$origem/inscricao/${Uri.encodeComponent(codigo)}'));
  }

  /// Prévia 1200×630 guardada em memória pela [chave] (o nome do arquivo muda quando a foto muda).
  Future<Response> _previaDe(String chave, Future<Uint8List> Function() gerar) async {
    var bytes = _previas[chave];
    if (bytes == null) {
      try {
        bytes = await gerar();
      } on FormatException {
        return Response.notFound('Não encontrado');
      }
      if (_previas.length >= 30) _previas.remove(_previas.keys.first);
      _previas[chave] = bytes;
    }
    return Response.ok(bytes, headers: {'content-type': 'image/jpeg', 'cache-control': 'public, max-age=3600'});
  }

  /// GET /devocional/<id>/previa.jpg — foto do devocional publicado recortada para a prévia.
  Future<Response> _imagemPreviaDevocional(Request req, String id) async {
    final d = devocionais.publicadoOuNulo(id);
    final f = d == null ? null : devocionais.arquivoFoto(d);
    if (f == null || !await f.exists()) return Response.notFound('Não encontrado');
    final bytes = await f.readAsBytes();
    return _previaDe('dev:${d!['foto']}', () => Isolate.run(() => imagemPrevia(bytes)));
  }

  /// GET /previa.jpg — imagem padrão: a primeira foto do carrossel; sem carrossel, o logo.
  Future<Response> _imagemPreviaPadrao(Request req) async {
    for (final foto in _fotos()) {
      final f = galeria.arquivo('${foto['arquivo']}');
      if (f == null || !await f.exists()) continue;
      final bytes = await f.readAsBytes();
      final r = await _previaDe('gal:${foto['arquivo']}', () => Isolate.run(() => imagemPrevia(bytes)));
      if (r.statusCode == 200) return r;
    }
    final logo = File(p.join(pastaWeb, 'logo-claro.png'));
    if (!await logo.exists()) return Response.notFound('Não encontrado');
    final png = await logo.readAsBytes();
    return _previaDe('logo', () => Isolate.run(() => imagemPreviaLogo(png)));
  }

  static Response _arquivo(File? f, {String? tipo}) {
    if (f == null || !f.existsSync()) return Response.notFound('Não encontrado');
    final ext = p.extension(f.path).toLowerCase();
    final contentType = tipo ??
        switch (ext) {
          '.png' => 'image/png',
          '.jpg' || '.jpeg' => 'image/jpeg',
          _ => 'application/octet-stream',
        };
    return Response.ok(f.openRead(), headers: {'content-type': contentType, 'cache-control': 'no-cache'});
  }

  static Future<Map<String, dynamic>> _corpo(Request req) async {
    final texto = await req.readAsString();
    if (texto.trim().isEmpty) return {};
    final j = jsonDecode(texto);
    if (j is! Map) throw const FormatException('JSON inválido');
    return Map<String, dynamic>.from(j);
  }

  static Future<Uint8List?> _lerBytes(Request req, int maximo) async {
    final b = BytesBuilder(copy: false);
    await for (final parte in req.read()) {
      b.add(parte);
      if (b.length > maximo) return null;
    }
    return b.takeBytes();
  }

  static Response _json(Object? dados, {int status = 200}) =>
      Response(status, body: jsonEncode(dados), headers: jsonHeaders);

  static Response _erro(int status, String mensagem) => _json({'erro': mensagem}, status: status);

  static Middleware get _tratarErros => (inner) => (req) async {
        try {
          return await inner(req);
        } on FormatException {
          return _erro(400, 'Dados inválidos.');
        } on TypeError {
          return _erro(400, 'Dados inválidos.');
        } on FileSystemException catch (e) {
          // Não confirma o que não foi gravado. O caminho fica só no log do servidor.
          stderr.writeln('Falha ao gravar (${req.method} /${req.url.path}): ${e.message} ${e.path ?? ''} ${e.osError ?? ''}');
          return _erro(503, 'Não foi possível gravar os dados no servidor. Tente de novo; se continuar, avise o responsável.');
        }
      };
}
