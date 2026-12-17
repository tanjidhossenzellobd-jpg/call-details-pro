import 'package:call_log/call_log.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

final ValueNotifier<bool> darkMode = ValueNotifier(false);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final p = await SharedPreferences.getInstance();
  darkMode.value = p.getBool('dark') ?? false;
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: darkMode,
        builder: (_, d, __) => MaterialApp(
          title: 'Call Details Pro',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
          darkTheme: ThemeData(
              colorSchemeSeed: Colors.teal,
              brightness: Brightness.dark,
              useMaterial3: true),
          themeMode: d ? ThemeMode.dark : ThemeMode.light,
          home: const Home(),
        ),
      );
}

// ---------- helpers ----------
String typeLabel(CallType? t) {
  switch (t) {
    case CallType.incoming:
      return 'Incoming';
    case CallType.outgoing:
      return 'Outgoing';
    case CallType.missed:
      return 'Missed';
    case CallType.rejected:
      return 'Rejected';
    case CallType.blocked:
      return 'Blocked';
    case CallType.voiceMail:
      return 'Voicemail';
    default:
      return 'Other';
  }
}

IconData typeIcon(CallType? t) {
  switch (t) {
    case CallType.incoming:
      return Icons.call_received;
    case CallType.outgoing:
      return Icons.call_made;
    case CallType.missed:
      return Icons.call_missed;
    case CallType.rejected:
      return Icons.call_end;
    case CallType.blocked:
      return Icons.block;
    case CallType.voiceMail:
      return Icons.voicemail;
    default:
      return Icons.phone;
  }
}

Color typeColor(CallType? t) {
  switch (t) {
    case CallType.incoming:
      return Colors.green;
    case CallType.outgoing:
      return Colors.blue;
    case CallType.missed:
      return Colors.red;
    case CallType.rejected:
      return Colors.orange;
    default:
      return Colors.grey;
  }
}

String fmtDur(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, x = s % 60;
  if (h > 0) return '${h}h ${m}m ${x}s';
  if (m > 0) return '${m}m ${x}s';
  return '${x}s';
}

DateTime dt(CallLogEntry e) =>
    DateTime.fromMillisecondsSinceEpoch(e.timestamp ?? 0);
String keyOf(CallLogEntry e) => e.number ?? 'Unknown';
String titleOf(CallLogEntry e) =>
    (e.name != null && e.name!.isNotEmpty) ? e.name! : (e.number ?? 'Unknown');

String waNumber(String n) {
  var d = n.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('01') && d.length == 11) d = '880${d.substring(1)}';
  return d;
}

Future<void> openUri(BuildContext c, Uri u) async {
  try {
    final ok = await launchUrl(u, mode: LaunchMode.externalApplication);
    if (!ok && c.mounted) _snack(c, 'Could not open');
  } catch (_) {
    if (c.mounted) _snack(c, 'Could not open');
  }
}

void _snack(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

String dayLabel(DateTime d) {
  final n = DateTime.now();
  final t = DateTime(n.year, n.month, n.day);
  final x = DateTime(d.year, d.month, d.day);
  final diff = t.difference(x).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return DateFormat('EEE, d MMM yyyy').format(d);
}

// ---------- Home ----------
class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => HomeState();
}

class HomeState extends State<Home> {
  List<CallLogEntry> all = [];
  bool loading = true, denied = false;
  int tab = 0;
  String q = '';
  final Set<CallType> types = {};
  String range = 'all';
  DateTimeRange? custom;
  Set<String> favs = {}, spam = {};
  Map<String, String> notes = {};
  late SharedPreferences prefs;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    favs = (prefs.getStringList('favs') ?? []).toSet();
    spam = (prefs.getStringList('spam') ?? []).toSet();
    final nl = prefs.getStringList('notes') ?? [];
    for (final s in nl) {
      final i = s.indexOf('\u0001');
      if (i > 0) notes[s.substring(0, i)] = s.substring(i + 1);
    }
    await _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    final st = await [Permission.phone, Permission.contacts].request();
    if (st[Permission.phone]?.isGranted != true) {
      setState(() {
        denied = true;
        loading = false;
      });
      return;
    }
    final it = await CallLog.query();
    setState(() {
      all = it.toList();
      denied = false;
      loading = false;
    });
  }

  void _saveSets() {
    prefs.setStringList('favs', favs.toList());
    prefs.setStringList('spam', spam.toList());
    prefs.setStringList(
        'notes', notes.entries.map((e) => '${e.key}\u0001${e.value}').toList());
  }

  void toggleFav(String n) {
    setState(() => favs.contains(n) ? favs.remove(n) : favs.add(n));
    _saveSets();
  }

  void toggleSpam(String n) {
    setState(() => spam.contains(n) ? spam.remove(n) : spam.add(n));
    _saveSets();
  }

  void setNote(String n, String v) {
    setState(() => v.trim().isEmpty ? notes.remove(n) : notes[n] = v.trim());
    _saveSets();
  }

  List<CallLogEntry> get ranged {
    final now = DateTime.now();
    DateTime? from, to;
    switch (range) {
      case 'today':
        from = DateTime(now.year, now.month, now.day);
        break;
      case '7d':
        from = now.subtract(const Duration(days: 7));
        break;
      case '30d':
        from = now.subtract(const Duration(days: 30));
        break;
      case 'custom':
        if (custom != null) {
          from = custom!.start;
          to = custom!.end.add(const Duration(days: 1));
        }
        break;
    }
    return all.where((e) {
      final t = dt(e);
      if (from != null && t.isBefore(from)) return false;
      if (to != null && t.isAfter(to)) return false;
      return true;
    }).toList();
  }

  List<CallLogEntry> get filtered {
    final s = q.toLowerCase();
    return ranged.where((e) {
      if (types.isNotEmpty && !types.contains(e.callType)) return false;
      if (s.isEmpty) return true;
      return (e.name ?? '').toLowerCase().contains(s) ||
          (e.number ?? '').contains(s);
    }).toList();
  }

  String exportCsv(List<CallLogEntry> l) {
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    final b = StringBuffer('Name,Number,Type,Date,Duration(sec),SIM,Note\n');
    for (final e in l) {
      b.writeln([
        esc(e.name ?? ''),
        esc(e.number ?? ''),
        esc(typeLabel(e.callType)),
        esc(DateFormat('yyyy-MM-dd HH:mm:ss').format(dt(e))),
        '${e.duration ?? 0}',
        esc(e.simDisplayName ?? ''),
        esc(notes[keyOf(e)] ?? ''),
      ].join(','));
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_callsTab(), _statsTab(), _favTab()];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Call Details Pro'),
        actions: [
          IconButton(
              tooltip: 'Export CSV',
              icon: const Icon(Icons.ios_share),
              onPressed: () => Share.share(exportCsv(filtered),
                  subject: 'Call log export')),
          IconButton(
              tooltip: 'Dark mode',
              icon: Icon(darkMode.value ? Icons.light_mode : Icons.dark_mode),
              onPressed: () {
                darkMode.value = !darkMode.value;
                prefs.setBool('dark', darkMode.value);
                setState(() {});
              }),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : denied
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Call log permission is required'),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: () async {
                        await openAppSettings();
                      },
                      child: const Text('Open settings')),
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ]))
              : pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.call), label: 'Calls'),
          NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Stats'),
          NavigationDestination(icon: Icon(Icons.star), label: 'Favorites'),
        ],
      ),
    );
  }

  // ---------- Calls tab ----------
  Widget _callsTab() {
    final list = filtered;
    final items = <Object>[];
    String? last;
    for (final e in list) {
      final h = dayLabel(dt(e));
      if (h != last) {
        items.add(h);
        last = h;
      }
      items.add(e);
    }
    Widget rangeChip(String id, String label) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
              label: Text(label),
              selected: range == id,
              onSelected: (_) => setState(() => range = id)),
        );
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: TextField(
          decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Search name or number',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
              isDense: true),
          onChanged: (v) => setState(() => q = v),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final t in [
            CallType.incoming,
            CallType.outgoing,
            CallType.missed,
            CallType.rejected
          ])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                  avatar: Icon(typeIcon(t), size: 16, color: typeColor(t)),
                  label: Text(typeLabel(t)),
                  selected: types.contains(t),
                  onSelected: (s) =>
                      setState(() => s ? types.add(t) : types.remove(t))),
            ),
        ]),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          rangeChip('all', 'All time'),
          rangeChip('today', 'Today'),
          rangeChip('7d', '7 days'),
          rangeChip('30d', '30 days'),
          ChoiceChip(
              avatar: const Icon(Icons.date_range, size: 16),
              label: Text(custom == null || range != 'custom'
                  ? 'Custom'
                  : '${DateFormat('d MMM').format(custom!.start)} - ${DateFormat('d MMM').format(custom!.end)}'),
              selected: range == 'custom',
              onSelected: (_) async {
                final r = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2010),
                    lastDate: DateTime.now());
                if (r != null) {
                  setState(() {
                    custom = r;
                    range = 'custom';
                  });
                }
              }),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text('${list.length} calls',
            style: Theme.of(context).textTheme.labelMedium),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: items.isEmpty
              ? ListView(children: const [
                  SizedBox(height: 120),
                  Center(child: Text('No calls found'))
                ])
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final it = items[i];
                    if (it is String) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(it,
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary)),
                      );
                    }
                    return _tile(it as CallLogEntry);
                  }),
        ),
      ),
    ]);
  }

  Widget _tile(CallLogEntry e) {
    final n = keyOf(e);
    final c = typeColor(e.callType);
    return ListTile(
      leading: CircleAvatar(
          backgroundColor: c.withOpacity(.15),
          child: Icon(typeIcon(e.callType), color: c)),
      title: Text(titleOf(e), maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          '${DateFormat.jm().format(dt(e))} • ${typeLabel(e.callType)} • ${fmtDur(e.duration ?? 0)}${notes.containsKey(n) ? ' • note' : ''}'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (spam.contains(n)) const Icon(Icons.report, color: Colors.red),
        if (favs.contains(n)) const Icon(Icons.star, color: Colors.amber),
        IconButton(
            icon: const Icon(Icons.call),
            onPressed: () => openUri(context, Uri.parse('tel:$n'))),
      ]),
      onTap: () async {
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => DetailPage(app: this, number: n)));
        setState(() {});
      },
    );
  }

  // ---------- Stats tab ----------
  Widget _statsTab() {
    final l = ranged;
    if (l.isEmpty) return const Center(child: Text('No data'));
    final total = l.fold<int>(0, (a, e) => a + (e.duration ?? 0));
    final answered = l.where((e) => (e.duration ?? 0) > 0).toList();
    final avg = answered.isEmpty ? 0 : total ~/ answered.length;
    int cnt(CallType t) => l.where((e) => e.callType == t).length;
    final hours = List<int>.filled(24, 0);
    for (final e in l) {
      hours[dt(e).hour]++;
    }
    final maxH = hours.reduce((a, b) => a > b ? a : b);
    final counts = <String, int>{};
    final names = <String, String>{};
    for (final e in l) {
      counts[keyOf(e)] = (counts[keyOf(e)] ?? 0) + 1;
      names[keyOf(e)] = titleOf(e);
    }
    final top = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final longest = [...l]
      ..sort((a, b) => (b.duration ?? 0).compareTo(a.duration ?? 0));
    final perDay = <String, int>{};
    for (final e in l) {
      final k = DateFormat('yyyy-MM-dd').format(dt(e));
      perDay[k] = (perDay[k] ?? 0) + 1;
    }
    final busiest = perDay.entries.reduce((a, b) => a.value >= b.value ? a : b);
    // missed and not called back
    final pending = <String, CallLogEntry>{};
    for (final e in l.where((e) => e.callType == CallType.missed)) {
      final n = keyOf(e);
      final back = all.any((o) =>
          keyOf(o) == n &&
          o.callType == CallType.outgoing &&
          (o.timestamp ?? 0) > (e.timestamp ?? 0));
      if (!back &&
          (!pending.containsKey(n) ||
              (pending[n]!.timestamp ?? 0) < (e.timestamp ?? 0))) {
        pending[n] = e;
      }
    }

    Widget card(String t, String v, IconData i) => Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(i, size: 20),
              const SizedBox(height: 6),
              Text(v,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              Text(t, style: Theme.of(context).textTheme.labelSmall),
            ]),
          ),
        );
    Widget head(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(t,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)));

    return ListView(padding: const EdgeInsets.all(12), children: [
      Text('Based on selected date range (${range == 'all' ? 'all time' : range})',
          style: Theme.of(context).textTheme.labelMedium),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 1.3,
        children: [
          card('Total calls', '${l.length}', Icons.phone),
          card('Talk time', fmtDur(total), Icons.timer),
          card('Avg duration', fmtDur(avg), Icons.av_timer),
          card('Incoming', '${cnt(CallType.incoming)}', Icons.call_received),
          card('Outgoing', '${cnt(CallType.outgoing)}', Icons.call_made),
          card('Missed', '${cnt(CallType.missed)}', Icons.call_missed),
          card('Rejected', '${cnt(CallType.rejected)}', Icons.call_end),
          card('Unique numbers', '${counts.length}', Icons.people),
          card('Busiest day', '${busiest.value} calls', Icons.today),
        ],
      ),
      Text('Busiest day: ${busiest.key}',
          style: Theme.of(context).textTheme.labelMedium),
      head('Activity by hour'),
      SizedBox(
        height: 110,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (int h = 0; h < 24; h++)
            Expanded(
              child: Tooltip(
                message: '$h:00 - ${hours[h]} calls',
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  height: maxH == 0 ? 2 : 4 + 100 * hours[h] / maxH,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
        ]),
      ),
      const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('0h', style: TextStyle(fontSize: 10)),
        Text('6h', style: TextStyle(fontSize: 10)),
        Text('12h', style: TextStyle(fontSize: 10)),
        Text('18h', style: TextStyle(fontSize: 10)),
        Text('23h', style: TextStyle(fontSize: 10)),
      ]),
      head('Top contacts'),
      for (final t in top.take(10))
        ListTile(
          dense: true,
          title: Text(names[t.key] ?? t.key),
          subtitle: Text(t.key),
          trailing: Text('${t.value}'),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => DetailPage(app: this, number: t.key))),
        ),
      head('Longest calls'),
      for (final e in longest.take(5))
        ListTile(
          dense: true,
          leading: Icon(typeIcon(e.callType), color: typeColor(e.callType)),
          title: Text(titleOf(e)),
          subtitle: Text(DateFormat('d MMM, h:mm a').format(dt(e))),
          trailing: Text(fmtDur(e.duration ?? 0)),
        ),
      head('Missed & not called back (${pending.length})'),
      if (pending.isEmpty) const Text('All caught up'),
      for (final e in pending.values)
        ListTile(
          dense: true,
          leading: const Icon(Icons.call_missed, color: Colors.red),
          title: Text(titleOf(e)),
          subtitle: Text(DateFormat('d MMM, h:mm a').format(dt(e))),
          trailing: IconButton(
              icon: const Icon(Icons.call),
              onPressed: () => openUri(context, Uri.parse('tel:${keyOf(e)}'))),
        ),
    ]);
  }

  // ---------- Favorites tab ----------
  Widget _favTab() {
    if (favs.isEmpty) {
      return const Center(child: Text('No favorites yet. Open a call and tap the star.'));
    }
    final names = <String, String>{};
    for (final e in all) {
      names[keyOf(e)] = titleOf(e);
    }
    return ListView(children: [
      for (final n in favs)
        ListTile(
          leading: const Icon(Icons.star, color: Colors.amber),
          title: Text(names[n] ?? n),
          subtitle: Text(n),
          trailing: IconButton(
              icon: const Icon(Icons.call),
              onPressed: () => openUri(context, Uri.parse('tel:$n'))),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => DetailPage(app: this, number: n))),
        ),
    ]);
  }
}

// ---------- Detail page ----------
class DetailPage extends StatefulWidget {
  final HomeState app;
  final String number;
  const DetailPage({super.key, required this.app, required this.number});
  @override
  State<DetailPage> createState() => _DetailState();
}

class _DetailState extends State<DetailPage> {
  HomeState get a => widget.app;
  String get n => widget.number;

  Future<void> _editNote() async {
    final c = TextEditingController(text: a.notes[n] ?? '');
    final r = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
              title: const Text('Note'),
              content: TextField(controller: c, maxLines: 4, autofocus: true),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, c.text),
                    child: const Text('Save')),
              ],
            ));
    if (r != null) {
      a.setNote(n, r);
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = a.all.where((e) => keyOf(e) == n).toList();
    final name = h.isEmpty ? n : titleOf(h.first);
    final total = h.fold<int>(0, (s, e) => s + (e.duration ?? 0));
    Widget act(IconData i, String l, VoidCallback f, {Color? color}) =>
        Expanded(
          child: InkWell(
            onTap: f,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(children: [
                Icon(i, color: color),
                const SizedBox(height: 4),
                Text(l, style: const TextStyle(fontSize: 11)),
              ]),
            ),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text(n, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('${h.length} calls • ${fmtDur(total)} total'),
          ]),
        ),
        Row(children: [
          act(Icons.call, 'Call', () => openUri(context, Uri.parse('tel:$n')),
              color: Colors.green),
          act(Icons.sms, 'SMS', () => openUri(context, Uri.parse('sms:$n'))),
          act(Icons.chat, 'WhatsApp',
              () => openUri(context, Uri.parse('https://wa.me/${waNumber(n)}'))),
          act(Icons.copy, 'Copy', () {
            Clipboard.setData(ClipboardData(text: n));
            _snack(context, 'Number copied');
          }),
          act(a.favs.contains(n) ? Icons.star : Icons.star_border, 'Favorite',
              () {
            a.toggleFav(n);
            setState(() {});
          }, color: Colors.amber),
          act(Icons.report, a.spam.contains(n) ? 'Unmark' : 'Spam', () {
            a.toggleSpam(n);
            setState(() {});
          }, color: a.spam.contains(n) ? Colors.red : null),
        ]),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.note_alt),
          title: Text(a.notes[n] ?? 'Add a note'),
          trailing: const Icon(Icons.edit),
          onTap: _editNote,
        ),
        const Divider(),
        for (final e in h)
          ListTile(
            dense: true,
            leading: Icon(typeIcon(e.callType), color: typeColor(e.callType)),
            title: Text(
                '${typeLabel(e.callType)} • ${fmtDur(e.duration ?? 0)}'),
            subtitle: Text(DateFormat('EEE, d MMM yyyy • h:mm a').format(dt(e)) +
                ((e.simDisplayName ?? '').isNotEmpty
                    ? ' • ${e.simDisplayName}'
                    : '')),
          ),
      ]),
    );
  }
}
