import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'main.dart';

const red = Color(0xFFF87171);
const symbols = ['NIFTY', 'BANKNIFTY', 'FINNIFTY', 'SENSEX', 'Gold', 'Silver', 'Crude Oil', 'Other'];

String day(DateTime d) => d.toIso8601String().substring(0, 10);

DocumentReference<Map<String, dynamic>> userDoc() =>
    FirebaseFirestore.instance.collection('users').doc(FirebaseAuth.instance.currentUser!.uid);

// Same format as the web app: one JSON string in the field "data"
Map<String, dynamic> decode(Map<String, dynamic>? doc) =>
    doc?['data'] == null ? {} : jsonDecode(doc!['data']) as Map<String, dynamic>;

List tradesOf(Map<String, dynamic> data) => jsonDecode(data['pnl_journal_v1'] ?? '[]') as List;

Future<void> addTrade(Map<String, dynamic> trade) =>
    FirebaseFirestore.instance.runTransaction((tx) async {
      final data = decode((await tx.get(userDoc())).data());
      data['pnl_journal_v1'] = jsonEncode(tradesOf(data)..add(trade));
      data['ts'] = DateTime.now().millisecondsSinceEpoch;
      tx.set(userDoc(), {'data': jsonEncode(data)}, SetOptions(merge: true));
    });

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  final stream = userDoc().snapshots();

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (tab == 0) {
          confirmExit(context);
        } else {
          setState(() => tab = 0);
        }
      },
      child: StreamBuilder(
        stream: stream,
        builder: (context, snap) {
          final data = decode(snap.data?.data());
          final cur = data['pnl_cur'] ?? '₹';
          final fo = tradesOf(data).where((t) => t['k'] != 'S').toList()
            ..sort((a, b) => '${b['d']}'.compareTo('${a['d']}'));
          num sum(Iterable list) => list.fold<num>(0, (s, t) => s + (t['p'] as num? ?? 0));
          final today = fo.where((t) => t['d'] == day(DateTime.now()));
          final total = sum(fo);
          final cap = num.tryParse('${data['pnl_cap']}') ?? 0;
          String money(num v) => '${v < 0 ? '-' : ''}$cur${v.abs().toStringAsFixed(2)}';
          Widget stat(String label, num v, [bool colored = true]) => Card(
                child: ListTile(
                  title: Text(label),
                  trailing: Text(money(v),
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: !colored || v == 0 ? null : (v > 0 ? green : red))),
                ),
              );
          return Scaffold(
            appBar: AppBar(title: Text(tab == 0 ? 'PnL Tracker' : 'F&O Trade Report'), actions: [
              IconButton(icon: const Icon(Icons.logout), onPressed: () => FirebaseAuth.instance.signOut()),
            ]),
            body: snap.hasError
                ? const Center(child: Text('Could not load your data'))
                : !snap.hasData
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
                        if (tab == 0) ...[
                          stat('Total P&L', total),
                          stat('Today’s P&L', sum(today)),
                          stat('Capital', cap + total, false),
                        ] else ...[
                          if (fo.isEmpty) const Center(child: Text('No trades yet')),
                          for (final t in fo)
                            Card(
                              child: ListTile(
                                title: Text('${t['s']}${(t['s2'] ?? '') == '' ? '' : ' / ${t['s2']}'}'),
                                subtitle: Text('${t['d']} · ${t['t'] == 'S' ? 'Sell' : 'Buy'} · Qty ${t['q']}'),
                                trailing: Text(money(t['p'] as num),
                                    style: TextStyle(color: (t['p'] as num) < 0 ? red : green, fontSize: 16)),
                              ),
                            ),
                        ],
                      ]),
            floatingActionButton: tab == 1 && snap.hasData
                ? FloatingActionButton.extended(
                    icon: const Icon(Icons.add),
                    label: const Text('Add trade'),
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => TradeForm(charges: '${data['pnl_dch'] ?? ''}'))),
                  )
                : null,
            bottomNavigationBar: NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
                NavigationDestination(icon: Icon(Icons.bar_chart), label: 'F&O'),
              ],
            ),
          );
        },
      ),
    );
  }
}

class TradeForm extends StatefulWidget {
  const TradeForm({super.key, required this.charges});
  final String charges;
  @override
  State<TradeForm> createState() => _TradeFormState();
}

class _TradeFormState extends State<TradeForm> {
  String side = 'L';
  DateTime date = DateTime.now();
  String? symbol;
  String symbol2 = '';
  int qty = 1;
  bool busy = false;
  late final charges = TextEditingController(text: widget.charges);
  final pnl = TextEditingController();
  final notes = TextEditingController();

  Future<void> save() async {
    final amount = num.tryParse(pnl.text.trim());
    final fee = num.tryParse(charges.text.trim()) ?? 0;
    final messenger = ScaffoldMessenger.of(context);
    if (symbol == null || amount == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Select a symbol and enter profit / loss')));
      return;
    }
    setState(() => busy = true);
    try {
      await addTrade({
        'id': DateTime.now().millisecondsSinceEpoch,
        'd': day(date),
        's': symbol,
        's2': symbol2,
        'k': 'F',
        'q': qty,
        't': side,
        'fe': fee,
        'n': notes.text.trim(),
        'p': amount - fee,
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Not saved. Check your internet.')));
      if (mounted) setState(() => busy = false);
    }
  }

  Widget pick(String label, String? value, ValueChanged<String?> change) =>
      DropdownButtonFormField<String>(
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [for (final s in symbols) DropdownMenuItem(value: s, child: Text(s))],
        onChanged: change,
      );

  Widget field(TextEditingController c, String label, {bool number = true}) => TextField(
        controller: c,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : TextInputType.multiline,
        maxLines: number ? 1 : 3,
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) {
    final color = side == 'L' ? green : const Color(0xFFF4511E);
    const gap = SizedBox(height: 14);
    return Scaffold(
      appBar: AppBar(title: const Text('Add trade')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'L', label: Text('Buy')),
            ButtonSegment(value: 'S', label: Text('Sell')),
          ],
          selected: {side},
          style: SegmentedButton.styleFrom(
              selectedBackgroundColor: color, selectedForegroundColor: Colors.black),
          onSelectionChanged: (v) => setState(() => side = v.first),
        ),
        gap,
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today),
          label: Text(day(date)),
          onPressed: () async {
            final d = await showDatePicker(
                context: context, initialDate: date, firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (d != null) setState(() => date = d);
          },
        ),
        gap,
        pick('Symbol', symbol, (v) => setState(() => symbol = v)),
        gap,
        pick('Symbol 2 (optional)', null, (v) => symbol2 = v ?? ''),
        gap,
        Row(children: [
          const Expanded(child: Text('Trade Quantity')),
          IconButton(
              icon: const Icon(Icons.remove),
              onPressed: () => setState(() => qty = qty > 1 ? qty - 1 : 1)),
          Text('$qty', style: const TextStyle(fontSize: 18)),
          IconButton(icon: const Icon(Icons.add), onPressed: () => setState(() => qty++)),
        ]),
        gap,
        field(charges, 'Charges'),
        gap,
        field(pnl, 'Profit / Loss (use minus for loss)'),
        gap,
        field(notes, 'Notes', number: false),
        gap,
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: color, padding: const EdgeInsets.all(16)),
          onPressed: busy ? null : save,
          child: Text(busy ? 'Saving...' : 'Add trade'),
        ),
      ]),
    );
  }
}
