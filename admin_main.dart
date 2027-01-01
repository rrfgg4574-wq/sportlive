import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;

/// يعرض الشعار حسب نوعه: SVG أو PNG (أو أي صورة ثانية).
Widget buildLogoImage(String url, BoxFit fit, Widget fallback) {
  final path = (Uri.tryParse(url)?.path ?? '').toLowerCase();
  if (path.endsWith('.svg')) {
    return SvgPicture.network(
      url,
      fit: fit,
      placeholderBuilder: (_) => fallback,
      errorBuilder: (_, __, ___) => fallback,
    );
  }
  return Image.network(
    url,
    fit: fit,
    errorBuilder: (_, __, ___) => fallback,
  );
}

// ---------------------------------------------------------------- الإعدادات

const String kRepoOwner = 'rrfgg4574-wq';
const String kRepoName = 'sportlive';
const String kRepoBranch = 'main';
const String kRepoFile = 'channels.json';

/// أسماء السيرفرات لكل قناة. الأزرار بالتطبيق العام تطلع بنفس الأسماء.
const List<String> kServerLabels = ['HD', 'SD', 'سيرفر 3', 'سيرفر 4', 'سيرفر 5'];

const Color kRed = Color(0xFFE53935);
const Color kGold = Color(0xFFF5B700);
const Color kBg = Color(0xFF0B0B0F);
const Color kCard = Color(0xFF17171D);

const List<Color> kPalette = [
  Color(0xFF1E3A5F),
  Color(0xFF5F1E1E),
  Color(0xFF1E5F3A),
  Color(0xFF4A3A1E),
  Color(0xFF3A1E5F),
];

Color colorFor(String id) => kPalette[id.hashCode.abs() % kPalette.length];

void main() => runApp(const NabdAdminApp());

// ---------------------------------------------------------------- الموديلات

class StreamServer {
  final String label;
  final String url;

  const StreamServer({required this.label, required this.url});

  factory StreamServer.fromJson(Map<String, dynamic> json) => StreamServer(
        label: (json['label'] ?? 'HD').toString(),
        url: (json['url'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {'label': label, 'url': url};
}

class Channel {
  final String id;
  final String name;
  final String logo;
  final String category;
  final List<StreamServer> servers;

  const Channel({
    required this.id,
    required this.name,
    required this.logo,
    required this.category,
    required this.servers,
  });

  String get url => servers.isEmpty ? '' : servers.first.url;

  String serverUrl(String label) {
    for (final s in servers) {
      if (s.label == label) return s.url;
    }
    return '';
  }

  factory Channel.fromJson(Map<String, dynamic> json) {
    final servers = <StreamServer>[];
    final raw = json['servers'];
    if (raw is List) {
      for (final e in raw) {
        final s = StreamServer.fromJson(e as Map<String, dynamic>);
        if (s.url.isNotEmpty) servers.add(s);
      }
    } else {
      final old = (json['url'] ?? '').toString();
      if (old.isNotEmpty) servers.add(StreamServer(label: 'HD', url: old));
    }
    return Channel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      logo: (json['logo'] ?? '').toString(),
      category: (json['category'] ?? 'رياضة').toString(),
      servers: servers,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'logo': logo,
        'category': category,
        'servers': servers.map((s) => s.toJson()).toList(),
      };
}

// ---------------------------------------------------------------- GitHub

class RemoteChannels {
  final List<Channel> channels;
  final String sha;

  RemoteChannels(this.channels, this.sha);
}

/// يقرأ ويكتب ملف القنوات عبر GitHub Contents API.
class GitHubChannelsApi {
  final String token;

  GitHubChannelsApi(this.token);

  Uri get _uri => Uri.parse(
      'https://api.github.com/repos/$kRepoOwner/$kRepoName/contents/$kRepoFile');

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  String _tokenError(int code) {
    if (code == 401) return 'المفتاح غير صحيح';
    if (code == 403 || code == 404) {
      return 'المفتاح ما عنده صلاحية على المستودع (Contents: Read and write)';
    }
    return 'خطأ غير متوقع ($code)';
  }

  Future<RemoteChannels> load() async {
    final res = await http
        .get(_uri.replace(queryParameters: {'ref': kRepoBranch}),
            headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw Exception(_tokenError(res.statusCode));
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final raw = (data['content'] as String).replaceAll('\n', '');
    final text = utf8.decode(base64.decode(raw));
    final list = (jsonDecode(text) as List<dynamic>)
        .map((e) => Channel.fromJson(e as Map<String, dynamic>))
        .toList();
    return RemoteChannels(list, data['sha'] as String);
  }

  Future<void> save(List<Channel> channels, String sha) async {
    final pretty = const JsonEncoder.withIndent('  ')
        .convert(channels.map((c) => c.toJson()).toList());
    final body = jsonEncode({
      'message': 'Update channels from admin app',
      'content': base64.encode(utf8.encode('$pretty\n')),
      'sha': sha,
      'branch': kRepoBranch,
    });
    final res = await http
        .put(_uri,
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: body)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 409 || res.statusCode == 422) {
      throw Exception('الملف تغيّر من مكان ثاني، اسحب للتحديث وأعد المحاولة');
    }
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw Exception(_tokenError(res.statusCode));
    }
  }
}

// ---------------------------------------------------------------- التطبيق

class NabdAdminApp extends StatelessWidget {
  const NabdAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sport Live Admin',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: kRed,
        scaffoldBackgroundColor: kBg,
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const AdminScreen(),
    );
  }
}

// ---------------------------------------------------------------- شعار مصغّر

class MiniLogo extends StatelessWidget {
  final Channel channel;

  const MiniLogo({super.key, required this.channel});

  @override
  Widget build(BuildContext context) {
    final letter = channel.name.isEmpty ? '?' : channel.name.substring(0, 1);
    final fallback = Center(
      child: Text(
        letter,
        style: const TextStyle(
            color: kGold, fontWeight: FontWeight.bold, fontSize: 18),
      ),
    );
    return Container(
      width: 40,
      height: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colorFor(channel.id),
        borderRadius: BorderRadius.circular(10),
      ),
      child: channel.logo.isEmpty
          ? fallback
          : buildLogoImage(channel.logo, BoxFit.contain, fallback),
    );
  }
}

// ---------------------------------------------------------------- الشاشة

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final TextEditingController _tokenCtrl = TextEditingController();
  GitHubChannelsApi? _api;
  List<Channel> _channels = [];
  String _sha = '';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    super.dispose();
  }

  /// يشغّل عملية مع حالة التحميل ويعرض الخطأ إذا صار.
  Future<bool> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    var ok = true;
    try {
      await action();
    } catch (e) {
      ok = false;
      _error = e.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<void> _login() async {
    final token = _tokenCtrl.text.trim();
    if (token.isEmpty) return;
    final api = GitHubChannelsApi(token);
    await _run(() async {
      final d = await api.load();
      _api = api;
      _channels = d.channels;
      _sha = d.sha;
    });
  }

  Future<void> _reload() async {
    await _run(() async {
      final d = await _api!.load();
      _channels = d.channels;
      _sha = d.sha;
    });
  }

  /// يحفظ القائمة الجديدة على GitHub، وبعدين يعيد تحميلها.
  Future<void> _saveList(List<Channel> list, String okMessage) async {
    final ok = await _run(() async {
      await _api!.save(list, _sha);
      final d = await _api!.load();
      _channels = d.channels;
      _sha = d.sha;
    });
    if (ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(okMessage)));
    }
  }

  String _nextId() {
    var maxId = 0;
    for (final c in _channels) {
      final n = int.tryParse(c.id) ?? 0;
      if (n > maxId) maxId = n;
    }
    return (maxId + 1).toString();
  }

  Future<void> _add() async {
    final ch = await showDialog<Channel>(
      context: context,
      builder: (_) => ChannelEditor(nextId: _nextId()),
    );
    if (ch == null) return;
    await _saveList([..._channels, ch], 'تمت إضافة القناة');
  }

  Future<void> _edit(Channel old) async {
    final ch = await showDialog<Channel>(
      context: context,
      builder: (_) => ChannelEditor(existing: old, nextId: old.id),
    );
    if (ch == null) return;
    await _saveList(
      _channels.map((c) => c.id == old.id ? ch : c).toList(),
      'تم تعديل القناة',
    );
  }

  Future<void> _delete(Channel ch) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف القناة'),
        content: Text('هل تريد حذف "${ch.name}"؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _saveList(
      _channels.where((c) => c.id != ch.id).toList(),
      'تم حذف القناة',
    );
  }

  Future<void> _move(int index, int delta) async {
    final target = index + delta;
    if (target < 0 || target >= _channels.length) return;
    final list = [..._channels];
    final item = list.removeAt(index);
    list.insert(target, item);
    await _saveList(list, 'تم تغيير الترتيب');
  }

  void _logout() {
    setState(() {
      _api = null;
      _channels = [];
      _sha = '';
      _tokenCtrl.clear();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = _api != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('لوحة المشرف'),
        actions: [
          if (loggedIn)
            IconButton(
              tooltip: 'تسجيل خروج',
              icon: const Icon(Icons.logout),
              onPressed: _busy ? null : _logout,
            ),
        ],
      ),
      floatingActionButton: loggedIn
          ? FloatingActionButton(
              onPressed: _busy ? null : _add,
              child: const Icon(Icons.add),
            )
          : null,
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.errorContainer,
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          Expanded(child: loggedIn ? _buildList() : _buildLogin()),
        ],
      ),
    );
  }

  Widget _buildLogin() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'ادخل مفتاح GitHub الخاص بالمشرف (Token). ما يُحفظ داخل التطبيق.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _tokenCtrl,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'Token',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _login,
            child: const Text('دخول'),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (_channels.isEmpty) {
      return const Center(child: Text('ماكو قنوات، اضغط + للإضافة'));
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
        itemCount: _channels.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final ch = _channels[i];
          return Card(
            child: ListTile(
              leading: MiniLogo(channel: ch),
              title: Text(ch.name),
              subtitle: Text(
                '${ch.category} · ${ch.url}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
              ),
              onTap: _busy ? null : () => _edit(ch),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'تحريك للأعلى',
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: _busy || i == 0 ? null : () => _move(i, -1),
                  ),
                  IconButton(
                    tooltip: 'تحريك للأسفل',
                    icon: const Icon(Icons.arrow_downward),
                    onPressed: _busy || i == _channels.length - 1
                        ? null
                        : () => _move(i, 1),
                  ),
                  IconButton(
                    tooltip: 'حذف',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _busy ? null : () => _delete(ch),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- نافذة الإضافة والتعديل

class ChannelEditor extends StatefulWidget {
  final Channel? existing;
  final String nextId;

  const ChannelEditor({super.key, this.existing, required this.nextId});

  @override
  State<ChannelEditor> createState() => _ChannelEditorState();
}

class _ChannelEditorState extends State<ChannelEditor> {
  late final TextEditingController _name;
  late final List<TextEditingController> _urls;
  late final TextEditingController _logo;
  late final TextEditingController _category;
  String? _message;

  @override
  void initState() {
    super.initState();
    final old = widget.existing;
    _name = TextEditingController(text: old?.name ?? '');
    _urls = [
      for (final label in kServerLabels)
        TextEditingController(text: old?.serverUrl(label) ?? ''),
    ];
    _logo = TextEditingController(text: old?.logo ?? '');
    _category = TextEditingController(text: old?.category ?? 'رياضة');
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _urls) {
      c.dispose();
    }
    _logo.dispose();
    _category.dispose();
    super.dispose();
  }

  bool _isLogoFile(String url) {
    final path = (Uri.tryParse(url)?.path ?? '').toLowerCase();
    return path.endsWith('.png') || path.endsWith('.svg');
  }

  void _submit() {
    final name = _name.text.trim();
    final urls = [for (final c in _urls) c.text.trim()];
    final logo = _logo.text.trim();
    final category = _category.text.trim();

    if (name.isEmpty) {
      setState(() => _message = 'اكتب اسم القناة');
      return;
    }
    if (urls.every((u) => u.isEmpty)) {
      setState(() => _message = 'لازم رابط سيرفر واحد على الأقل');
      return;
    }
    if (logo.isNotEmpty && !_isLogoFile(logo)) {
      setState(() => _message = 'الشعار لازم يكون رابط PNG أو SVG ينتهي بـ .png أو .svg');
      return;
    }

    Navigator.pop(
      context,
      Channel(
        id: widget.existing?.id ?? widget.nextId,
        name: name,
        logo: logo,
        category: category.isEmpty ? 'رياضة' : category,
        servers: [
          for (var i = 0; i < urls.length; i++)
            if (urls[i].isNotEmpty)
              StreamServer(label: kServerLabels[i], url: urls[i]),
          // أي سيرفر باسم ثاني يبقى مثل ما هو
          ...?widget.existing?.servers
              .where((s) => !kServerLabels.contains(s.label)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'تعديل القناة' : 'إضافة قناة'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم القناة'),
            ),
            for (var i = 0; i < _urls.length; i++)
              TextField(
                controller: _urls[i],
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: 'رابط ${kServerLabels[i]} (.m3u8)',
                ),
              ),
            TextField(
              controller: _logo,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'رابط الشعار PNG (اختياري)',
              ),
            ),
            TextField(
              controller: _category,
              decoration: const InputDecoration(
                labelText: 'التصنيف (رياضة، أخبار، عراقي...)',
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(
                _message!,
                style: const TextStyle(color: kRed),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
