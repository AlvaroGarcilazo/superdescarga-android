import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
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
      title: 'Superdescarga Android',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A192F), // Azul marino oscuro
        primaryColor: const Color(0xFFFFD600), // Amarillo
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFFD600),
          secondary: Color(0xFF172A45),
          surface: Color(0xFF112240),
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class DownloadSlot {
  String url;
  String name;
  double progress;
  String status;
  bool active;

  DownloadSlot({
    this.url = '',
    this.name = 'Ranura vacía',
    this.progress = 0.0,
    this.status = 'En espera',
    this.active = false,
  });
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // Colores principales
  static const Color navyDark = Color(0xFF0A192F);
  static const Color navyCard = Color(0xFF112240);
  static const Color navyLight = Color(0xFF1D3557);
  static const Color accentYellow = Color(0xFFFFD600);

  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _dlCodeController = TextEditingController();

  // 3 ranuras de descarga activa
  final List<DownloadSlot> _slots = [
    DownloadSlot(),
    DownloadSlot(),
    DownloadSlot(),
  ];

  // Estado del módulo Downloader (AFTVnews)
  bool _dlBuscando = false;
  String _dlEstado = 'Listo.';
  double _dlProgress = 0.0;
  String _dlMensajePantallita =
      'Escribe un código de hasta 12 caracteres de AFTVnews y pulsa "Ir / Buscar" o "Usar Navegador".';
  List<String> _dlEnlacesDetectados = [];

  // Lista de espera de 10 ranuras e historial (tipos genéricos corregidos)
  List> _dlLista10 = [];
  List> _historial = [];

  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _cargarDatos();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _dlCodeController.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos() async {
    final prefs = await SharedPreferences.getInstance();
    final listaStr = prefs.getString('dl_lista10');
    final histStr = prefs.getString('dl_historial');

    if (listaStr != null) {
      final decoded = jsonDecode(listaStr) as List<dynamic>;
      setState(() {
        _dlLista10 = decoded
            .map((e) => Map<String, String>.from(e as Map))
            .toList();
      });
    }

    if (histStr != null) {
      final decoded = jsonDecode(histStr) as List<dynamic>;
      setState(() {
        _historial = decoded
            .map((e) => Map<String, String>.from(e as Map))
            .toList();
      });
    }
  }

  Future<void> _guardarDatos() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('dl_lista10', jsonEncode(_dlLista10));
    await prefs.setString('dl_historial', jsonEncode(_historial));
  }

  void _mostrarAviso(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: const TextStyle(color: navyDark, fontWeight: FontWeight.bold),
        ),
        backgroundColor: accentYellow,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // Agregar enlace a la lista de espera (máximo 10 ranuras)
  void _agregarALista10(String url, {String nombre = ''}) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) {
      _mostrarAviso('Ingresa una URL válida.');
      return;
    }
    if (_dlLista10.length >= 10) {
      _mostrarAviso('La lista de espera ya tiene las 10 ranuras llenas.');
      return;
    }
    if (_dlLista10.any((item) => item['url'] == cleanUrl)) {
      _mostrarAviso('Ese enlace ya está en la lista de espera.');
      return;
    }

    String titulo = nombre;
    if (titulo.isEmpty) {
      final segments = Uri.tryParse(cleanUrl)?.pathSegments ?? [];
      titulo = segments.isNotEmpty ? segments.last : 'Archivo';
    }

    setState(() {
      _dlLista10.add({
        'name': titulo.isEmpty ? 'Archivo' : titulo,
        'url': cleanUrl,
        'date': DateTime.now().toString().substring(0, 16),
      });
      _urlController.clear();
    });
    _guardarDatos();
    _mostrarAviso('Agregado a la lista de espera (${_dlLista10.length}/10).');
  }

  void _eliminarDeLista10(int index) {
    setState(() {
      _dlLista10.removeAt(index);
    });
    _guardarDatos();
  }

  // Pasar un elemento de la lista de espera a una ranura libre
  void _enviarARanura(int listaIndex) {
    final slotLibre = _slots.indexWhere((s) => !s.active);
    if (slotLibre == -1) {
      _mostrarAviso('Las 3 ranuras de descarga están ocupadas.');
      return;
    }

    final item = _dlLista10[listaIndex];
    setState(() {
      _slots[slotLibre] = DownloadSlot(
        url: item['url'] ?? '',
        name: item['name'] ?? 'Archivo',
        progress: 0.0,
        status: 'Listo para abrir/descargar',
        active: true,
      );
      _dlLista10.removeAt(listaIndex);
    });
    _guardarDatos();
    _abrirEnNavegador(item['url'] ?? '');
  }

  Future<void> _abrirEnNavegador(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return;
    final uri = Uri.tryParse(
