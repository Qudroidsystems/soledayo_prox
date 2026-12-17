import 'dart:convert';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import '../data/models.dart';
import 'library_db.dart';

/// A service skeleton to start from each week ("Sunday Service": welcome slides, the opening prayer,
/// three worship songs, the offering video, the announcements…).
class ServiceTemplate {
  ServiceTemplate({required this.name, required this.items});

  final String name;
  final List<ScheduleItem> items;

  Map<String, dynamic> toJson() => {'name': name, 'items': [for (final i in items) i.toJson()]};

  static ServiceTemplate fromJson(Map<String, dynamic> j) => ServiceTemplate(
        name: '${j['name'] ?? 'Service'}',
        items: [for (final i in (j['items'] as List? ?? const [])) ScheduleItem.fromJson(Map<String, dynamic>.from(i as Map))],
      );
}

/// Service templates: save the schedule as a template, and start a new service from one
/// (named with the template and today's date, e.g. "Sunday Service · 14 Dec").
class ServiceTemplates extends GetxService {
  static ServiceTemplates get to => Get.isRegistered<ServiceTemplates>() ? Get.find() : Get.put(ServiceTemplates()..load(), permanent: true);

  static const _key = 'service_templates_v1';
  static final GetStorage _box = GetStorage();

  final RxList<ServiceTemplate> templates = <ServiceTemplate>[].obs;

  void load() {
    try {
      final raw = _box.read<String>(_key);
      if (raw == null) return;
      templates.assignAll([for (final t in (jsonDecode(raw) as List)) ServiceTemplate.fromJson(Map<String, dynamic>.from(t as Map))]);
    } catch (_) {}
  }

  void _save() => _box.write(_key, jsonEncode([for (final t in templates) t.toJson()]));

  /// Keeps the schedule as it is now as template [name] (replacing one of that name).
  void saveCurrent(String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    final t = ServiceTemplate(name: n, items: [for (final i in Presenter.to.schedule) i.copyWith()]);
    final i = templates.indexWhere((x) => x.name.toLowerCase() == n.toLowerCase());
    if (i >= 0) {
      templates[i] = t;
    } else {
      templates.add(t);
    }
    _save();
    Presenter.to.say('Template saved: $n (${t.items.length} items)');
  }

  void delete(ServiceTemplate t) {
    templates.remove(t);
    _save();
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// A new schedule from [t], with fresh items, named for today.
  void start(ServiceTemplate t) {
    final now = DateTime.now();
    Presenter.to.openSchedule(SavedSchedule(
      id: -1,
      name: '${t.name} · ${now.day} ${_months[now.month - 1]}',
      items: [for (final i in t.items) i.copyWith(id: ScheduleItem.newId())],
      updatedAt: now,
    ));
  }
}
