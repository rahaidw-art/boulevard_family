import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/* ================= CONFIGURATION ================= */
const List<String> MEMBRES = [
  "S1thox", "Affis", "Ichac", "Rahaid", "Mr Alex",
  "Cheick", "Moutsatou", "Nzeyi", "Davel"
];
const String PREMIER_LUNDI = "2026-06-08";
const int MONTANT_REFERENCE = 3000;
const List<String> TYPES_FLUX = ["Entrée", "Dépense", "Entraide", "Investissement"];
const List<String> SORTIES = ["Dépense", "Entraide", "Investissement"];
int nbSemaines = 26;

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Boulevard Family',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1E7D4F), useMaterial3: true),
      home: const PagePrincipale(),
    );
  }
}

class PagePrincipale extends StatefulWidget {
  const PagePrincipale({super.key});
  @override
  State<PagePrincipale> createState() => _PagePrincipaleState();
}

class _PagePrincipaleState extends State<PagePrincipale> {
  String url = "";
  Map<String, Map<String, int>> data = {};
  List<Map<String, dynamic>> flux = [];
  bool chargement = true;
  bool enLigne = false;
  String statut = "⏳ Chargement…";
  int onglet = 0;

  @override
  void initState() {
    super.initState();
    _demarrer();
  }

  Future<void> _demarrer() async {
    final prefs = await SharedPreferences.getInstance();
    url = prefs.getString("url") ?? "";
    if (url.isEmpty && mounted) {
      await _dialogueUrl();
    } else {
      await charger();
    }
  }

  Future<void> _dialogueUrl() async {
    final ctrl = TextEditingController(text: url);
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text("Connexion Google Sheets"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("Collez l'URL de votre application web Apps Script (se terminant par /exec) :"),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: "https://script.google.com/macros/s/…/exec",
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              url = ctrl.text.trim();
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString("url", url);
              if (mounted) Navigator.pop(ctx);
              await charger();
            },
            child: const Text("ENREGISTRER"),
          ),
        ],
      ),
    );
  }

  /* ================= DATES ================= */
  List<String> genererSemaines(int n) {
    final List<String> semaines = [];
    DateTime d = DateTime.parse(PREMIER_LUNDI);
    for (int i = 0; i < n; i++) {
      semaines.add(d.toIso8601String().substring(0, 10));
      d = d.add(const Duration(days: 7));
    }
    return semaines;
  }

  String formatDateFR(String dateStr) {
    final d = DateTime.parse(dateStr);
    return "${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year.toString().substring(2)}";
  }

  String aujourdHui() {
    final d = DateTime.now();
    return "${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}";
  }

  /* ================= SYNC ================= */
  Future<void> charger() async {
    if (url.isEmpty) { setState(() { chargement = false; }); return; }
    setState(() { chargement = true; statut = "⏳ Chargement…"; });
    try {
      final r = await http.get(Uri.parse(url));
      final res = jsonDecode(r.body);
      if (res["ok"] != true) throw Exception(res["erreur"] ?? "Erreur");
      final Map<String, Map<String, int>> tmp = {};
      for (final l in res["lignes"]) {
        tmp.putIfAbsent(l["date"] as String, () => {});
        tmp[l["date"]]![l["membre"] as String] = (l["montant"] as num).toInt();
      }
      final List<Map<String, dynamic>> tmpFlux =
          (res["flux"] as List).map((f) => Map<String, dynamic>.from(f)).toList();
      setState(() {
        data = tmp; flux = tmpFlux; enLigne = true; chargement = false;
        statut = "☁️ Synchronisé ✔ · ${tmpFlux.length} opération(s)";
      });
    } catch (e) {
      setState(() { chargement = false; statut = "⚠️ Hors ligne ou URL invalide"; });
    }
  }

  void _post(Map<String, dynamic> body) {
    if (!enLigne || url.isEmpty) return;
    http.post(Uri.parse(url),
        headers: {"Content-Type": "text/plain;charset=utf-8"},
        body: jsonEncode(body))
      .then((r) => setState(() => statut = "☁️ Enregistré ✔"))
      .catchError((_) => setState(() => statut = "⚠️ Échec d'enregistrement"));
  }

  void setMontant(String semaine, String membre, String valeur) {
    final v = int.tryParse(valeur);
    setState(() {
      data.putIfAbsent(semaine, () => {});
      if (v == null || v <= 0) {
        data[semaine]!.remove(membre);
        if (data[semaine]!.isEmpty) data.remove(semaine);
        _post({"action": "ecrire", "date": semaine, "membre": membre, "montant": null});
      } else {
        data[semaine]![membre] = v;
        _post({"action": "ecrire", "date": semaine, "membre": membre, "montant": v});
      }
    });
  }

  void ajouterFlux(String type, String membre, String libelle, int montant) {
    _post({"action": "flux", "mode": "ajouter", "date": aujourdHui(),
           "type": type, "membre": membre, "libelle": libelle, "montant": montant});
    charger();
  }

  void supprimerFlux(int row) {
    _post({"action": "flux", "mode": "supprimer", "row": row});
    charger();
  }

  /* ================= CALCULS ================= */
  int montant(String s, String m) => data[s]?[m] ?? -1;
  int totalCotisations() =>
      data.values.fold(0, (a, mm) => a + mm.values.fold(0, (b, v) => b + v));
  int totalParType(String t) => flux
      .where((f) => f["type"] == t)
      .fold(0, (a, f) => a + (f["montant"] as num).toInt());
  int solde() => totalCotisations() + totalParType("Entrée") -
      totalParType("Dépense") - totalParType("Entraide") - totalParType("Investissement");

  /* ================= INTERFACE ================= */
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("💰 Boulevard Family", style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            Text("Cotisations · Entraide · Investissements", style: TextStyle(fontSize: 11)),
          ],
        ),
        backgroundColor: const Color(0xFF1E7D4F),
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.sync), onPressed: charger),
          IconButton(icon: const Icon(Icons.settings), onPressed: _dialogueUrl),
        ],
      ),
      body: chargement
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: Text(statut, style: TextStyle(
                      color: statut.startsWith("⚠") ? Colors.red : const Color(0xFF1E7D4F), fontSize: 12)),
                ),
                Expanded(
                  child: [ongletCotisations(), ongletFlux(), ongletTresorerie()][onglet],
                ),
              ],
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: onglet,
        onDestinationSelected: (i) => setState(() => onglet = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.calendar_month), label: "Cotisations"),
          NavigationDestination(icon: Icon(Icons.swap_vert), label: "Flux"),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet), label: "Trésorerie"),
        ],
      ),
    );
  }

  /* ---------- ONGLET 1 : COTISATIONS ---------- */
  Widget ongletCotisations() {
    final semaines = genererSemaines(nbSemaines);
    return SingleChildScrollView(
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text("Ajouter une semaine"),
              onPressed: () => setState(() => nbSemaines++),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: DataTable(
              headingRowColor: MaterialStateProperty.all(const Color(0xFF1E7D4F)),
              headingTextStyle: const TextStyle(color: Colors.white, fontSize: 11),
              columnSpacing: 8,
              columns: [
                const DataColumn(label: Text("Membre")),
                ...semaines.map((s) => DataColumn(label: Text(formatDateFR(s), style: const TextStyle(fontSize: 10)))),
              ],
              rows: [
                for (final m in MEMBRES)
                  DataRow(cells: [
                    DataCell(Text(m, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                    ...semaines.map((s) {
                      final v = montant(s, m);
                      return DataCell(
                        Container(
                          width: 64,
                          color: v > 0 ? const Color(0xFFE6F6EC) : const Color(0xFFFDEBEC),
                          child: TextFormField(
                            key: ValueKey("$s|$m|$v"),
                            initialValue: v > 0 ? "$v" : "",
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(border: InputBorder.none, isDense: true),
                            onFieldSubmitted: (val) => setMontant(s, m, val),
                          ),
                        ),
                      );
                    }),
                  ]),
              ],
            ),
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text("📊 Résumé par membre", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: DataTable(
              columnSpacing: 16,
              columns: const [
                DataColumn(label: Text("Membre")),
                DataColumn(label: Text("Cotisées")),
                DataColumn(label: Text("Versé (F)")),
                DataColumn(label: Text("Dette")),
              ],
              rows: [
                for (final m in MEMBRES)
                  DataRow(cells: (() {
                    int payees = 0, verse = 0;
                    data.forEach((_, mm) {
                      if (mm[m] != null) { payees++; verse += mm[m]!; }
                    });
                    final dette = nbSemaines * MONTANT_REFERENCE - verse;
                    return [
                      DataCell(Text(m, style: const TextStyle(fontWeight: FontWeight.bold))),
                      DataCell(Text("$payees/$nbSemaines")),
                      DataCell(Text("$verse")),
                      DataCell(Text(
                        dette > 0 ? "$dette F" : "À jour ✔",
                        style: TextStyle(
                          color: dette > 0 ? const Color(0xFFC0392B) : const Color(0xFF1E7D4F),
                          fontWeight: FontWeight.bold,
                        ),
                      )),
                    ];
                  })()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /* ---------- ONGLET 2 : FLUX ---------- */
  String _type = TYPES_FLUX.first;
  String _membre = "Collectif";
  final _ctrlLibelle = TextEditingController();
  final _ctrlMontant = TextEditingController();

  Widget ongletFlux() {
    final items = [...flux].reversed.toList();
    return Column(
      children: [
        Card(
          margin: const EdgeInsets.all(8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _type,
                        decoration: const InputDecoration(labelText: "Type", border: OutlineInputBorder(), isDense: true),
                        items: TYPES_FLUX.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                        onChanged: (v) => setState(() => _type = v!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _membre,
                        decoration: const InputDecoration(labelText: "Membre", border: OutlineInputBorder(), isDense: true),
                        items: ["Collectif", ...MEMBRES].map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
                        onChanged: (v) => setState(() => _membre = v!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _ctrlLibelle,
                  decoration: const InputDecoration(
                    labelText: "Libellé (ex: Contribution projet X, Aide à Affis…)",
                    border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrlMontant,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: "Montant (FCFA)", border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1E7D4F),
                          foregroundColor: Colors.white, padding: const EdgeInsets.all(14)),
                      icon: const Icon(Icons.add),
                      label: const Text("AJOUTER"),
                      onPressed: () {
                        final m = int.tryParse(_ctrlMontant.text);
                        if (_ctrlLibelle.text.trim().isEmpty || m == null || m <= 0) return;
                        ajouterFlux(_type, _membre, _ctrlLibelle.text.trim(), m);
                        _ctrlLibelle.clear(); _ctrlMontant.clear();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text("Aucune opération enregistrée"))
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final f = items[i];
                    final sortie = SORTIES.contains(f["type"]);
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          sortie ? Icons.arrow_upward : Icons.arrow_downward,
                          color: sortie ? const Color(0xFFC0392B) : const Color(0xFF1E7D4F),
                        ),
                        title: Text("${f["type"]} — ${f["libelle"]}",
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                        subtitle: Text("${formatDateFR(f["date"])} · ${f["membre"]}", style: const TextStyle(fontSize: 11)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text("${sortie ? "−" : "+"}${f["montant"]} F",
                                style: TextStyle(
                                  color: sortie ? const Color(0xFFC0392B) : const Color(0xFF1E7D4F),
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.grey),
                              onPressed: () => supprimerFlux(f["row"] as int),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /* ---------- ONGLET 3 : TRÉSORERIE ---------- */
  Widget _carte(String titre, int valeur, Color couleur) {
    return Card(
      color: couleur.withOpacity(0.1),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Text(titre, style: TextStyle(fontSize: 12, color: couleur, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text("${valeur.toString()} F", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: couleur)),
          ],
        ),
      ),
    );
  }

  Widget ongletTresorerie() {
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        const Text("🏦 Trésorerie du groupe", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 1.6,
          children: [
            _carte("Cotisations versées", totalCotisations(), const Color(0xFF1E7D4F)),
            _carte("Autres entrées", totalParType("Entrée"), const Color(0xFF1E7D4F)),
            _carte("Dépenses + Entraide + Inv.", totalParType("Dépense") + totalParType("Entraide") + totalParType("Investissement"), const Color(0xFFC0392B)),
            _carte("SOLDE DISPONIBLE", solde(), solde() >= 0 ? const Color(0xFF1E7D4F) : const Color(0xFFC0392B)),
          ],
        ),
        const Divider(height: 30),
        const Text("💸 Dernières opérations", style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        for (final f in flux.reversed.take(15))
          ListTile(
            dense: true,
            title: Text("${f["type"]} — ${f["libelle"]}", style: const TextStyle(fontSize: 13)),
            subtitle: Text("${formatDateFR(f["date"])} · ${f["membre"]}", style: const TextStyle(fontSize: 11)),
            trailing: Text("${SORTIES.contains(f["type"]) ? "−" : "+"}${f["montant"]} F",
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          ),
      ],
    );
  }
}
