import 'dart:async';

import 'package:flutter/material.dart';

import 'configuracao_page.dart';
import 'consulta.dart';
import 'estoque_service.dart';
import 'produto_page.dart';
import 'resultados_page.dart';
import 'scanner_page.dart';
import 'sugestoes_busca.dart';
import 'tema.dart';
import 'turso_service.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _codigoCtrl = TextEditingController();
  final _foco       = FocusNode();

  // Autocompletar: a consulta sai 250 ms depois da última letra, e cada uma
  // leva um número — resposta de uma letra antiga que chegue atrasada é
  // descartada em vez de sobrescrever a lista da letra atual.
  static const _esperaSugestao = Duration(milliseconds: 250);
  Timer? _timerSugestao;
  int _seqSugestao = 0;
  String _textoSugerido = '';
  List<ProdutoEncontrado> _sugestoes = const [];
  bool _buscandoSugestoes = false;

  bool    _configurado = false;
  bool    _carregando  = true;
  bool    _consultando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _verificarConfiguracao();
    unawaited(TursoService().iniciarAutomatico());
    _codigoCtrl.addListener(_aoDigitar);
    _foco.addListener(_aoMudarFoco);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    TursoService().pararAutomatico();
    _timerSugestao?.cancel();
    _codigoCtrl.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _aoMudarFoco() {
    if (mounted) setState(() {});
  }

  /// O controller avisa também quando só o cursor anda; a busca só sai quando
  /// o TEXTO muda.
  void _aoDigitar() {
    final texto = _codigoCtrl.text;
    if (texto == _textoSugerido) return;
    _textoSugerido = texto;
    _timerSugestao?.cancel();

    if (chaveBusca(texto).replaceAll(' ', '').length < minLetrasBusca) {
      _seqSugestao++;
      setState(() {
        _sugestoes = const [];
        _buscandoSugestoes = false;
      });
      return;
    }
    _timerSugestao = Timer(_esperaSugestao, () => _buscarSugestoes(texto));
    // Redesenha já: o modo "digitando" (câmera some, campo sobe) depende do
    // texto, não só das sugestões.
    setState(() {});
  }

  Future<void> _buscarSugestoes(String texto) async {
    final minha = ++_seqSugestao;
    setState(() => _buscandoSugestoes = true);

    var lista = const <ProdutoEncontrado>[];
    try {
      lista = await EstoqueService().sugerir(texto);
    } on ConsultaException {
      // Sugestão é ajuda: sem banco, a busca do botão mostra o erro.
    }

    if (!mounted || minha != _seqSugestao) return;
    setState(() {
      _sugestoes = lista;
      _buscandoSugestoes = false;
    });
  }

  void _limparSugestoes() {
    _timerSugestao?.cancel();
    _seqSugestao++;
    _sugestoes = const [];
    _buscandoSugestoes = false;
  }

  Future<void> _escolherSugestao(ProdutoEncontrado produto) async {
    setState(_limparSugestoes);
    _foco.unfocus();
    await _consultar(produto.codigo);
  }

  /// O relógio da atualização automática só corre com o app na tela: em
  /// segundo plano ele gastaria bateria e dados do celular do galpão sem
  /// ninguém para ver o resultado. Na volta ao primeiro plano, uma atualização
  /// na hora — é quando o estoque tem mais chance de ter mudado desde a última.
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    final servico = TursoService();
    if (estado == AppLifecycleState.resumed) {
      unawaited(servico.iniciarAutomatico());
      unawaited(servico.sincronizarSeVelho());
    } else if (estado == AppLifecycleState.paused) {
      servico.pararAutomatico();
    }
  }

  Future<void> _verificarConfiguracao() async {
    final ok = await TursoService().credenciaisConfiguradas();
    if (!mounted) return;
    setState(() {
      _configurado = ok;
      _carregando  = false;
    });
  }

  Future<void> _abrirConfiguracao() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ConfiguracaoPage()),
    );
    _verificarConfiguracao();
  }

  /// Atualizar direto da tela principal: trazer o estoque do dia é a operação
  /// do dia a dia (o estoque muda o tempo todo), não uma configuração — não
  /// faz sentido obrigar a entrar em ⚙️ para isso.
  ///
  /// A atualização roda em segundo plano: enquanto o espelho novo é montado
  /// numa tabela à parte, escanear e consultar continuam respondendo na hora,
  /// com os dados anteriores.
  Future<void> _sincronizar() async {
    final servico = TursoService();
    if (servico.sincronizando.value) return;

    final resumo = await servico.sincronizar();
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(resumo.mensagem),
      backgroundColor:
          resumo.ok ? const Color(0xFF2E6B46) : const Color(0xFF8B1A1A),
      duration: Duration(seconds: resumo.ok ? 2 : 6),
    ));
  }

  /// O toque abre o menu de acessibilidade/tooltip com a data da última
  /// atualização — a informação que decide se vale atualizar de novo.
  String _tooltipSync(bool sincronizando) {
    if (sincronizando) return 'Atualizando...';
    final quando = TursoService().ultimaSincronizacao;
    if (quando == null) return 'Atualizar (nunca atualizado)';
    String dois(int n) => n.toString().padLeft(2, '0');
    return 'Atualizar — última: ${dois(quando.day)}/${dois(quando.month)} '
        '${dois(quando.hour)}:${dois(quando.minute)}';
  }

  Future<void> _abrirScanner() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ScannerPage()),
    );
  }

  /// Consulta o que foi digitado: código **ou nome do produto**.
  ///
  /// Parecendo código ('254185', 'US254185'), tenta primeiro a consulta por
  /// código — é o caminho de sempre, o mesmo da câmera. Se o código não
  /// existir, ou se o texto for um nome ('boral 20l'), cai na busca por
  /// nome: um único resultado abre direto a tela do produto, vários abrem a
  /// lista para escolher.
  Future<void> _consultar(String leitura) async {
    if (_consultando) return;
    final termo = leitura.trim();
    setState(() {
      _limparSugestoes();
      _consultando = true;
      _erro        = null;
    });

    ResultadoConsulta? resultado;
    var achados = const <ProdutoEncontrado>[];
    String? erro;
    try {
      if (termo.isEmpty) {
        erro = 'Digite um código ou o nome do produto.';
      } else {
        final servico   = EstoqueService();
        final ehCodigo  = pareceCodigo(termo);

        if (ehCodigo) {
          resultado = await servico.consultarPorCodigo(termo);
        }

        if (resultado == null) {
          achados = await servico.buscarPorNome(termo);
          if (achados.length == 1) {
            resultado = await servico.consultarPorCodigo(achados.first.codigo);
          }
        }

        if (resultado == null && achados.isEmpty) {
          if (ehCodigo) {
            erro = 'Código ${extrairCodigo(termo)} não encontrado no estoque.';
          } else if (palavrasBusca(termo).join().length < minLetrasBusca) {
            erro = 'Digite ao menos $minLetrasBusca letras do nome do produto.';
          } else {
            erro = 'Nenhum produto com "$termo" no estoque.';
          }
        } else if (resultado == null && achados.length == 1) {
          erro = 'Produto ${achados.first.codigo} não encontrado no estoque.';
        }
      }
    } on ConsultaException catch (e) {
      erro = e.mensagem;
    }

    if (!mounted) return;
    setState(() {
      _consultando = false;
      _erro        = erro;
    });

    final res = resultado;
    if (res != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ProdutoPage(resultado: res)),
      );
      return;
    }
    if (achados.length > 1) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ResultadosPage(termo: termo, achados: achados),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TemaCamda.fundo,
      appBar: AppBar(
        title: const Text('Scanner CAMDA'),
        actions: [
          // O estado de "atualizando" mora no serviço, não nesta tela: a
          // atualização segue em segundo plano quando se entra na tela do
          // produto, e o ícone continua certo ao voltar.
          if (_configurado)
            ValueListenableBuilder<bool>(
              valueListenable: TursoService().sincronizando,
              builder: (context, sincronizando, _) => IconButton(
                icon: sincronizando
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: TemaCamda.verde,
                        ),
                      )
                    : const Icon(Icons.sync, size: 20),
                tooltip: _tooltipSync(sincronizando),
                onPressed: sincronizando ? null : _sincronizar,
              ),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Configuração do Banco',
            onPressed: _abrirConfiguracao,
          ),
        ],
      ),
      body: _carregando
          ? const Center(
              child: CircularProgressIndicator(color: TemaCamda.laranja),
            )
          : _configurado
              ? _Busca(
                  codigoCtrl: _codigoCtrl,
                  foco: _foco,
                  sugestoes: _sugestoes,
                  buscandoSugestoes: _buscandoSugestoes,
                  onEscolherSugestao: _escolherSugestao,
                  consultando: _consultando,
                  erro: _erro,
                  onConsultar: _consultar,
                  onEscanear: _abrirScanner,
                )
              : _SemConfiguracao(onConfigurar: _abrirConfiguracao),
    );
  }
}

/// Busca: câmera em destaque + digitação manual sempre acessível — o
/// fallback quando o QR estiver sujo ou rasgado, e a forma de testar o app
/// inteiro sem câmera.
class _Busca extends StatelessWidget {
  const _Busca({
    required this.codigoCtrl,
    required this.foco,
    required this.sugestoes,
    required this.buscandoSugestoes,
    required this.onEscolherSugestao,
    required this.consultando,
    required this.erro,
    required this.onConsultar,
    required this.onEscanear,
  });

  final TextEditingController codigoCtrl;
  final FocusNode foco;
  final List<ProdutoEncontrado> sugestoes;
  final bool buscandoSugestoes;
  final ValueChanged<ProdutoEncontrado> onEscolherSugestao;
  final bool consultando;
  final String? erro;
  final void Function(String) onConsultar;
  final VoidCallback onEscanear;

  @override
  Widget build(BuildContext context) {
    // Digitando: o campo sobe para o topo e a câmera sai de cena, para as
    // sugestões caberem acima do teclado.
    final digitando = foco.hasFocus && codigoCtrl.text.trim().isNotEmpty;
    return Align(
      alignment: digitando ? Alignment.topCenter : Alignment.center,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!digitando) ...[
              // Caminho principal: apontar a câmera para a etiqueta.
              ElevatedButton.icon(
                onPressed: consultando ? null : onEscanear,
                icon: const Icon(Icons.qr_code_scanner, size: 22),
                label: Text(
                  'Escanear com a câmera',
                  style: TemaCamda.textoStyle(
                    tamanho: 15,
                    peso: 600,
                    cor: Colors.white,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: TemaCamda.laranja,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      TemaCamda.laranja.withValues(alpha: 0.45),
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),

              const SizedBox(height: 28),
              Row(
                children: [
                  const Expanded(child: Divider(color: TemaCamda.borda)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'ou digite o código ou o nome',
                      style: TemaCamda.textoStyle(
                        tamanho: 12,
                        cor: TemaCamda.textoFraco,
                      ),
                    ),
                  ),
                  const Expanded(child: Divider(color: TemaCamda.borda)),
                ],
              ),
              const SizedBox(height: 22),
              ],

              // O estilo acompanha o que está sendo digitado: monoespaçado
              // e espaçado para código (é o que a etiqueta mostra), texto
              // normal e menor para nome, que é longo e não cabe em 22px.
              // Chave fixa: quando a câmera sai de cena o campo muda de
              // posição na coluna, e sem a chave o Flutter recriaria o
              // TextField — o teclado fecharia no meio da digitação.
              ValueListenableBuilder<TextEditingValue>(
                key: const ValueKey('campo-busca-builder'),
                valueListenable: codigoCtrl,
                builder: (context, valor, _) {
                  final texto   = valor.text.trim();
                  final ehNome  = texto.isNotEmpty && !pareceCodigo(texto);
                  return TextField(
                    key: const ValueKey('campo-busca'),
                    controller: codigoCtrl,
                    focusNode: foco,
                    enabled: !consultando,
                    textAlign: TextAlign.center,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: ehNome
                        ? TemaCamda.textoStyle(tamanho: 16, peso: 600)
                        : TemaCamda.numeroStyle(tamanho: 22, espacamento: 2),
                    onSubmitted: onConsultar,
                    decoration: InputDecoration(
                      hintText: '254185 ou BORAL 20L',
                      hintStyle: TemaCamda.textoStyle(
                        tamanho: 15,
                        cor: const Color(0xFF3A4048),
                      ),
                      // X para apagar tudo de uma vez, em vez de letra por
                      // letra. Um espaço vazio do mesmo tamanho do outro
                      // lado mantém o texto centralizado.
                      prefixIcon: valor.text.isEmpty || consultando
                          ? null
                          : const SizedBox(width: 48),
                      suffixIcon: valor.text.isEmpty || consultando
                          ? null
                          : IconButton(
                              tooltip: 'Apagar',
                              icon: const Icon(
                                Icons.close_rounded,
                                color: TemaCamda.textoFraco,
                              ),
                              onPressed: () {
                                codigoCtrl.clear();
                                foco.requestFocus();
                              },
                            ),
                      filled: true,
                      fillColor: TemaCamda.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: TemaCamda.borda),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: TemaCamda.borda),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: TemaCamda.laranja,
                          width: 1.5,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 18,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              ListaSugestoes(
                termo: codigoCtrl.text,
                sugestoes: sugestoes,
                carregando: buscandoSugestoes,
                onEscolher: onEscolherSugestao,
              ),
              const SizedBox(height: 10),

              // Área de toque generosa (uso de pé, com uma mão), em estilo
              // secundário: a câmera é o caminho principal.
              OutlinedButton.icon(
                onPressed:
                    consultando ? null : () => onConsultar(codigoCtrl.text),
                icon: consultando
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: TemaCamda.verde,
                        ),
                      )
                    : const Icon(Icons.search, size: 20),
                label: Text(
                  consultando ? 'Consultando...' : 'Buscar no estoque',
                  style: TemaCamda.textoStyle(
                    tamanho: 15,
                    peso: 600,
                    cor: TemaCamda.verde,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: TemaCamda.verde,
                  side: BorderSide(
                    color: TemaCamda.verde.withValues(alpha: 0.45),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),

              if (erro != null) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A0E07),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: TemaCamda.laranja.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    erro!,
                    textAlign: TextAlign.center,
                    style: TemaCamda.textoStyle(
                      tamanho: 13,
                      cor: TemaCamda.laranja,
                      altura: 1.4,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Primeira abertura: aponta direto para a tela de configuração.
class _SemConfiguracao extends StatelessWidget {
  const _SemConfiguracao({required this.onConfigurar});

  final VoidCallback onConfigurar;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.qr_code_scanner,
              size: 64,
              color: TemaCamda.textoFraco,
            ),
            const SizedBox(height: 20),
            Text(
              'Consulta de estoque por QR code\ne código de barras',
              textAlign: TextAlign.center,
              style: TemaCamda.textoStyle(
                tamanho: 15,
                altura: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Para começar, configure a conexão\ncom o banco Turso da CAMDA.',
              textAlign: TextAlign.center,
              style: TemaCamda.textoStyle(
                tamanho: 13,
                cor: TemaCamda.textoFraco,
                altura: 1.5,
              ),
            ),
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: onConfigurar,
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('Configurar banco'),
              style: ElevatedButton.styleFrom(
                backgroundColor: TemaCamda.laranja,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
