import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

class _Language {
  final String name;
  final String code;
  final Map<String, String> phrases;
  const _Language(this.name, this.code, this.phrases);
}

final _languages = <_Language>[
  _Language('Hindi', 'hi', {
    'Hello': 'Namaste',
    'Thank you': 'Dhanyavaad',
    'Yes': 'Haan',
    'No': 'Nahi',
    'Please': 'Kripya',
    'Excuse me': 'Maaf kijiye',
    'Sorry': 'Maaf kijiye',
    'How much?': 'Kitna?',
    'Where is the bathroom?': 'Bathroom kahan hai?',
    'I need help': 'Mujhe madad chahiye',
    'I don\'t understand': 'Mujhe samajh nahi aaya',
    'Water': 'Paani',
    'Food': 'Khana',
    'Airport': 'Havaai adda',
    'Hotel': 'Hotel',
    'Taxi': 'Taxi',
    'Left': 'Baayein',
    'Right': 'Daayein',
    'How far?': 'Kitni door?',
    'Emergency': 'Aapaat sthiti',
  }),
  _Language('Japanese', 'ja', {
    'Hello': 'Konnichiwa',
    'Thank you': 'Arigatou gozaimasu',
    'Yes': 'Hai',
    'No': 'Iie',
    'Please': 'Onegaishimasu',
    'Excuse me': 'Sumimasen',
    'Sorry': 'Gomen nasai',
    'How much?': 'Ikura desu ka?',
    'Where is the bathroom?': 'Toire wa doko desu ka?',
    'I need help': 'Tasukete kudasai',
    'I don\'t understand': 'Wakarimasen',
    'Water': 'Mizu',
    'Food': 'Tabemono',
    'Airport': 'Kuukou',
    'Hotel': 'Hoteru',
    'Taxi': 'Takushii',
    'Left': 'Hidari',
    'Right': 'Migi',
    'How far?': 'Dono kurai tooi desu ka?',
    'Emergency': 'Kinkyuu',
  }),
  _Language('French', 'fr', {
    'Hello': 'Bonjour',
    'Thank you': 'Merci',
    'Yes': 'Oui',
    'No': 'Non',
    'Please': 'S\'il vous plait',
    'Excuse me': 'Excusez-moi',
    'Sorry': 'Desolee',
    'How much?': 'Combien?',
    'Where is the bathroom?': 'Ou sont les toilettes?',
    'I need help': 'J\'ai besoin d\'aide',
    'I don\'t understand': 'Je ne comprends pas',
    'Water': 'Eau',
    'Food': 'Nourriture',
    'Airport': 'Aeroport',
    'Hotel': 'Hotel',
    'Taxi': 'Taxi',
    'Left': 'Gauche',
    'Right': 'Droite',
    'How far?': 'C\'est loin?',
    'Emergency': 'Urgence',
  }),
  _Language('Spanish', 'es', {
    'Hello': 'Hola',
    'Thank you': 'Gracias',
    'Yes': 'Si',
    'No': 'No',
    'Please': 'Por favor',
    'Excuse me': 'Disculpe',
    'Sorry': 'Lo siento',
    'How much?': 'Cuanto cuesta?',
    'Where is the bathroom?': 'Donde esta el bano?',
    'I need help': 'Necesito ayuda',
    'I don\'t understand': 'No entiendo',
    'Water': 'Agua',
    'Food': 'Comida',
    'Airport': 'Aeropuerto',
    'Hotel': 'Hotel',
    'Taxi': 'Taxi',
    'Left': 'Izquierda',
    'Right': 'Derecha',
    'How far?': 'Que tan lejos?',
    'Emergency': 'Emergencia',
  }),
  _Language('Arabic', 'ar', {
    'Hello': 'Marhaba',
    'Thank you': 'Shukran',
    'Yes': 'Na\'am',
    'No': 'La',
    'Please': 'Min fadlak',
    'Excuse me': 'Afwan',
    'Sorry': 'Aasif',
    'How much?': 'Bikam?',
    'Where is the bathroom?': 'Ayna al-hammam?',
    'I need help': 'Ahtaj musaa\'ada',
    'I don\'t understand': 'La afham',
    'Water': 'Maa\'',
    'Food': 'Ta\'aam',
    'Airport': 'Mataar',
    'Hotel': 'Funduq',
    'Taxi': 'Taxi',
    'Left': 'Yasaar',
    'Right': 'Yameen',
    'How far?': 'Kam tabud?',
    'Emergency': 'Tawaari\'',
  }),
  _Language('Mandarin', 'zh', {
    'Hello': 'Ni hao',
    'Thank you': 'Xie xie',
    'Yes': 'Shi',
    'No': 'Bu shi',
    'Please': 'Qing',
    'Excuse me': 'Dui bu qi',
    'Sorry': 'Bao qian',
    'How much?': 'Duo shao qian?',
    'Where is the bathroom?': 'Cesuo zai nali?',
    'I need help': 'Wo xuyao bangzhu',
    'I don\'t understand': 'Wo ting bu dong',
    'Water': 'Shui',
    'Food': 'Shiwu',
    'Airport': 'Jichang',
    'Hotel': 'Jiudian',
    'Taxi': 'Chuzuche',
    'Left': 'Zuo',
    'Right': 'You',
    'How far?': 'You duo yuan?',
    'Emergency': 'Jinji qingkuang',
  }),
  _Language('German', 'de', {
    'Hello': 'Hallo',
    'Thank you': 'Danke',
    'Yes': 'Ja',
    'No': 'Nein',
    'Please': 'Bitte',
    'Excuse me': 'Entschuldigung',
    'Sorry': 'Es tut mir leid',
    'How much?': 'Wie viel kostet das?',
    'Where is the bathroom?': 'Wo ist die Toilette?',
    'I need help': 'Ich brauche Hilfe',
    'I don\'t understand': 'Ich verstehe nicht',
    'Water': 'Wasser',
    'Food': 'Essen',
    'Airport': 'Flughafen',
    'Hotel': 'Hotel',
    'Taxi': 'Taxi',
    'Left': 'Links',
    'Right': 'Rechts',
    'How far?': 'Wie weit?',
    'Emergency': 'Notfall',
  }),
  _Language('Thai', 'th', {
    'Hello': 'Sawasdee',
    'Thank you': 'Khob khun',
    'Yes': 'Chai',
    'No': 'Mai chai',
    'Please': 'Karuna',
    'Excuse me': 'Kho thot',
    'Sorry': 'Kho thot',
    'How much?': 'Tao rai?',
    'Where is the bathroom?': 'Hong nam yoo tee nai?',
    'I need help': 'Chuay duay',
    'I don\'t understand': 'Mai khao jai',
    'Water': 'Nam',
    'Food': 'Aahaan',
    'Airport': 'Sanam bin',
    'Hotel': 'Rong raem',
    'Taxi': 'Taxi',
    'Left': 'Saai',
    'Right': 'Kwaa',
    'How far?': 'Klai mai?',
    'Emergency': 'Chuk chern',
  }),
];

class PhrasebookPage extends StatefulWidget {
  const PhrasebookPage({super.key});

  @override
  State<PhrasebookPage> createState() => _PhrasebookPageState();
}

class _PhrasebookPageState extends State<PhrasebookPage> {
  int _langIndex = 0;
  String _search = '';

  _Language get _lang => _languages[_langIndex];

  List<MapEntry<String, String>> get _filtered {
    final entries = _lang.phrases.entries.toList();
    if (_search.isEmpty) return entries;
    final q = _search.toLowerCase();
    return entries.where((e) =>
      e.key.toLowerCase().contains(q) || e.value.toLowerCase().contains(q)
    ).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Travel phrasebook'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SizedBox(
                height: 42,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _languages.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final l = _languages[i];
                    final sel = i == _langIndex;
                    return ChoiceChip(
                      label: Text(l.name),
                      selected: sel,
                      onSelected: (_) => setState(() => _langIndex = i),
                      selectedColor: AeroColors.sky500,
                      labelStyle: TextStyle(fontSize: 12, color: sel ? AeroColors.navy900 : AeroColors.textSecondary),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Search phrases',
                  prefixIcon: Icon(Icons.search, size: 20),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                itemCount: _filtered.length,
                itemBuilder: (_, i) {
                  final e = _filtered[i];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(
                      gradient: AeroColors.cardGradient,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AeroColors.navy600, width: 0.5),
                    ),
                    child: ListTile(
                      dense: true,
                      title: Text(e.key, style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                      subtitle: Text(e.value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AeroColors.sky400)),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy, size: 16, color: AeroColors.textTertiary),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: e.value));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Copied: ${e.value}'), duration: const Duration(seconds: 1)),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
