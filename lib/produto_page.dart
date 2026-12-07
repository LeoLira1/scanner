import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'consulta.dart';
import 'fotos_produto.dart';
import 'tema.dart';

/// Tela do produto — layout da maquete tag-estoque.html, sem a linha de
/// localização (pedido do Leo: não mostrar corredor/estante/nível).
///
/// Ordem de destaque:
///   1. Nome do produto
///   2. Quantidade, grande (número cru — sem conversão de unidade enquanto
///      a unidade real de qtd_sistema não for confirmada no banco)
///   3. Lote a carregar primeiro — o de validade mais próxima (FEFO), vindo
///      da lista de vencimentos (pedido do Leo: é o que ele precisa saber
///      logo abaixo da quantidade, na hora de carregar)
///   4. Quais códigos foram somados — é o que dá confiança no número
///   5. Data da última contagem
///   6. Origem do dado (banco ao vivo / cache local com horário)
class ProdutoPage extends StatelessWidget {
  const ProdutoPage({super.key, required this.resultado});

  final ResultadoConsulta resultado;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TemaCamda.fundo,
      appBar: AppBar(
        title: Text(
          resultado.codigoLido,
          style: TemaCamda.numeroStyle(
            tamanho: 13,
            cor: TemaCamda.textoFraco,
            espacamento: 2,
          ),
        ),
        centerTitle: true,
      ),
      body: Stack(
        children: [
          // Brilho quente atrás da leitura — único efeito ambiente da tela.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.35),
                    radius: 0.9,
                    colors: [
                      TemaCamda.laranja.withValues(alpha: 0.10),
                      Colors.transparent,
                    ],
                    stops: const [0, 0.7],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _CartaVira(resultado: resultado),
                      const SizedBox(height: 14),
                      Text(
                        'CAMDA · QUIRINÓPOLIS GO',
                        style: TemaCamda.numeroStyle(
                          tamanho: 10,
                          cor: const Color(0xFF4A5058),
                          espacamento: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _raioCartao = 32.0;

/// Card com foto do produto no verso — "carta que vira". Frente = [_Cartao];
/// verso = foto (ou convite para adicionar). Fotos só locais (ver
/// [FotosProduto]); nada disso toca o banco.
///
/// Sem botões de canto: tocar na frente vira, tocar no verso desvira, e
/// trocar/remover a foto é com toque longo no verso — assim não dá para
/// abrir a câmera sem querer. O botão "próximo lote" fica dentro da frente e
/// ganha a disputa do toque (o botão mais interno vence), então abrir os
/// lotes não vira a carta.
class _CartaVira extends StatefulWidget {
  const _CartaVira({required this.resultado});

  final ResultadoConsulta resultado;

  @override
  State<_CartaVira> createState() => _CartaViraState();
}

class _CartaViraState extends State<_CartaVira>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );
  late final Animation<double> _giro =
      CurvedAnimation(parent: _ctl, curve: Curves.easeInOut);

  FotosProduto? _fotos;
  File? _foto;
  int _versao = 0;

  @override
  void initState() {
    super.initState();
    FotosProduto.abrir().then((f) {
      if (!mounted) return;
      setState(() {
        _fotos = f;
        _foto = f.existente(widget.resultado);
      });
    }).catchError((_) {
      // Sem pasta de documentos: o app segue sem fotos.
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _virar() => _ctl.forward();
  void _desvirar() => _ctl.reverse();

  void _atualizar() {
    // Descarta a imagem decodificada: o arquivo mudou mas o caminho não.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    if (!mounted) return;
    setState(() {
      _versao++;
      _foto = _fotos?.existente(widget.resultado);
    });
  }

  Future<void> _escolher(ImageSource origem) async {
    final fotos = _fotos;
    if (fotos == null) return;
    try {
      if (await fotos.salvar(widget.resultado, origem)) _atualizar();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('não consegui acessar a câmera/galeria'),
      ));
    }
  }

  Future<void> _remover() async {
    await _fotos?.remover(widget.resultado);
    _atualizar();
  }

  /// Bottom sheet de ações. [comFoto] decide entre "Trocar foto" + "Remover"
  /// e "Tirar foto" / "Escolher da galeria".
  Future<void> _abrirSheet({required bool comFoto}) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: TemaCamda.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        Widget item(IconData icone, String texto, VoidCallback acao,
            {Color? cor}) {
          return ListTile(
            leading: Icon(icone, color: cor ?? TemaCamda.texto),
            title: Text(texto,
                style: TemaCamda.textoStyle(
                    tamanho: 15, cor: cor ?? TemaCamda.texto)),
            onTap: () {
              Navigator.pop(ctx);
              acao();
            },
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (comFoto)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text(
                      'TROCAR FOTO',
                      style: TemaCamda.numeroStyle(
                        tamanho: 10,
                        cor: TemaCamda.textoFraco,
                        espacamento: 1.4,
                      ),
                    ),
                  ),
                item(Icons.photo_camera_outlined,
                    comFoto ? 'Trocar foto · câmera' : 'Tirar foto',
                    () => _escolher(ImageSource.camera)),
                item(Icons.photo_library_outlined,
                    comFoto ? 'Trocar foto · galeria' : 'Escolher da galeria',
                    () => _escolher(ImageSource.gallery)),
                if (comFoto)
                  item(Icons.delete_outline, 'Remover foto', _remover,
                      cor: TemaCamda.vermelho),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final temFoto = _foto != null;
    return AnimatedBuilder(
      animation: _giro,
      builder: (context, _) {
        final angulo = _giro.value * math.pi;
        final mostraVerso = angulo > math.pi / 2;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angulo),
          child: Stack(
            children: [
              // A frente sempre ocupa o layout: define o tamanho do verso.
              Opacity(
                opacity: mostraVerso ? 0 : 1,
                child: IgnorePointer(
                  ignoring: mostraVerso,
                  child: GestureDetector(
                    key: const ValueKey('frente-carta'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _virar,
                    child: _Cartao(resultado: widget.resultado),
                  ),
                ),
              ),
              if (mostraVerso)
                Positioned.fill(
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()..rotateY(math.pi),
                    child: _Verso(
                      resultado: widget.resultado,
                      foto: _foto,
                      versao: _versao,
                      onDesvirar: _desvirar,
                      onAbrirSheet: () => _abrirSheet(comFoto: temFoto),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Verso extends StatelessWidget {
  const _Verso({
    required this.resultado,
    required this.foto,
    required this.versao,
    required this.onDesvirar,
    required this.onAbrirSheet,
  });

  final ResultadoConsulta resultado;
  final File? foto;
  final int versao;
  final VoidCallback onDesvirar;
  final VoidCallback onAbrirSheet;

  @override
  Widget build(BuildContext context) {
    final arquivo = foto;
    final comFoto = arquivo != null && arquivo.existsSync();
    final nome = resultado.nomeProduto.isEmpty
        ? 'Produto sem nome'
        : resultado.nomeProduto;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: TemaCamda.card,
        borderRadius: BorderRadius.circular(_raioCartao),
        border: Border.all(color: TemaCamda.borda),
      ),
      child: GestureDetector(
        key: const ValueKey('verso-carta'),
        behavior: HitTestBehavior.opaque,
        onTap: onDesvirar,
        // Toque longo: trocar/remover. Só com foto — sem foto o convite do
        // meio já abre as opções.
        onLongPress: comFoto ? onAbrirSheet : null,
        child: comFoto
            // Foto sempre inteira (contain), nunca cortada: a área livre
            // fica no fundo do card. O nome vai abaixo da foto, não por
            // cima, para não tapar o rodapé da imagem.
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Image.file(
                        arquivo,
                        key: ValueKey(versao),
                        fit: BoxFit.contain,
                        cacheWidth: 900,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                  Container(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                      decoration: const BoxDecoration(
                        color: TemaCamda.card,
                        border: Border(top: BorderSide(color: TemaCamda.borda)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            nome,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TemaCamda.textoStyle(
                              tamanho: 15,
                              peso: 600,
                              altura: 1.3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'segure para trocar a foto',
                            style: TemaCamda.numeroStyle(
                              tamanho: 10,
                              cor: TemaCamda.textoFraco,
                              espacamento: 0.4,
                            ),
                          ),
                        ],
                      ),
                  ),
                ],
              )
            // Sem foto: só o convite do meio abre as opções; tocar fora
            // dele desvira (antes o card inteiro abria a câmera e não dava
            // para voltar à frente).
            : Center(
                child: InkWell(
                  key: const ValueKey('adicionar-foto'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: onAbrirSheet,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          const Icon(Icons.photo_camera_outlined,
                              size: 56, color: TemaCamda.textoFraco),
                          Positioned(
                            right: -8,
                            top: -8,
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: TemaCamda.laranja,
                              ),
                              child: const Icon(Icons.add,
                                  size: 16, color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'adicionar foto',
                        style: TemaCamda.textoStyle(tamanho: 16, peso: 600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'toque pra tirar ou escolher',
                        style: TemaCamda.numeroStyle(
                          tamanho: 12,
                          cor: TemaCamda.textoFraco,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ),
    );
  }
}

class _Cartao extends StatelessWidget {
  const _Cartao({required this.resultado});

  final ResultadoConsulta resultado;

  @override
  Widget build(BuildContext context) {
    final r = resultado;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(26, 34, 26, 28),
      decoration: BoxDecoration(
        color: TemaCamda.card,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: TemaCamda.borda),
      ),
      child: Column(
        children: [
          // 1. Nome do produto
          Text(
            r.nomeProduto.isEmpty ? 'Produto sem nome' : r.nomeProduto,
            textAlign: TextAlign.center,
            style: TemaCamda.textoStyle(
              tamanho: 19,
              peso: 600,
              altura: 1.3,
              espacamento: -0.19,
            ),
          ),
          if ((r.categoria ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              r.categoria!,
              textAlign: TextAlign.center,
              style: TemaCamda.numeroStyle(
                tamanho: 12,
                cor: TemaCamda.textoFraco,
              ),
            ),
          ],

          // 2. Quantidade, grande — número cru de qtd_sistema.
          //
          // A unidade NÃO vai colada no número de propósito: o dashboard do
          // camda-estoque calcula litros como qtd_sistema × tamanho da
          // embalagem lido do nome (app_turso.py, extrair_litros), ou seja,
          // qtd_sistema conta EMBALAGENS, não litros. Já o unidade_pad do
          // mapa é um selectbox preenchido à mão, com default 'L'. Escrever
          // "604 L" ao lado do número afirmaria as duas coisas erradas de
          // uma vez — por isso o número segue cru, sem conversão, até o
          // Passo 0 ser confirmado no banco. As duas linhas que explicavam
          // isso saíram daqui a pedido do Leo (o espaço passou a ser do
          // lote); a ressalva continua registrada no README.
          const SizedBox(height: 30),
          _Leitura(total: r.total),

          // Venda que o TOTVS ainda não baixou: o número grande continua
          // sendo o saldo do sistema, e esta linha diz quanto deve estar na
          // prateleira. Some sozinha quando a baixa chega.
          if (r.temVendaAguardando) ...[
            const SizedBox(height: 10),
            _VendaSemBaixa(resultado: r),
          ],

          // Logo abaixo do número, no lugar onde antes ficavam os avisos de
          // unidade: o lote que deve sair primeiro (FEFO), vindo da lista de
          // vencimentos. É a informação que o Leo usa de pé, na hora de
          // carregar — validade mais próxima é a que embarca antes.
          const SizedBox(height: 14),
          _LoteParaCarregar(resultado: r),
          if (r.outrosLotes > 0) ...[
            const SizedBox(height: 12),
            _BotaoProximoLote(resultado: r),
          ],

          // 3. Quais códigos foram somados — a confiança no número.
          const SizedBox(height: 18),
          _CodigosSomados(resultado: r),

          // 4. Última contagem FÍSICA (histórico do inventário cíclico) e,
          //    à parte, a hora em que a planilha do TOTVS mexeu no saldo —
          //    antes as duas apareciam juntas como "última contagem".
          const SizedBox(height: 14),
          Text(
            (r.contagemFisica ?? '').isNotEmpty
                ? 'última contagem · ${_formatarData(r.contagemFisica!)}'
                : 'última contagem · nunca contado',
            textAlign: TextAlign.center,
            style: TemaCamda.numeroStyle(
              tamanho: 11.5,
              cor: TemaCamda.textoFraco,
            ),
          ),
          if ((r.ultimaContagem ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'saldo do TOTVS · ${_formatarData(r.ultimaContagem!)}',
              textAlign: TextAlign.center,
              style: TemaCamda.numeroStyle(
                tamanho: 11.5,
                cor: TemaCamda.textoFraco,
              ),
            ),
          ],

          // 5. Origem do dado
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.only(top: 20),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: TemaCamda.borda)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        r.doCacheLocal ? TemaCamda.laranja : TemaCamda.verde,
                    boxShadow: [
                      BoxShadow(
                        color: (r.doCacheLocal
                                ? TemaCamda.laranja
                                : TemaCamda.verde)
                            .withValues(alpha: 0.45),
                        blurRadius: 6,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    r.doCacheLocal
                        ? 'CACHE LOCAL · sincronizado ${_formatarSync(r.sincronizadoEm)}'
                        : 'consultado agora do banco',
                    style: TemaCamda.numeroStyle(
                      tamanho: 11.5,
                      cor: r.doCacheLocal
                          ? TemaCamda.laranja
                          : TemaCamda.textoFraco,
                      espacamento: 0.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// O número — cru, sem unidade colada e sem conversão, enquanto a unidade
/// real de qtd_sistema não for confirmada no banco (Passo 0).
/// "vendeu 60 · TOTVS ainda não baixou · na prateleira: 26".
class _VendaSemBaixa extends StatelessWidget {
  const _VendaSemBaixa({required this.resultado});

  final ResultadoConsulta resultado;

  @override
  Widget build(BuildContext context) {
    final r = resultado;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: TemaCamda.laranja.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: TemaCamda.laranja.withValues(alpha: 0.45)),
      ),
      child: Column(
        children: [
          Text(
            'na prateleira: ${formatarQuantidade(r.naPrateleira)}',
            textAlign: TextAlign.center,
            style: TemaCamda.numeroStyle(
              tamanho: 20,
              negrito: true,
              cor: TemaCamda.laranja,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'vendeu ${formatarQuantidade(r.vendaAguardando)} · '
            'TOTVS ainda não baixou',
            textAlign: TextAlign.center,
            style: TemaCamda.numeroStyle(
              tamanho: 11.5,
              cor: TemaCamda.laranja,
            ),
          ),
        ],
      ),
    );
  }
}

class _Leitura extends StatelessWidget {
  const _Leitura({required this.total});

  final double total;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: total),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) {
          // Anima só valores inteiros; fração aparece direto no valor final.
          final ehInteiro = total == total.truncateToDouble();
          final texto = ehInteiro
              ? formatarQuantidade(v.roundToDouble())
              : formatarQuantidade(total);
          return Text(
            texto,
            style: TemaCamda.numeroStyle(
              tamanho: 96,
              negrito: true,
              altura: 0.9,
              espacamento: -4.5,
            ),
          );
        },
      ),
    );
  }
}

/// O lote a carregar primeiro — FEFO: o de validade mais próxima sai antes.
///
/// Ocupa o espaço que antes trazia os avisos de unidade. Quando não há lote
/// para apontar, o motivo aparece escrito: "não está na lista" (a lista foi
/// lida e o produto não está nela) é diferente de "lista indisponível" (não
/// deu para ler) — some a linha e o galpão não sabe se pode confiar.
class _LoteParaCarregar extends StatelessWidget {
  const _LoteParaCarregar({required this.resultado});

  final ResultadoConsulta resultado;

  @override
  Widget build(BuildContext context) {
    final r = resultado;

    if (r.lotesIndisponiveis) {
      return _aviso('lista de vencimentos indisponível');
    }
    if (r.lotes.isEmpty) {
      return _aviso('produto não está na lista de vencimentos');
    }

    final lote = r.loteParaCarregar;
    if (lote == null) {
      // Há lote na lista, mas nenhum com data legível — dá para mostrar qual
      // é, não dá para afirmar que ele é o primeiro a vencer.
      return Column(
        children: [
          _rotulo('LOTE NA LISTA'),
          const SizedBox(height: 6),
          _numeroLote(r.lotes.first.lote, TemaCamda.texto),
          const SizedBox(height: 6),
          _detalhe('sem data de vencimento na lista'),
        ],
      );
    }

    final dias = lote.diasAte(DateTime.now())!;
    final cor = dias < 0
        ? TemaCamda.vermelho
        : dias <= 30
            ? TemaCamda.laranja
            : TemaCamda.texto;

    final segunda = StringBuffer('vence ${_formatarData(lote.vencimento)}');
    segunda.write(' · ${_situacaoValidade(dias)}');

    final terceira = <String>[];
    if (lote.quantidade > 0) {
      terceira.add('${formatarQuantidade(lote.quantidade)} no lote');
    }
    if (r.outrosLotes > 0) {
      terceira.add(r.outrosLotes == 1
          ? 'mais 1 lote na lista'
          : 'mais ${r.outrosLotes} lotes na lista');
    }

    return Column(
      children: [
        _rotulo('CARREGAR PRIMEIRO'),
        const SizedBox(height: 6),
        _numeroLote(lote.lote, cor),
        const SizedBox(height: 6),
        _detalhe(segunda.toString(), cor: dias <= 30 ? cor : null),
        if (terceira.isNotEmpty) ...[
          const SizedBox(height: 4),
          _detalhe(terceira.join(' · '), tamanho: 11),
        ],
      ],
    );
  }

  Widget _rotulo(String texto) => Text(
        texto,
        textAlign: TextAlign.center,
        style: TemaCamda.numeroStyle(
          tamanho: 10,
          cor: const Color(0xFF4A5058),
          espacamento: 1.2,
        ),
      );

  Widget _numeroLote(String lote, Color cor) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          lote,
          textAlign: TextAlign.center,
          style: TemaCamda.numeroStyle(
            tamanho: 26,
            negrito: true,
            cor: cor,
            espacamento: 1,
          ),
        ),
      );

  Widget _detalhe(String texto, {Color? cor, double tamanho = 12}) => Text(
        texto,
        textAlign: TextAlign.center,
        style: TemaCamda.numeroStyle(
          tamanho: tamanho,
          cor: cor ?? TemaCamda.textoFraco,
          altura: 1.4,
        ),
      );

  Widget _aviso(String texto) => Text(
        texto,
        textAlign: TextAlign.center,
        style: TemaCamda.numeroStyle(
          tamanho: 12,
          cor: TemaCamda.textoFraco,
          altura: 1.4,
        ),
      );
}

/// Botão que abre o bottom sheet com os lotes seguintes ao que está sendo
/// carregado. Aparece apenas quando há mais de um lote na lista.
class _BotaoProximoLote extends StatelessWidget {
  const _BotaoProximoLote({required this.resultado});

  final ResultadoConsulta resultado;

  @override
  Widget build(BuildContext context) {
    final n = resultado.outrosLotes;
    return OutlinedButton.icon(
      onPressed: () => showModalBottomSheet(
        context: context,
        backgroundColor: TemaCamda.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        isScrollControlled: true,
        builder: (_) => _ProximosLotesSheet(resultado: resultado),
      ),
      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
      label: Text(
        n == 1 ? 'próximo lote' : 'próximos $n lotes',
        style: TemaCamda.numeroStyle(tamanho: 12, espacamento: 0.4),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: TemaCamda.textoFraco,
        side: const BorderSide(color: TemaCamda.borda),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// Bottom sheet com todos os lotes da lista, exceto o primeiro (que já está
/// exibido no card principal).
class _ProximosLotesSheet extends StatelessWidget {
  const _ProximosLotesSheet({required this.resultado});

  final ResultadoConsulta resultado;

  @override
  Widget build(BuildContext context) {
    final lotes = resultado.lotes.skip(1).toList();
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        minChildSize: 0.3,
        maxChildSize: 0.85,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: TemaCamda.borda,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Center(
              child: Text(
                lotes.length == 1 ? 'PRÓXIMO LOTE' : 'PRÓXIMOS LOTES',
                style: TemaCamda.numeroStyle(
                  tamanho: 10,
                  cor: TemaCamda.textoFraco,
                  espacamento: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 20),
            ...lotes.map((lote) => _ItemLote(lote: lote)),
          ],
        ),
      ),
    );
  }
}

/// Uma linha de lote no bottom sheet: número do lote, vencimento e quantidade.
class _ItemLote extends StatelessWidget {
  const _ItemLote({required this.lote});

  final LoteValidade lote;

  @override
  Widget build(BuildContext context) {
    final dias = lote.diasAte(DateTime.now());
    final cor = dias == null
        ? TemaCamda.texto
        : dias < 0
            ? TemaCamda.vermelho
            : dias <= 30
                ? TemaCamda.laranja
                : TemaCamda.texto;

    final detalhe = <String>[];
    if (lote.vencimento.isNotEmpty) {
      detalhe.add('vence ${_formatarData(lote.vencimento)}');
    }
    if (dias != null) detalhe.add(_situacaoValidade(dias));

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lote.lote,
                  style: TemaCamda.numeroStyle(
                    tamanho: 20,
                    negrito: true,
                    cor: cor,
                    espacamento: 0.5,
                  ),
                ),
                if (detalhe.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    detalhe.join(' · '),
                    style: TemaCamda.numeroStyle(
                      tamanho: 12,
                      cor: dias != null && dias <= 30 ? cor : TemaCamda.textoFraco,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (lote.quantidade > 0) ...[
            const SizedBox(width: 12),
            Text(
              formatarQuantidade(lote.quantidade),
              style: TemaCamda.numeroStyle(
                tamanho: 22,
                negrito: true,
                cor: TemaCamda.textoFraco,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 'vencido há 3 dias' / 'vence hoje' / 'faltam 39 dias'.
String _situacaoValidade(int dias) {
  if (dias < 0) {
    final d = -dias;
    return d == 1 ? 'vencido há 1 dia' : 'vencido há $d dias';
  }
  if (dias == 0) return 'vence hoje';
  if (dias == 1) return 'vence amanhã';
  return 'faltam $dias dias';
}

class _CodigosSomados extends StatelessWidget {
  const _CodigosSomados({required this.resultado});

  final ResultadoConsulta resultado;

  @override
  Widget build(BuildContext context) {
    final r = resultado;
    final partes = <String>[];
    for (final s in r.saldos) {
      partes.add(r.saldos.length > 1
          ? '${s.codigo} (${formatarQuantidade(s.qtdSistema)})'
          : s.codigo);
    }
    final linha = partes.join(' + ');

    return Column(
      children: [
        Text(
          r.saldos.length > 1 ? 'códigos somados' : 'código',
          style: TemaCamda.numeroStyle(
            tamanho: 10,
            cor: const Color(0xFF4A5058),
            espacamento: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          linha,
          textAlign: TextAlign.center,
          style: TemaCamda.numeroStyle(
            tamanho: 13,
            cor: TemaCamda.texto,
            altura: 1.5,
          ),
        ),
        if (r.codigosSemSaldo.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '${r.codigosSemSaldo.join(', ')} · sem linha no estoque',
            style: TemaCamda.numeroStyle(
              tamanho: 11,
              cor: TemaCamda.textoFraco,
            ),
          ),
        ],
        // O banner laranja de "total incompleto" saiu do lugar de destaque
        // (agora ocupado pelo lote), mas a ressalva continua aqui embaixo,
        // discreta: sem vínculo no mapa o grupo de códigos foi montado pelo
        // nome do produto — heurística, não cadastro —, e o número grande
        // pode estar contando só uma parte. O texto diz qual dos dois casos
        // é (ver textoAvisoNaoVinculado).
        if (r.textoAvisoNaoVinculado != null) ...[
          const SizedBox(height: 6),
          Text(
            r.textoAvisoNaoVinculado!,
            textAlign: TextAlign.center,
            style: TemaCamda.numeroStyle(
              tamanho: 11,
              cor: TemaCamda.textoFraco,
              altura: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

String _dois(int n) => n.toString().padLeft(2, '0');

String _formatarData(String bruta) {
  final dt = DateTime.tryParse(bruta.trim());
  if (dt == null) return bruta;
  final data = '${_dois(dt.day)}/${_dois(dt.month)}/${dt.year}';
  if (dt.hour == 0 && dt.minute == 0) return data;
  return '$data ${_dois(dt.hour)}:${_dois(dt.minute)}';
}

String _formatarSync(DateTime? quando) {
  if (quando == null) return '—';
  final diff = DateTime.now().difference(quando);
  if (diff.inMinutes < 1) return 'agora';
  if (diff.inMinutes < 60) return 'há ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'há ${diff.inHours} h';
  return 'em ${_dois(quando.day)}/${_dois(quando.month)} ${_dois(quando.hour)}:${_dois(quando.minute)}';
}
