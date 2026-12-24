import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const SuperdescargaApp());
}

class SuperdescargaApp extends StatelessWidget {
  const SuperdescargaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Superdescarga (Android)',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: false,
        fontFamily: 'Roboto',
      ),
      home: const SuperdescargaHome(),
    );
  }
}

class SuperdescargaHome extends StatefulWidget {
  const SuperdescargaHome({super.key});

  @override
  State<SuperdescargaHome> createState() => _SuperdescargaHomeState();
}

class _SuperdescargaHomeState extends State<SuperdescargaHome> {
  // --- PALETA FIEL A SUPERDESCARGA (PC) ---
  static const Color navyDark = Color(0xFF0A1447);
  static const Color navyHeader = Color(0xFF10216B);
  static const Color navyGrid = Color(0xFF2B49B8);
  static const Color accentYellow = Color(0xFFFFD600);
  static const Color borderRed = Color(0xFFC62828);
  static const Color greenOk = Color(0xFF1B8E3E);
  static const Color greenBright = Color(0xFF00E676);
  static const Color amberState = Color(0xFFF59E0B);
  static const Color lightBlueBtn = Color(0xFFDBEAFE);
  static const Color lightRedBtn = Color(0xFFFEE2E2);
  static const Color lightGrayTab = Color(0xFFDCE6FF);
  static const Color panelBg = Color(0xFFEFF4FF);
  static const Color badgeFucsia = Color(0xFFFF77FF);
  static const Color badgeAqua = Color(0xFF5EEAD4);

  // Navegación (0..5) — Sin pestaña de "Mejorar Video PC" / Reescalado
  int _selectedTab = 0;

  // Cabecera / Red / Fast Test
  String _wifiName = 'WiFi / Datos';
  String _speedText = '-- Mb/seg';
  bool _testingSpeed = false;

  // Opciones de Descarga
  bool _autoSendToWaiting = false;
  String _destino = 'Descargas'; // 'Descargas' | 'Videos'
  String _resolucion = 'Original'; // 'Original' | '720p' | '480p'

  // Estado visual de la pantallita 16:9
  Color _previewBorderColor = const Color(0xFF162C88);
  String _badgeRes = '';
  String _badgeDur = '';
  String _estadoTexto = '';

  // Cola de descargas (Máximo 3 en Android)
  final List<TextEditingController> _queueControllers =
      List.generate(3, (_) => TextEditingController());

  // Lista de espera (AMPLIADA A 10 URLs como se solicitó)
  final List<TextEditingController> _waitingControllers =
      List.generate(10, (_) => TextEditingController());

  // Módulo Código Downloader (AFTVnews)
  final TextEditingController _downloaderCodeCtrl = TextEditingController();
  final TextEditingController _urlPreviaCtrl = TextEditingController();
  final TextEditingController _urlPosteriorCtrl = TextEditingController();
  String _navegadorSeleccionado = 'Google Chrome';
  String _dlEstado = 'Listo.';
  double _dlProgress = 0.0;
  String _dlMensajePantallita =
      'Escribe un código de hasta 12 caracteres de AFTVnews y pulsa "Ir / Buscar" o "Usar Navegador".';
  List<String> _dlEnlacesDetectados = [];
  List> _dlLista10 = [];
  List> _dlHistorial30d = [];

  // Historial general de descargas
  List> _historial = [];

  // Estado de descarga / progreso
  double _progress = 0.0;
  bool _isDownloading = false;
  bool _isPaused = false;
  bool _romboOptimo = false;
  Timer? _timer;
  Timer? _clipTimer;
  String _ultimoPortapapeles = '';

  static const List<String> _videoDomains = [
    'youtube.com',
    'youtu.be',
    'tiktok.com',
    'facebook.com',
    'fb.watch',
    'instagram.com',
    'vimeo.com',
    'dailymotion.com',
    'x.com',
    'twitter.com',
    'twitch.tv',
    'rumble.com',
    'bitchute.com',
    'odysee.com',
    'streamable.com',
    'reddit.com',
    'v.redd.it',
  ];

  @override
  void initState() {
    super.initState();
    _cargarDatosPersistentes();
    _iniciarMonitorPortapapeles();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clipTimer?.cancel();
    for (final c in _queueControllers) {
      c.dispose();
    }
    for (final c in _waitingControllers) {
      c.dispose();
    }
    _downloaderCodeCtrl.dispose();
    _urlPreviaCtrl.dispose();
    _urlPosteriorCtrl.dispose();
    super.dispose();
  }

  // --- PERSISTENCIA LOCAL (SharedPreferences) ---
  Future<void> _cargarDatosPersistentes() async {
    final prefs = await SharedPreferences.getInstance();

    final colaGuardada = prefs.getStringList('cola_android') ?? [];
    for (int i = 0; i < 3; i++) {
      _queueControllers[i].text = i < colaGuardada.length ? colaGuardada[i] : '';
    }

    final esperaGuardada = prefs.getStringList('espera_android_10') ?? [];
    for (int i = 0; i < 10; i++) {
      _waitingControllers[i].text =
          i < esperaGuardada.length ? esperaGuardada[i] : '';
    }

    final histRaw = prefs.getString('historial_android');
    if (histRaw != null) {
      final decoded = jsonDecode(histRaw) as List;
      _historial = decoded
          .map((e) => Map<String, String>.from(e as Map))
          .toList();
    }

    final dl10Raw = prefs.getString('dl_lista_10');
    if (dl10Raw != null) {
      final decoded = jsonDecode(dl10Raw) as List;
      _dlLista10 = decoded
          .map((e) => Map<String, String>.from(e as Map))
          .toList();
    }

    final dl30Raw = prefs.getString('dl_historial_30d');
    if (dl30Raw != null) {
      final decoded = jsonDecode(dl30Raw) as List;
      _dlHistorial30d = decoded
          .map((e) => Map<String, String>.from(e as Map))
          .toList();
      _limpiarHistorialDownloader30d();
    }

    if (mounted) setState(() {});
  }

  Future<void> _guardarCola() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'cola_android',
      _queueControllers.map((c) => c.text.trim()).toList(),
    );
  }

  Future<void> _guardarEspera() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'espera_android_10',
      _waitingControllers.map((c) => c.text.trim()).toList(),
    );
  }

  Future<void> _guardarHistorial() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('historial_android', jsonEncode(_historial));
  }

  Future<void> _guardarDownloaderData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('dl_lista_10', jsonEncode(_dlLista10));
    await prefs.setString('dl_historial_30d', jsonEncode(_dlHistorial30d));
  }

  void _limpiarHistorialDownloader30d() {
    final limite = DateTime.now().subtract(const Duration(days: 30));
    _dlHistorial30d.removeWhere((item) {
      final f = DateTime.tryParse(item['fecha'] ?? '');
      if (f == null) return true;
      return f.isBefore(limite);
    });
  }

  // --- MONITOR AUTOMÁTICO DE PORTAPAPELES ---
  void _iniciarMonitorPortapapeles() {
    _clipTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) async {
      if (!_autoSendToWaiting || !mounted) return;
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final texto = data?.text?.trim() ?? '';
      if (texto.isEmpty || texto == _ultimoPortapapeles) return;
      if (_esUrlVideoDescargable(texto)) {
        _ultimoPortapapeles = texto;
        final enCola =
            _queueControllers.any((c) => c.text.trim() == texto);
        final enEspera =
            _waitingControllers.any((c) => c.text.trim() == texto);
        if (!enCola && !enEspera) {
          final vacio =
              _waitingControllers.indexWhere((c) => c.text.trim().isEmpty);
          if (vacio != -1) {
            setState(() {
              _waitingControllers[vacio].text = texto;
              _compactarEspera();
              _estadoTexto =
                  'URL de video enviada a Lista de Espera (#${vacio + 1}).';
            });
            _guardarEspera();
          }
        }
      }
    });
  }

  bool _esUrlVideoDescargable(String texto) {
    if (!texto.startsWith('http://') && !texto.startsWith('https://')) {
      return false;
    }
    final low = texto.toLowerCase();
    return _videoDomains.any((d) => low.contains(d)) ||
        low.endsWith('.mp4') ||
        low.endsWith('.mkv') ||
        low.endsWith('.webm') ||
        low.endsWith('.m3u8');
  }

  // --- PORTAPAPELES Y AVISOS ---
  Future<void> _pasteInto(TextEditingController controller,
      {bool isEspera = false}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.trim().isNotEmpty) {
      setState(() {
        controller.text = data.text!.trim();
        _ultimoPortapapeles = controller.text;
        if (isEspera) {
          _compactarEspera();
        } else {
          _compactarCola();
        }
      });
      if (isEspera) {
        _guardarEspera();
      } else {
        _guardarCola();
      }
    } else {
      _showSnack('El portapapeles está vacío.');
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  // --- FAST TEST REAL (5 segundos en Mb/seg) ---
  Future<void> _runFastTest() async {
    if (_testingSpeed) return;
    setState(() {
      _testingSpeed = true;
      _speedText = 'Escaneando (5s)...';
    });

    final urls = [
      'https://speed.cloudflare.com/__down?bytes=15000000',
      'https://cachefly.cachefly.net/10mb.test',
    ];

    String resultado = 'Sin red';
    for (final u in urls) {
      try {
        final client = http.Client();
        final req = http.Request('GET', Uri.parse(u));
        final sw = Stopwatch()..start();
        final resp = await client.send(req).timeout(const Duration(seconds: 10));
        int bytes = 0;
        await for (final chunk in resp.stream) {
          bytes += chunk.length;
          if (sw.elapsedMilliseconds >= 5000) break;
        }
        sw.stop();
        client.close();
        if (bytes > 0 && sw.elapsedMilliseconds > 0) {
          final segs = sw.elapsedMilliseconds / 1000.0;
          final mbps = ((bytes / segs) * 8.0) / 1000000.0;
          resultado = '${mbps.toStringAsFixed(3)} Mb/seg';
          break;
        }
      } catch (_) {
        continue;
      }
    }

    if (!mounted) return;
    setState(() {
      _testingSpeed = false;
      _speedText = resultado;
    });
  }

  // --- COLA (3) Y LISTA DE ESPERA (10) ---
  void _compactarCola() {
    final activas = _queueControllers
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (int i = 0; i < 3; i++) {
      _queueControllers[i].text = i < activas.length ? activas[i] : '';
    }
    _guardarCola();
  }

  void _compactarEspera() {
    final activas = _waitingControllers
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (int i = 0; i < 10; i++) {
      _waitingControllers[i].text = i < activas.length ? activas[i] : '';
    }
    _guardarEspera();
  }

  void _sendWaitingToQueue(int index) {
    final url = _waitingControllers[index].text.trim();
    if (url.isEmpty) return;

    final emptyIdx =
        _queueControllers.indexWhere((c) => c.text.trim().isEmpty);
    if (emptyIdx == -1) {
      _showSnack('La Cola de Descargas (3) está llena.');
      return;
    }

    setState(() {
      _queueControllers[emptyIdx].text = url;
      _waitingControllers[index].clear();
      _compactarCola();
      _compactarEspera();
      _estadoTexto = 'URL enviada desde Lista de Espera a la cola principal.';
      _selectedTab = 0;
    });
  }

  // --- DESCARGA EN COLA ---
  void _startDownload() {
    _compactarCola();
    if (_queueControllers[0].text.trim().isEmpty) {
      _showSnack('Pega al menos una URL en la 1ra ranura.');
      return;
    }
    if (_isPaused) {
      setState(() {
        _isPaused = false;
        _previewBorderColor = greenBright;
        _estadoTexto = 'Reanudando descarga...';
      });
      return;
    }
    if (_isDownloading) return;

    setState(() {
      _isDownloading = true;
      _isPaused = false;
      _romboOptimo = true;
      _previewBorderColor = greenBright;
      _estadoTexto = 'Descargando 1ra de la cola...';
      _badgeRes = _resolucion;
      _badgeDur = '';
    });

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (t) {
      if (!_isDownloading || _isPaused) return;
      setState(() {
        _progress += 0.04;
        if (_progress >= 1.0) {
          _progress = 0.0;
          final url = _queueControllers[0].text.trim();
          if (url.isNotEmpty) {
            final now = DateTime.now();
            final fecha =
                '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
            _historial.insert(0, {
              'fecha': fecha,
              'destino': _destino,
              'url': url,
              'peso': _resolucion,
            });
            _guardarHistorial();
          }
          _queueControllers[0].clear();
          _compactarCola();

          if (_queueControllers[0].text.trim().isEmpty) {
            _isDownloading = false;
            _romboOptimo = false;
            _previewBorderColor = const Color(0xFF162C88);
            _estadoTexto = '¡Cola completada!';
            _timer?.cancel();
            _showSnack('¡Cola de descargas completada!');
          }
        }
      });
    });
  }

  void _pauseDownload() {
    if (!_isDownloading) return;
    setState(() {
      _isPaused = !_isPaused;
      _previewBorderColor = _isPaused ? amberState : greenBright;
      _estadoTexto = _isPaused ? 'Descarga en pausa.' : 'Reanudando descarga...';
    });
  }

  void _stopDownload() {
    _timer?.cancel();
    setState(() {
      _isDownloading = false;
      _isPaused = false;
      _romboOptimo = false;
      _progress = 0.0;
      _previewBorderColor = borderRed;
      _estadoTexto = 'Descarga detenida. Listo para pegar otra URL.';
    });
  }

  // --- MÓDULO CÓDIGO DOWNLOADER (AFTVNEWS) ---
  Future<void> _dlBuscarCodigo() async {
    final codigo = _downloaderCodeCtrl.text.trim();
    if (codigo.isEmpty) {
      _showSnack('Escribe un código de AFTVnews.');
      return;
    }

    final url = codigo.startsWith('http')
        ? codigo
        : 'https://aftv.news/$codigo';

    setState(() {
      _urlPreviaCtrl.text = url;
      _urlPosteriorCtrl.clear();
      _dlEnlacesDetectados = [];
      _dlEstado = 'Consultando código $codigo...';
      _dlMensajePantallita =
          'Conectando con:\n$url\n\nBuscando enlace real de archivo (APK, MP4, ZIP, MediaFire)...';
    });

    try {
      final resp = await http.get(
        Uri.parse(url),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
        },
      ).timeout(const Duration(seconds: 25));

      final finalUrl = resp.request?.url.toString() ?? url;
      final html = resp.body;

      // Buscar enlaces de descarga convenientes
     
      final reg = RegExp('href=["\'](https?://[^"\']+)["\']', caseSensitive: false);
      final exts = [
     
        '.apk',
        '.xapk',
        '.mp4',
        '.mkv',
        '.avi',
        '.mov',
        '.webm',
        '.zip',
        '.rar',
        '.7z',
        '.pdf',
        '.mp3',
      ];
      final filtrados = <String>[];
      final vistos = <String>{};

      for (final m in reg.allMatches(html)) {
        final link = m.group(1) ?? '';
        if (link.isEmpty || vistos.contains(link)) continue;
        final low = link.toLowerCase();
        if (low.contains('aftvnews.com/p/faq') ||
            low.contains('aftvnews.com/privacy') ||
            low.contains('aftvnews.com/terms')) {
          continue;
        }
        vistos.add(link);
        if (exts.any((e) => low.contains(e)) ||
            low.contains('mediafire.com/file') ||
            low.contains('download')) {
          filtrados.add(link);
        }
      }

      if (!mounted) return;
      setState(() {
        _urlPreviaCtrl.text = finalUrl;
        _dlEnlacesDetectados = filtrados.take(20).toList();
        if (_dlEnlacesDetectados.isNotEmpty) {
          _urlPosteriorCtrl.text = _dlEnlacesDetectados.first;
          _dlEstado = 'Encontrados ${_dlEnlacesDetectados.length} enlaces.';
          _dlMensajePantallita = '';
          _registrarCodigoDownloader(
              codigo, Uri.parse(_dlEnlacesDetectados.first).pathSegments.isNotEmpty
                  ? Uri.parse(_dlEnlacesDetectados.first).pathSegments.last
                  : 'archivo_$codigo');
        } else {
          _dlEstado = 'Sin archivo directo; usa el navegador.';
          _dlMensajePantallita =
              'Página alcanzada:\n$finalUrl\n\nNo se detectó enlace directo. Pulsa "Usar Navegador".';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _dlEstado = 'Error al consultar código.';
        _dlMensajePantallita =
            'No se pudo cargar el código $codigo:\n$e\n\nPuedes copiar la URL o pulsar "Usar Navegador".';
      });
    }
  }

  void _dlBorrarCodigoActual() {
    setState(() {
      _downloaderCodeCtrl.clear();
      _urlPreviaCtrl.clear();
      _urlPosteriorCtrl.clear();
      _dlEnlacesDetectados = [];
      _dlProgress = 0.0;
      _dlEstado = 'Código y caché borrados.';
      _dlMensajePantallita =
          'Pantallita limpia.\n\nEscribe un código de hasta 12 caracteres de AFTVnews y pulsa "Ir / Buscar" o "Usar Navegador".';
    });
  }

  Future<void> _dlAbrirExterno() async {
    String url = _urlPreviaCtrl.text.trim();
    if (url.isEmpty) {
      final cod = _downloaderCodeCtrl.text.trim();
      if (cod.isNotEmpty) url = 'https://aftv.news/$cod';
    }
    if (url.isEmpty) {
      _showSnack('Primero escribe un código.');
      return;
    }
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      setState(() => _dlEstado = 'Abriendo en $_navegadorSeleccionado...');
    } else {
      _showSnack('No se pudo abrir la URL.');
    }
  }

  Future<void> _dlExportarHtml() async {
    final url = _urlPosteriorCtrl.text.trim();
    if (url.isEmpty) {
      _showSnack('No hay URL Posterior para exportar aún.');
      return;
    }
    final codigo = _downloaderCodeCtrl.text.trim().isEmpty
        ? 'enlace'
        : _downloaderCodeCtrl.text.trim();
    final contenido = '''
<!DOCTYPE NETSCAPE-Bookmark-file-1>
<META HTTP-EQUIV='Content-Type' CONTENT='text/html; charset=UTF-8'>
<TITLE>Marcador $codigo</TITLE>
<H1>Superdescarga — Código $codigo</H1>
<DL><p>
    <DT><A HREF="$url">$codigo — $url</A>
</DL><p>
''';
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/marcador_$codigo.html');
      await file.writeAsString(contenido);
      setState(() => _dlEstado = 'Marcador HTML exportado.');
      _showSnack('Guardado: marcador_$codigo.html');
    } catch (e) {
      _showSnack('Error al exportar: $e');
    }
  }

  void _registrarCodigoDownloader(String codigo, String nombre) {
    final hoy = DateTime.now().toIso8601String().split('T').first;
    _dlLista10.insert(0, {'codigo': codigo, 'nombre': nombre});
    if (_dlLista10.length > 10) {
      _dlLista10 = _dlLista10.sublist(0, 10);
    }
    _dlHistorial30d.insert(0, {
      'codigo': codigo,
      'nombre': nombre,
      'fecha': hoy,
    });
    _limpiarHistorialDownloader30d();
    _guardarDownloaderData();
  }

  void _abrirHistorialDownloader30d() {
    _limpiarHistorialDownloader30d();
    _guardarDownloaderData();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Historial Código Downloader (30 días)'),
        content: SizedBox(
          width: double.maxFinite,
          height: 300,
          child: _dlHistorial30d.isEmpty
              ? const Text('No hay registros en los últimos 30 días.')
              : ListView.builder(
                  itemCount: _dlHistorial30d.length,
                  itemBuilder: (_, i) {
                    final item = _dlHistorial30d[i];
                    return ListTile(
                      dense: true,
                      title: Text(
                          '(${item['codigo']}, ${item['nombre']})'),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(
                              text:
                                  '(${item['codigo']}, ${item['nombre']})'));
                          _showSnack('Copiado.');
                        },
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  // --- INTERFAZ PRINCIPAL ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: borderRed, width: 3),
          ),
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: navyGrid, width: 2.5),
            ),
            child: Column(
              children: [
                _buildHeader(),
                _buildTabs(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(10),
                    child: _buildCurrentTabContent(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const BoxDecoration(
        color: navyHeader,
        border: Border(bottom: BorderSide(color: Color(0xFF00D4FF), width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(
            text: const TextSpan(
              children: [
                TextSpan(
                  text: 'SUPERDESCARGA (ANDROID) ',
                  style: TextStyle(
                    color: accentYellow,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                TextSpan(
                  text: '• Garcilazo de Capitanejo',
                  style: TextStyle(
                    color: Color(0xFF00D4FF),
                    fontStyle: FontStyle.italic,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Wifi Internet',
                      style: TextStyle(
                        color: accentYellow,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: Colors.black, width: 1.3),
                      ),
                      child: Text(
                        _wifiName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                height: 30,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: borderRed,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: _runFastTest,
                  child: const Text(
                    'FAST TEST',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: Container(
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.black, width: 1.3),
                  ),
                  child: Text(
                    _speedText,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTabs() {
    final labels = [
      'Descargas (3)',
      'Historial',
      'Lista de Espera (10)',
      'Codigo Downloader',
      'Manual',
      'Contáctanos',
    ];

    return Container(
      color: navyHeader,
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
      child: Column(
        children: [
          Row(children: List.generate(3, (i) => _tabButton(labels[i], i))),
          const SizedBox(height: 3),
          Row(
              children:
                  List.generate(3, (i) => _tabButton(labels[i + 3], i + 3))),
        ],
      ),
    );
  }

  Widget _tabButton(String label, int index) {
    final active = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedTab = index),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? accentYellow : lightGrayTab,
            border: Border.all(color: navyGrid, width: 1),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.bold,
              color: active ? Colors.black : navyDark,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentTabContent() {
    switch (_selectedTab) {
      case 0:
        return _buildDescargasTab();
      case 1:
        return _buildHistorialTab();
      case 2:
        return _buildListaEsperaTab();
      case 3:
        return _buildDownloaderTab();
      case 4:
        return _buildManualTab();
      case 5:
        return _buildContactanosTab();
      default:
        return _buildDescargasTab();
    }
  }

  // --- PESTAÑA 1: DESCARGAS (3) ---
  Widget _buildDescargasTab() {
    final pct = (_progress * 100).toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Rombo OPTIMO
            Column(
              children: [
                Transform.rotate(
                  angle: 0.785398,
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: _romboOptimo
                          ? greenBright
                          : const Color(0xFFCBD5E1),
                      border: Border.all(
                        color: _romboOptimo
                            ? const Color(0xFF006428)
                            : const Color(0xFF64748B),
                        width: 2.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: _romboOptimo
                        ? accentYellow
                        : const Color(0xFFE2E8F0),
                    border: Border.all(color: Colors.black, width: 1),
                  ),
                  child: const Text(
                    'OPTIMO',
                    style:
                        TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            // Círculo de progreso
            Column(
              children: [
                SizedBox(
                  width: 78,
                  height: 78,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 78,
                        height: 78,
                        child: CircularProgressIndicator(
                          value: _progress == 0 ? 1.0 : _progress,
                          strokeWidth: 8,
                          backgroundColor: greenOk,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                              accentYellow),
                        ),
                      ),
                      Text(
                        '$pct%',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                const Text('Cada 5 seg', style: TextStyle(fontSize: 10)),
              ],
            ),
            const SizedBox(width: 8),
            // Pantallita 16:9 con recuadros superiores (Fucsia y Aqua)
            Expanded(
              child: Container(
                height: 98,
                decoration: BoxDecoration(
                  color: navyDark,
                  border: Border.all(color: _previewBorderColor, width: 4),
                ),
                child: Stack(
                  children: [
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(6),
                        child: Text(
                          'Miniatura del video (16:9)\nPega una URL para ver la información',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontStyle: FontStyle.italic,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ),
                    if (_badgeRes.isNotEmpty)
                      Positioned(
                        top: 4,
                        left: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: badgeFucsia,
                            border: Border.all(color: Colors.black),
                          ),
                          child: Text(
                            _badgeRes,
                            style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: Colors.black),
                          ),
                        ),
                      ),
                    if (_badgeDur.isNotEmpty)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: badgeAqua,
                            border: Border.all(color: Colors.black),
                          ),
                          child: Text(
                            _badgeDur,
                            style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: Colors.black),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                _estadoTexto,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF162C88),
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: _autoSendToWaiting,
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) =>
                      setState(() => _autoSendToWaiting = v ?? false),
                ),
                const Text(
                  'Auto-enviar a Espera',
                  style: TextStyle(
                    color: borderRed,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ),
        _framedSection(
          title: 'Cola de Descargas (3)',
          child: Column(
            children: List.generate(3, (i) {
              final labels = ['1ra:', '2da:', '3ra:'];
              return _urlSlotRow(
                label: labels[i],
                controller: _queueControllers[i],
                isFirst: i == 0,
              );
            }),
          ),
        ),
        const SizedBox(height: 8),
        // Calidad (sin botón de reescalado ni nitidez)
        _framedSection(
          title: 'Resolución preferida (sin reescalado)',
          child: Row(
            children: ['Original', '720p', '480p'].map((op) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Radio<String>(
                    value: op,
                    groupValue: _resolucion,
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) => setState(() => _resolucion = v!),
                  ),
                  Text(op, style: const TextStyle(fontSize: 12)),
                  const SizedBox(width: 8),
                ],
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 8),
        _framedSection(
          title: 'Destino',
          child: Row(
            children: [
              Radio<String>(
                value: 'Descargas',
                groupValue: _destino,
                visualDensity: VisualDensity.compact,
                onChanged: (v) => setState(() => _destino = v!),
              ),
              const Text('Descargas', style: TextStyle(fontSize: 12.5)),
              const SizedBox(width: 16),
              Radio<String>(
                value: 'Videos',
                groupValue: _destino,
                visualDensity: VisualDensity.compact,
                onChanged: (v) => setState(() => _destino = v!),
              ),
              const Text('Videos', style: TextStyle(fontSize: 12.5)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _actionButton('DESCARGAR', _startDownload),
            const SizedBox(width: 8),
            _actionButton(_isPaused ? 'REANUDAR' : 'PAUSA', _pauseDownload),
            const SizedBox(width: 8),
            _actionButton('STOP', _stopDownload),
          ],
        ),
      ],
    );
  }

  Widget _urlSlotRow({
    required String label,
    required TextEditingController controller,
    bool isFirst = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isFirst ? Colors.white : navyDark,
              border: Border.all(color: Colors.black, width: 1.2),
            ),
            child: isFirst
                ? const Text('--',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))
                : null,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        color: navyDark,
                        fontWeight: FontWeight.bold,
                        fontSize: 11.5)),
                SizedBox(
                  height: 34,
                  child: TextField(
                    controller: controller,
                    style: const TextStyle(fontSize: 12),
                    onChanged: (_) => _guardarCola(),
                    decoration: const InputDecoration(
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: EdgeInsets.symmetric(horizontal: 6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.only(top: 15),
            child: _miniBtn('Pegar', lightBlueBtn,
                () => _pasteInto(controller, isEspera: false)),
          ),
          const SizedBox(width: 3),
          Padding(
            padding: const EdgeInsets.only(top: 15),
            child: _miniBtn('Borrar', lightRedBtn, () {
              setState(() {
                controller.clear();
                _compactarCola();
              });
            }),
          ),
        ],
      ),
    );
  }

  // --- PESTAÑA 2: HISTORIAL ---
  Widget _buildHistorialTab() {
    return _framedSection(
      title: 'Historial de Descargas',
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _miniBtn('Borrar todo', lightRedBtn, () {
                setState(() {
                  _historial.clear();
                  _guardarHistorial();
                });
              }),
            ],
          ),
          const SizedBox(height: 6),
          if (_historial.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No hay descargas completadas en el historial.'),
            )
          else
            ..._historial.map(
              (item) => ListTile(
                dense: true,
                leading: const Icon(Icons.check_circle, color: greenOk),
                title: Text(
                  item['url'] ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                subtitle: Text(
                  '${item['fecha']} • ${item['peso']} • ${item['destino']}',
                  style: const TextStyle(fontSize: 10.5),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: item['url'] ?? ''));
                    _showSnack('Enlace copiado.');
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  // --- PESTAÑA 3: LISTA DE ESPERA (10 URLs) ---
  Widget _buildListaEsperaTab() {
    return _framedSection(
      title: 'Depósito / Lista de Espera (10 URLs)',
      child: Column(
        children: List.generate(10, (i) {
          final numTxt = (i + 1).toString().padLeft(2, '0');
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Text(
                  '$numTxt.',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: navyDark,
                      fontSize: 12),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: SizedBox(
                    height: 35,
                    child: TextField(
                      controller: _waitingControllers[i],
                      style: const TextStyle(fontSize: 11.5),
                      onChanged: (_) => _guardarEspera(),
                      decoration: const InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        hintText: 'Pega una URL en espera...',
                        contentPadding: EdgeInsets.symmetric(horizontal: 6),
                        border:
                            OutlineInputBorder(borderRadius: BorderRadius.zero),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                _miniBtn('Pegar', lightBlueBtn,
                    () => _pasteInto(_waitingControllers[i], isEspera: true)),
                const SizedBox(width: 3),
                _miniBtn('🗑', lightRedBtn, () {
                  setState(() {
                    _waitingControllers[i].clear();
                    _compactarEspera();
                  });
                }),
                const SizedBox(width: 3),
                _miniBtn('⬆', greenBright, () => _sendWaitingToQueue(i)),
              ],
            ),
          );
        }),
      ),
    );
  }

  // --- PESTAÑA 4: CODIGO DOWNLOADER (AFTVNEWS) ---
  Widget _buildDownloaderTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _framedSection(
          title: 'Código Downloader (AFTVnews)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    height: 38,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentYellow,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: _dlBuscarCodigo,
                      child: const Text('Ir / Buscar',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: TextField(
                        controller: _downloaderCodeCtrl,
                        maxLength: 12,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.bold),
                        decoration: const InputDecoration(
                          counterText: '',
                          hintText: 'Código (máx 12)',
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: EdgeInsets.symmetric(horizontal: 6),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.zero),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _miniBtn('Borrar', lightRedBtn, _dlBorrarCodigoActual),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _miniBtn('Usar Navegador', lightBlueBtn, _dlAbrirExterno),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _navegadorSeleccionado,
                      isDense: true,
                      decoration: const InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.zero),
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'Google Chrome',
                            child: Text('Google Chrome',
                                style: TextStyle(fontSize: 12))),
                        DropdownMenuItem(
                            value: 'Mozilla Firefox',
                            child: Text('Mozilla Firefox',
                                style: TextStyle(fontSize: 12))),
                        DropdownMenuItem(
                            value: 'Opera',
                            child: Text('Opera',
                                style: TextStyle(fontSize: 12))),
                        DropdownMenuItem(
                            value: 'Predeterminado',
                            child: Text('Predeterminado',
                                style: TextStyle(fontSize: 12))),
                      ],
                      onChanged: (v) => setState(
                          () => _navegadorSeleccionado = v ?? 'Google Chrome'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 34,
                      child: TextField(
                        controller: _urlPreviaCtrl,
                        style: const TextStyle(fontSize: 11),
                        decoration: const InputDecoration(
                          labelText: 'URL Previa',
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: EdgeInsets.symmetric(horizontal: 6),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.zero),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _miniBtn('Copiar', accentYellow, () {
                    if (_urlPreviaCtrl.text.trim().isNotEmpty) {
                      Clipboard.setData(
                          ClipboardData(text: _urlPreviaCtrl.text.trim()));
                      _showSnack('URL Previa copiada.');
                    }
                  }),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 34,
                      child: TextField(
                        controller: _urlPosteriorCtrl,
                        style: const TextStyle(fontSize: 11),
                        decoration: const InputDecoration(
                          labelText: 'URL Posterior',
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: EdgeInsets.symmetric(horizontal: 6),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.zero),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _miniBtn('Exportar Html', accentYellow, _dlExportarHtml),
                ],
              ),
              const SizedBox(height: 8),
              // Pantallita de resultados
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: navyDark, width: 1.2),
                ),
                child: _dlEnlacesDetectados.isEmpty
                    ? Text(_dlMensajePantallita,
                        style: const TextStyle(fontSize: 12))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: _dlEnlacesDetectados
                            .map((link) => Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          link,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style:
                                              const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      _miniBtn('Abrir', greenBright, () {
                                        _urlPosteriorCtrl.text = link;
                                        launchUrl(Uri.parse(link),
                                            mode:
                                                LaunchMode.externalApplication);
                                      }),
                                    ],
                                  ),
                                ))
                            .toList(),
                      ),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: _dlProgress,
                color: greenOk,
                backgroundColor: const Color(0xFFE2E8F0),
                minHeight: 8,
              ),
              const SizedBox(height: 4),
              Text(_dlEstado,
                  style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF162C88))),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _framedSection(
          title: 'Lista de 10 Códigos',
          child: Column(
            children: [
              if (_dlLista10.isEmpty)
                const Text('Sin códigos guardados aún.',
                    style: TextStyle(fontSize: 12))
              else
                ...List.generate(_dlLista10.length, (i) {
                  final item = _dlLista10[i];
                  return ListTile(
                    dense: true,
                    title: Text('${i + 1}. ${item['codigo']} - ${item['nombre']}',
                        style: const TextStyle(fontSize: 12)),
                    onTap: () {
                      _downloaderCodeCtrl.text = item['codigo'] ?? '';
                      _dlBuscarCodigo();
                    },
                    trailing: _miniBtn('Borrar', lightRedBtn, () {
                      setState(() {
                        _dlLista10.removeAt(i);
                        _guardarDownloaderData();
                      });
                    }),
                  );
                }),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentYellow,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: _abrirHistorialDownloader30d,
                  child: const Text('Historial (30 días)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- PESTAÑA 5: MANUAL ---
  Widget _buildManualTab() {
    return _framedSection(
      title: 'Manual Rápido — Superdescarga (Android)',
      child: const Text(
        '1. Barra Superior: Muestra tu red y el botón FAST TEST mide tu velocidad real durante 5 segundos en Mb/seg.\n\n'
        '2. Descargas (3): Pega hasta 3 enlaces. La pantallita (16:9) muestra resolución (fucsia) y duración (aqua) con bordes de estado (verde=bajando, ámbar=pausa, rojo=error).\n\n'
        '3. Lista de Espera (10): Guarda hasta 10 URLs. Al pulsar la flecha verde (⬆), sube la URL a la cola de Descargas.\n\n'
        '4. Codigo Downloader: Introduce un código de hasta 12 caracteres de AFTVnews. Incluye URL Previa (Copiar), URL Posterior (Exportar Html), botón Borrar, Lista de 10 códigos e Historial de 30 días.\n\n'
        '5. Esta versión Android no incluye reescalado ni filtro de nitidez para mantenerla ligera y rápida.',
        style: TextStyle(fontSize: 12.5, height: 1.45),
      ),
    );
  }

  // --- PESTAÑA 6: CONTÁCTANOS ---
  Widget _buildContactanosTab() {
    const contactText = '''
AUTOR / DESARROLLADOR:
Profesor Alvaro Garcilazo

WHATSAPP:
+058 0412-9259069

TELÉFONO:
+58 0416-4375337

CANAL DE YOUTUBE:
El PROFEGARCI@Shekynam

CORREO ELECTRÓNICO:
rayeldocto@gmail.com

UBICACIÓN:
Capitanejo del estado Barinas, Venezuela
''';

    return _framedSection(
      title: 'Contáctanos (Solo lectura)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Colors.black, width: 1.2),
            ),
            child: const SelectableText(
              contactText,
              style: TextStyle(fontSize: 13, height: 1.4),
            ),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: lightBlueBtn,
              foregroundColor: navyDark,
            ),
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copiar datos de contacto'),
            onPressed: () {
              Clipboard.setData(const ClipboardData(text: contactText));
              _showSnack('Datos de contacto copiados.');
            },
          ),
        ],
      ),
    );
  }

  // --- COMPONENTES REUTILIZABLES ---
  Widget _miniBtn(String text, Color bg, VoidCallback onTap) {
    return SizedBox(
      height: 34,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: text == 'Borrar' || text == '🗑'
              ? borderRed
              : (text == '⬆' ? Colors.black : navyDark),
          padding: const EdgeInsets.symmetric(horizontal: 7),
          side: const BorderSide(color: Colors.grey, width: 1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
        ),
        onPressed: onTap,
        child: Text(text,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _actionButton(String text, VoidCallback onTap) {
    return Expanded(
      child: SizedBox(
        height: 44,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: accentYellow,
            foregroundColor: Colors.black,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(2),
              side: const BorderSide(color: greenOk, width: 2.5),
            ),
          ),
          onPressed: onTap,
          child: Text(
            text,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
          ),
        ),
      ),
    );
  }

  Widget _framedSection({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        color: panelBg,
        border: Border.all(color: const Color(0xFF7B8CA6), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: navyDark,
              fontWeight: FontWeight.bold,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}
