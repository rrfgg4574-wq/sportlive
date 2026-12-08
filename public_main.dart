import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:url_launcher/url_launcher.dart';

const String kTelegramUrl = 'https://t.me/SportLive29';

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
    gaplessPlayback: true,
    errorBuilder: (_, __, ___) => fallback,
  );
}

// ---------------------------------------------------------------- الإعدادات

const String kChannelsUrl =
    'https://raw.githubusercontent.com/rrfgg4574-wq/sportlive/main/channels.json';
const String kMatchesUrl =
    'https://raw.githubusercontent.com/rrfgg4574-wq/sportlive/main/matches.json';

const Color kRed = Color(0xFF7B2CFF);
const Color kGold = Color(0xFFCDB4FF);
const Color kBg = Color(0xFF09070F);
const Color kCard = Color(0xFF16102A);

const List<Color> kPalette = [
  Color(0xFF3B1F7A),
  Color(0xFF5A1FA8),
  Color(0xFF2A1A5C),
  Color(0xFF4B2A8F),
  Color(0xFF6D35D6),
];

Color colorFor(String id) => kPalette[id.hashCode.abs() % kPalette.length];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  _initAds();
  runApp(const NabdLiveApp());
}

/// تهيئة الإعلانات بالخلفية. إذا فشلت ما يوقف التطبيق.
Future<void> _initAds() async {
  try {
    await MobileAds.instance.initialize();
  } catch (_) {}
}

// ---------------------------------------------------------------- الموديلات

class StreamServer {
  final String label;
  final String url;

  const StreamServer({required this.label, required this.url});

  factory StreamServer.fromJson(Map<String, dynamic> json) => StreamServer(
        label: (json['label'] ?? 'HD').toString(),
        url: (json['url'] ?? '').toString(),
      );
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

  bool get hasStream => servers.isNotEmpty;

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
}

class MatchItem {
  final String league;
  final String home;
  final String away;
  final String time;
  final String channel;

  const MatchItem({
    required this.league,
    required this.home,
    required this.away,
    required this.time,
    required this.channel,
  });

  factory MatchItem.fromJson(Map<String, dynamic> json) => MatchItem(
        league: (json['league'] ?? '').toString(),
        home: (json['home'] ?? '').toString(),
        away: (json['away'] ?? '').toString(),
        time: (json['time'] ?? '').toString(),
        channel: (json['channel'] ?? '').toString(),
      );
}

// ---------------------------------------------------------------- جلب البيانات

/// يجيب القنوات من GitHub، وإذا فشل يستخدم النسخة المضمنة بالتطبيق.
Future<List<Channel>> fetchChannels() async {
  String body;
  try {
    final uri =
        Uri.parse('$kChannelsUrl?t=${DateTime.now().millisecondsSinceEpoch}');
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw Exception('status ${res.statusCode}');
    body = utf8.decode(res.bodyBytes);
  } catch (_) {
    body = await rootBundle.loadString('assets/channels.json');
  }
  final data = jsonDecode(body) as List<dynamic>;
  return data
      .map((e) => Channel.fromJson(e as Map<String, dynamic>))
      .where((c) => c.hasStream)
      .toList();
}

/// جدول المباريات. إذا فشل الجلب يرجع قائمة فاضية.
Future<List<MatchItem>> fetchMatches() async {
  try {
    final uri =
        Uri.parse('$kMatchesUrl?t=${DateTime.now().millisecondsSinceEpoch}');
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return [];
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
    return data
        .map((e) => MatchItem.fromJson(e as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return [];
  }
}

// ---------------------------------------------------------------- عناصر العرض

/// شريط إعلان بانر أسفل الشاشة الرئيسية. ما يظهر إلا بعد ما يتحمل الإعلان.
class BannerAdWidget extends StatefulWidget {
  const BannerAdWidget({super.key});

  @override
  State<BannerAdWidget> createState() => _BannerAdWidgetState();
}

class _BannerAdWidgetState extends State<BannerAdWidget> {
  // وحدة تجريبية من جوجل. نبدلها بوحدتك الحقيقية بعد ما نتأكد إن التطبيق ما يسكر.
  static const String _adUnitId = 'ca-app-pub-3940256099942544/6300978111';
  BannerAd? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    try {
      _ad = BannerAd(
        adUnitId: _adUnitId,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (_) {
            if (mounted) setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, _) {
            ad.dispose();
            if (mounted) {
              setState(() {
                _ad = null;
                _loaded = false;
              });
            }
          },
        ),
      )..load();
    } catch (_) {
      _ad = null;
    }
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_loaded || ad == null) return const SizedBox.shrink();
    return SizedBox(
      width: ad.size.width.toDouble(),
      height: ad.size.height.toDouble(),
      child: AdWidget(ad: ad),
    );
  }
}

/// شعار القناة. يُحفظ داخل الذاكرة بعد أول تحميل، فما يختفي أثناء التمرير.
class ChannelLogo extends StatefulWidget {
  final Channel channel;
  final BoxFit fit;
  final double letterSize;

  const ChannelLogo({
    super.key,
    required this.channel,
    this.fit = BoxFit.contain,
    this.letterSize = 40,
  });

  @override
  State<ChannelLogo> createState() => _ChannelLogoState();
}

class _ChannelLogoState extends State<ChannelLogo>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ch = widget.channel;
    final letter = ch.name.isEmpty ? '?' : ch.name.substring(0, 1);
    final fallback = Center(
      child: Text(
        letter,
        style: TextStyle(
          color: kGold,
          fontWeight: FontWeight.bold,
          fontSize: widget.letterSize,
        ),
      ),
    );
    if (ch.logo.isEmpty) return fallback;
    return buildLogoImage(ch.logo, widget.fit, fallback);
  }
}

class ChannelCard extends StatelessWidget {
  final Channel channel;
  final bool isFav;
  final VoidCallback onTap;
  final VoidCallback onFav;

  const ChannelCard({
    super.key,
    required this.channel,
    required this.isFav,
    required this.onTap,
    required this.onFav,
  });

  @override
  Widget build(BuildContext context) {
    final ch = channel;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: kCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x663D1F7A)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [colorFor(ch.id), kCard],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      top: 2,
                      left: 2,
                      child: IconButton(
                        icon: Icon(
                          isFav ? Icons.favorite : Icons.favorite_border,
                          color: isFav ? kRed : Colors.white,
                        ),
                        onPressed: onFav,
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: ChannelLogo(channel: ch, letterSize: 48),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  Text(
                    ch.category,
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- التطبيق

class NabdLiveApp extends StatelessWidget {
  const NabdLiveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sport Live',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: kRed,
        scaffoldBackgroundColor: kBg,
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const HomeScreen(),
    );
  }
}

// ---------------------------------------------------------------- الرئيسية

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<Channel>> _channels;
  late Future<List<MatchItem>> _matches;
  final PageController _pages = PageController(viewportFraction: 0.88);
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _favs = {};

  int _tab = 0;
  String _category = 'الكل';
  String _query = '';

  @override
  void initState() {
    super.initState();
    _channels = fetchChannels();
    _matches = fetchMatches();
  }

  @override
  void dispose() {
    _pages.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _channels = fetchChannels();
      _matches = fetchMatches();
    });
    await _channels;
  }

  void _open(Channel ch) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PlayerScreen(channel: ch)),
    );
  }

  void _toggleFav(String id) {
    setState(() {
      if (!_favs.remove(id)) _favs.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _tab == 1 ? _matchesBody() : _channelsBody(),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BannerAdWidget(),
          NavigationBar(
        backgroundColor: kCard,
        indicatorColor: const Color(0x557B2CFF),
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.live_tv_outlined),
            selectedIcon: Icon(Icons.live_tv),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: Icon(Icons.sports_soccer_outlined),
            selectedIcon: Icon(Icons.sports_soccer),
            label: 'المباريات',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_border),
            selectedIcon: Icon(Icons.favorite),
            label: 'المفضلة',
          ),
          NavigationDestination(
            icon: Icon(Icons.search),
            label: 'بحث',
          ),
        ],
          ),
        ],
      ),
    );
  }

  /// الرئيسية، والمفضلة، والبحث كلها تعتمد على قائمة القنوات.
  Widget _channelsBody() {
    return FutureBuilder<List<Channel>>(
      future: _channels,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('صار خطأ أثناء تحميل القنوات'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _refresh,
                  child: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          );
        }
        final all = snap.data ?? [];
        return RefreshIndicator(
          onRefresh: _refresh,
          child: switch (_tab) {
            2 => _favoritesView(all),
            3 => _searchView(all),
            _ => _homeView(all),
          },
        );
      },
    );
  }

  Widget _homeView(List<Channel> all) {
    final categories = ['الكل', ...{for (final c in all) c.category}];
    final filtered = _category == 'الكل'
        ? all
        : all.where((c) => c.category == _category).toList();
    final featured = all.take(5).toList();

    return CustomScrollView(
      slivers: [
        SliverSafeArea(
          bottom: false,
          sliver: SliverToBoxAdapter(child: _header()),
        ),
        SliverToBoxAdapter(
          child: _searchBox(
            readOnly: true,
            onTap: () => setState(() => _tab = 3),
          ),
        ),
        if (featured.isNotEmpty)
          SliverToBoxAdapter(child: _carousel(featured)),
        SliverToBoxAdapter(child: _categoryChips(categories)),
        _title(_category),
        _grid(filtered),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    );
  }

  Widget _favoritesView(List<Channel> all) {
    return CustomScrollView(
      slivers: [
        SliverSafeArea(
          bottom: false,
          sliver: _title('المفضلة'),
        ),
        _grid(all.where((c) => _favs.contains(c.id)).toList()),
      ],
    );
  }

  Widget _searchView(List<Channel> all) {
    final q = _query.toLowerCase();
    final list = q.isEmpty
        ? all
        : all.where((c) => c.name.toLowerCase().contains(q)).toList();
    return CustomScrollView(
      slivers: [
        SliverSafeArea(
          bottom: false,
          sliver: SliverToBoxAdapter(
            child: _searchBox(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
        ),
        _grid(list),
      ],
    );
  }

  Widget _matchesBody() {
    return FutureBuilder<List<MatchItem>>(
      future: _matches,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snap.data ?? [];
        final byLeague = <String, List<MatchItem>>{};
        for (final m in list) {
          byLeague.putIfAbsent(m.league, () => []).add(m);
        }
        return CustomScrollView(
          slivers: [
            SliverSafeArea(
              bottom: false,
              sliver: _title('المباريات'),
            ),
            if (list.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text('ماكو مباريات حالياً')),
              ),
            for (final entry in byLeague.entries) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    entry.key,
                    style: const TextStyle(
                        color: kGold,
                        fontWeight: FontWeight.bold,
                        fontSize: 16),
                  ),
                ),
              ),
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) => _matchTile(entry.value[i]),
                  childCount: entry.value.length,
                ),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        );
      },
    );
  }

  Widget _matchTile(MatchItem m) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${m.home}  -  ${m.away}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(m.time, style: const TextStyle(color: kGold, fontSize: 13)),
            if (m.channel.isNotEmpty)
              Text(m.channel,
                  style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Future<void> _openTelegram() async {
    try {
      await launchUrl(
        Uri.parse(kTelegramUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح التيليغرام')),
        );
      }
    }
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF9B5CFF), Color(0xFF5A1FA8)],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.play_arrow_rounded, color: Colors.white),
          ),
          const SizedBox(width: 10),
          const Text(
            'Sport Live',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'قناتنا على التيليغرام',
            onPressed: _openTelegram,
            icon: const Icon(Icons.send_rounded, color: Color(0xFF9B5CFF)),
          ),
        ],
      ),
    );
  }

  Widget _searchBox({
    bool readOnly = false,
    bool autofocus = false,
    VoidCallback? onTap,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: TextField(
        controller: _searchCtrl,
        readOnly: readOnly,
        autofocus: autofocus,
        onTap: onTap,
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: 'ابحث عن قناة...',
          prefixIcon: const Icon(Icons.search, color: kGold),
          filled: true,
          fillColor: kCard,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0x663D1F7A)),
          ),
        ),
      ),
    );
  }

  Widget _carousel(List<Channel> items) {
    return SizedBox(
      height: 200,
      child: PageView.builder(
        controller: _pages,
        itemCount: items.length,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: _featuredCard(items[i]),
        ),
      ),
    );
  }

  Widget _featuredCard(Channel ch) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _open(ch),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            colors: [colorFor(ch.id), kCard],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.redAccent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'مباشر الآن',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: ChannelLogo(channel: ch, letterSize: 64),
              ),
            ),
            Text(
              ch.name,
              style:
                  const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              '${ch.category} · اضغط للمشاهدة',
              style: const TextStyle(color: kGold, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryChips(List<String> categories) {
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final c = categories[i];
          return ChoiceChip(
            label: Text(c),
            selected: c == _category,
            showCheckmark: false,
            selectedColor: kRed,
            onSelected: (_) => setState(() => _category = c),
          );
        },
      ),
    );
  }

  Widget _title(String text) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(
          text,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _grid(List<Channel> list) {
    if (list.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('ماكو قنوات')),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.85,
        ),
        delegate: SliverChildBuilderDelegate(
          (ctx, i) {
            final ch = list[i];
            return ChannelCard(
              channel: ch,
              isFav: _favs.contains(ch.id),
              onTap: () => _open(ch),
              onFav: () => _toggleFav(ch.id),
            );
          },
          childCount: list.length,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- المشغّل

class PlayerScreen extends StatefulWidget {
  final Channel channel;

  const PlayerScreen({super.key, required this.channel});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  Player? _player;
  VideoController? _vc;
  String? _error;
  int _selected = 0;
  int _token = 0;
  bool _fill = false;
  bool _showUi = true;
  bool _muted = false;

  List<StreamServer> get _servers => widget.channel.servers;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _start();
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    _token++;
    _disposePlayer();
    super.dispose();
  }

  void _disposePlayer() {
    _player?.dispose();
    _player = null;
    _vc = null;
  }

  Future<void> _start() async {
    final token = ++_token;
    _disposePlayer();
    if (_servers.isEmpty) {
      _error = 'لا يوجد سيرفر لهذه القناة';
      return;
    }
    try {
      final player = Player();
      final vc = VideoController(player);
      await player.open(Media(_servers[_selected].url), play: true);
      if (!mounted || token != _token) {
        player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _vc = vc;
        _error = null;
      });
    } catch (_) {
      if (mounted && token == _token) {
        setState(() => _error = 'تعذر تشغيل هذا السيرفر');
      }
    }
  }

  void _selectServer(int i) {
    setState(() {
      _selected = i;
      _error = null;
      _disposePlayer();
    });
    _start();
  }

  void _togglePlay() {
    final p = _player;
    if (p == null) return;
    p.playOrPause();
    setState(() {});
  }

  void _toggleMute() {
    final p = _player;
    if (p == null) return;
    _muted = !_muted;
    p.setVolume(_muted ? 0 : 100);
    setState(() {});
  }

  Widget _body() {
    if (_error != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_error!, style: const TextStyle(color: Colors.white)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _selectServer(_selected),
            child: const Text('إعادة المحاولة'),
          ),
        ],
      );
    }
    final vc = _vc;
    if (vc == null) {
      return const CircularProgressIndicator();
    }
    return Video(
      controller: vc,
      controls: NoVideoControls,
      fit: _fill ? BoxFit.fill : BoxFit.contain,
    );
  }

  Widget _iconBtn(IconData icon, VoidCallback onTap, {double size = 30}) {
    return IconButton(
      iconSize: size,
      color: Colors.white,
      icon: Icon(icon),
      onPressed: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final playing = _player?.state.playing ?? false;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showUi = !_showUi),
        child: Stack(
          children: [
            Positioned.fill(child: Center(child: _body())),
            if (_showUi) ...[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Row(
                      children: [
                        _iconBtn(Icons.arrow_back,
                            () => Navigator.of(context).pop(),
                            size: 26),
                        Expanded(
                          child: Text(
                            widget.channel.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (_servers.length > 1)
                          for (var i = 0; i < _servers.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: ChoiceChip(
                                label: Text(_servers[i].label),
                                selected: i == _selected,
                                selectedColor: kRed,
                                onSelected: (_) => _selectServer(i),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
              Center(
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _togglePlay,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      playing ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                      size: 44,
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 4,
                left: 8,
                right: 8,
                child: SafeArea(
                  child: Row(
                    children: [
                      const Spacer(),
                      _iconBtn(
                        _muted ? Icons.volume_off : Icons.volume_up,
                        _toggleMute,
                        size: 36,
                      ),
                      _iconBtn(
                        _fill ? Icons.fit_screen : Icons.crop_free,
                        () => setState(() => _fill = !_fill),
                        size: 36,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
