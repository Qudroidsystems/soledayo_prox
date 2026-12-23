import 'dart:convert';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/account.dart';
import '../controllers/presenter.dart';
import '../data/models.dart';
import 'activity_log.dart';
import 'card_painter.dart';

/// A bank account people can give to.
class GivingAccount {
  GivingAccount({this.label = 'Tithes & offering', this.bank = '', this.name = '', this.number = '', this.sortCode = ''});

  String label;
  String bank;
  String name;
  String number;

  /// Sort code / routing number / SWIFT, where needed.
  String sortCode;

  bool get filled => bank.trim().isNotEmpty || number.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {'l': label, 'b': bank, 'n': name, 'no': number, 's': sortCode};

  factory GivingAccount.fromJson(Map j) =>
      GivingAccount(label: '${j['l'] ?? ''}', bank: '${j['b'] ?? ''}', name: '${j['n'] ?? ''}', number: '${j['no'] ?? ''}', sortCode: '${j['s'] ?? ''}');
}

/// The giving slide: bank details and a QR code for a payment link (Paystack, Flutterwave, PayPal,
/// the church website…), drawn as one picture so it looks the same on every screen and on the stream.
class Giving extends GetxService {
  static Giving get to => Get.isRegistered<Giving>() ? Get.find() : Get.put(Giving(), permanent: true);

  static final _box = GetStorage();

  final RxString title = 'Give to God\'s work'.obs;
  final RxString message = 'Scan the code with your phone camera to give online, or transfer to the account below.'.obs;
  final RxString link = ''.obs;
  final RxString qrCaption = 'Scan to give'.obs;
  final RxList<GivingAccount> accounts = <GivingAccount>[GivingAccount()].obs;
  final RxInt scheme = 3.obs;
  final RxString verse = '"God loves a cheerful giver." 2 Corinthians 9:7'.obs;

  /// The last slide drawn (media name), for the preview.
  final RxString lastCard = ''.obs;
  bool _loaded = false;

  Giving load() {
    if (_loaded) return this;
    _loaded = true;
    try {
      final raw = _box.read<String>('giving_v1');
      if (raw != null) importJson(jsonDecode(raw) as Map, save: false);
    } catch (_) {}
    return this;
  }

  Map<String, dynamic> toJson() => {
        'title': title.value,
        'msg': message.value,
        'link': link.value,
        'cap': qrCaption.value,
        'acc': [for (final a in accounts) a.toJson()],
        'scheme': scheme.value,
        'verse': verse.value,
      };

  void importJson(Map j, {bool save = true}) {
    title.value = '${j['title'] ?? title.value}';
    message.value = '${j['msg'] ?? message.value}';
    link.value = '${j['link'] ?? ''}';
    qrCaption.value = '${j['cap'] ?? qrCaption.value}';
    final acc = [for (final a in (j['acc'] as List? ?? const [])) GivingAccount.fromJson(a as Map)];
    accounts.assignAll(acc.isEmpty ? [GivingAccount()] : acc);
    scheme.value = (j['scheme'] as num?)?.toInt() ?? scheme.value;
    verse.value = '${j['verse'] ?? verse.value}';
    if (save) this.save();
  }

  void save() => _box.write('giving_v1', jsonEncode(toJson()));

  bool get allowed => !Get.isRegistered<Account>() || Account.to.can('giving.show');

  CardSpec spec() {
    final rows = <(String, String)>[];
    for (final a in accounts.where((a) => a.filled).take(2)) {
      if (accounts.where((x) => x.filled).length > 1 && a.label.trim().isNotEmpty) rows.add(('', a.label.trim()));
      if (a.bank.trim().isNotEmpty) rows.add(('Bank', a.bank.trim()));
      if (a.name.trim().isNotEmpty) rows.add(('Account name', a.name.trim()));
      if (a.number.trim().isNotEmpty) rows.add(('Account number', a.number.trim()));
      if (a.sortCode.trim().isNotEmpty) rows.add(('Sort / SWIFT', a.sortCode.trim()));
    }
    return CardSpec(
      kicker: 'Giving',
      title: title.value,
      body: message.value,
      rows: rows,
      qrData: link.value.trim(),
      qrCaption: link.value.trim().isEmpty ? '' : qrCaption.value,
      scheme: scheme.value,
      footer: verse.value,
    );
  }

  /// Draws the slide. Returns the media name.
  Future<String> draw() async {
    final rel = await CardPainter.save(spec(), 'giving');
    await CardPainter.tidy('giving', keep: rel);
    lastCard.value = rel;
    return rel;
  }

  /// Puts the giving slide on the screens (or in preview). Returns an error message or null.
  Future<String?> show({bool live = true}) async {
    if (!allowed) return 'Your role does not allow showing the giving slide.';
    if (link.value.trim().isEmpty && !accounts.any((a) => a.filled)) return 'Add a payment link or bank details first.';
    save();
    final rel = await draw();
    final item = ScheduleItem.media(name: 'Giving', file: rel, type: 'image');
    final p = Presenter.to;
    if (live) {
      p.goLive(item, 0);
      ActivityLog.to.add('giving', 'Showed the giving slide');
    } else {
      p.showing.value = item;
      p.showingIndex.value = -1;
      p.refreshScreens();
    }
    return null;
  }

  /// Adds the giving slide to the service schedule.
  Future<void> addToSchedule() async {
    save();
    final rel = await CardPainter.save(spec(), 'giving_saved'); // kept: the schedule may be saved and opened again
    Presenter.to.addToSchedule(ScheduleItem.media(name: 'Giving', file: rel, type: 'image'));
  }
}
