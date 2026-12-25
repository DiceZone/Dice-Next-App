import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../api/core_api_client.dart';
import '../../l10n/app_localizations.dart';
import '../../layout/app_shell.dart';
import '../../skin/skin_theme.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/overflow_text.dart';
import '../../widgets/v2_ui.dart';
import '../../widgets/studio_drilldown.dart';
import '../data/qq_material_library.dart';
import 'ai_config_codec.dart';
import 'modules_rules_decks_pages.dart';

// ============================================================================
// Pure Codec, Validation & Draft Store for QQ Official Bot 2.0
// ============================================================================

const List<String> kQqPanelScopes = ['group', 'c2c', 'channel', 'dm'];

/// Unwraps platform_data / data envelope returned by `/api/adapters/{id}/qq-official-actions`.
/// Throws [FormatException] instead of turning malformed payloads into empty drafts.
Map<String, dynamic> qqOfficialPlatformData(dynamic raw) {
  if (raw is! Map) {
    throw const FormatException('invalid_response');
  }
  final root = Map<String, dynamic>.from(raw);
  if (root['platform_data'] is Map) {
    return Map<String, dynamic>.from(root['platform_data'] as Map);
  }
  const topKeys = {'menu', 'panel_id', 'records', 'version', 'images'};
  final hasDirectKey = topKeys.any(root.containsKey);
  if (!hasDirectKey && root['data'] is Map && (root['data'] as Map).isNotEmpty) {
    return Map<String, dynamic>.from(root['data'] as Map);
  }
  return root;
}

/// QQ counts CJK/full-width characters, wide kana, and emoji as 2 display units.
int qqTextWidth(String value) {
  var width = 0;
  for (final cp in value.runes) {
    final wide = cp >= 0x1100 &&
        (cp <= 0x115f ||
            cp == 0x2329 ||
            cp == 0x232a ||
            (cp >= 0x2e80 && cp <= 0xa4cf) ||
            (cp >= 0xac00 && cp <= 0xd7a3) ||
            (cp >= 0xf900 && cp <= 0xfaff) ||
            (cp >= 0xfe10 && cp <= 0xfe6f) ||
            (cp >= 0xff00 && cp <= 0xff60) ||
            (cp >= 0xffe0 && cp <= 0xffe6) ||
            (cp >= 0x1f300 && cp <= 0x1faff) ||
            cp >= 0x20000);
    width += wide ? 2 : 1;
  }
  return width;
}

bool isValidQqHttpsUrl(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  return uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

/// Canonical deterministic JSON fingerprint for conflict detection.
String qqFingerprint(dynamic value) {
  dynamic stable(dynamic v) {
    if (v is List) return v.map(stable).toList();
    if (v is Map) {
      final keys = v.keys.map((e) => '$e').toList()..sort();
      return <String, dynamic>{for (final k in keys) k: stable(v[k])};
    }
    return v;
  }

  return jsonEncode(stable(value));
}

int? _readVersion(dynamic value) {
  if (value is int && value >= 0) return value;
  if (value is num && value == value.toInt() && value >= 0) {
    return value.toInt();
  }
  return null;
}

class QqMenuItemDraft {
  QqMenuItemDraft({
    required this.name,
    required this.type,
    this.message = '',
    this.link = '',
    this.switchId = '',
    this.switchDefault = false,
    List<QqMenuItemDraft>? children,
    Map<String, dynamic>? source,
  })  : children = children ?? <QqMenuItemDraft>[],
        source = source ?? <String, dynamic>{};

  String name;
  String type;
  String message;
  String link;
  String switchId;
  bool switchDefault;
  List<QqMenuItemDraft> children;
  Map<String, dynamic> source;

  QqMenuItemDraft copy() => QqMenuItemDraft(
        name: name,
        type: type,
        message: message,
        link: link,
        switchId: switchId,
        switchDefault: switchDefault,
        children: children.map((c) => c.copy()).toList(),
        source: aiDeepCopyMap(source),
      );
}

class QqMenuDraft {
  QqMenuDraft({
    required this.items,
    Map<String, dynamic>? source,
    this.version,
  }) : source = source ?? <String, dynamic>{};

  List<QqMenuItemDraft> items;
  Map<String, dynamic> source;
  int? version;

  QqMenuDraft copy() => QqMenuDraft(
        items: items.map((e) => e.copy()).toList(),
        source: aiDeepCopyMap(source),
        version: version,
      );
}

QqMenuItemDraft _parseMenuItem(dynamic raw, int depth) {
  if (raw is! Map || raw.isEmpty || depth > 1) {
    throw const FormatException('invalid_response');
  }
  final source = aiDeepCopyMap(raw);
  final rawSubs = source['sub_menu_items'];
  if (rawSubs != null && rawSubs is! List) {
    throw const FormatException('invalid_response');
  }
  final sw = source['switch'] is Map
      ? Map<String, dynamic>.from(source['switch'] as Map)
      : const <String, dynamic>{};
  for (final k in const ['name', 'type', 'send_message', 'link']) {
    if (source[k] != null && source[k] is! String) {
      throw const FormatException('invalid_response');
    }
  }
  if (sw['default'] != null && sw['default'] is! bool) {
    throw const FormatException('invalid_response');
  }
  return QqMenuItemDraft(
    name: '${source['name'] ?? ''}',
    type: '${source['type'] ?? ''}',
    message: '${source['send_message'] ?? ''}',
    link: '${source['link'] ?? ''}',
    switchId: '${sw['switch_id'] ?? ''}',
    switchDefault: sw['default'] == true,
    children: rawSubs is List
        ? rawSubs.map((c) => _parseMenuItem(c, depth + 1)).toList()
        : <QqMenuItemDraft>[],
    source: source,
  );
}

QqMenuDraft parseQqMenu(dynamic raw) {
  final data = qqOfficialPlatformData(raw);
  if (!data.containsKey('menu') &&
      data.keys.any((k) => k != 'version')) {
    throw const FormatException('invalid_response');
  }
  final rawMenu = data['menu'];
  if (rawMenu != null && rawMenu is! Map) {
    throw const FormatException('invalid_response');
  }
  final source = rawMenu is Map
      ? aiDeepCopyMap(rawMenu)
      : <String, dynamic>{};
  final rawItems = source['items'];
  if (rawItems != null && rawItems is! List) {
    throw const FormatException('invalid_response');
  }
  return QqMenuDraft(
    source: source,
    version: _readVersion(data['version']),
    items: rawItems is List
        ? rawItems.map((e) => _parseMenuItem(e, 0)).toList()
        : <QqMenuItemDraft>[],
  );
}

Map<String, dynamic> serializeQqMenuItem(QqMenuItemDraft item) {
  final out = aiDeepCopyMap(item.source);
  out['name'] = item.name;
  out['type'] = item.type;
  const knownTypes = {'send_message', 'link', 'switch', 'menu'};
  if (knownTypes.contains(item.type)) {
    out.remove('send_message');
    out.remove('link');
    out.remove('switch');
    out.remove('sub_menu_items');
    switch (item.type) {
      case 'send_message':
        out['send_message'] = item.message;
      case 'link':
        out['link'] = item.link;
      case 'switch':
        final baseSwitch = item.source['switch'] is Map
            ? aiDeepCopyMap(item.source['switch'] as Map)
            : <String, dynamic>{};
        baseSwitch['switch_id'] = item.switchId;
        baseSwitch['default'] = item.switchDefault;
        out['switch'] = baseSwitch;
      case 'menu':
        out['sub_menu_items'] =
            item.children.map(serializeQqMenuItem).toList();
    }
  }
  return out;
}

Map<String, dynamic> serializeQqMenu(QqMenuDraft draft) {
  final menu = aiDeepCopyMap(draft.source);
  menu['items'] = draft.items.map(serializeQqMenuItem).toList();
  return {'menu': menu};
}

List<String> validateQqMenu(QqMenuDraft draft) {
  final issues = <String>[];
  final switches = <String>{};
  if (draft.items.length > 10) {
    issues.add(appTr('qq_editor.errors_items_limit', {'max': '10'}));
  }
  void visit(List<QqMenuItemDraft> items, [String parent = '']) {
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final path = parent.isEmpty ? '${i + 1}' : '$parent.${i + 1}';
      final maxW = parent.isEmpty ? 10 : 14;
      if (item.name.trim().isEmpty) {
        issues.add(appTr('qq_editor.errors_name_required', {'path': path}));
      } else if (qqTextWidth(item.name) > maxW) {
        issues.add(appTr('qq_editor.errors_text_limit', {'path': path, 'max': '$maxW'}));
      }
      final allowed = parent.isEmpty
          ? const {'send_message', 'link', 'menu', 'switch'}
          : const {'send_message', 'link'};
      if (!allowed.contains(item.type)) {
        issues.add(appTr('qq_editor.errors_type_invalid', {'path': path}));
      }
      if (item.type == 'send_message' && item.message.trim().isEmpty) {
        issues.add(appTr('qq_editor.errors_message_required', {'path': path}));
      }
      if (item.type == 'link' && !isValidQqHttpsUrl(item.link)) {
        issues.add(appTr('qq_editor.errors_https_required', {'path': path}));
      }
      if (item.type == 'menu') {
        if (item.children.isEmpty || item.children.length > 5) {
          issues.add(appTr('qq_editor.errors_children_limit', {'path': path, 'max': '5'}));
        }
        visit(item.children, path);
      }
      if (item.type == 'switch') {
        if (item.switchId.trim().isEmpty ||
            RegExp(r'[\s=]').hasMatch(item.switchId)) {
          issues.add(appTr('qq_editor.errors_switch_required', {'path': path}));
        } else if (!switches.add(item.switchId)) {
          issues.add(appTr('qq_editor.errors_switch_duplicate', {'path': path}));
        }
      }
    }
  }

  visit(draft.items);
  return issues;
}

class QqPanelItemDraft {
  QqPanelItemDraft({
    required this.name,
    required this.desc,
    this.type = 'command',
    this.link = '',
    this.onlyAdmin = false,
    Map<String, dynamic>? source,
  }) : source = source ?? <String, dynamic>{};

  String name;
  String desc;
  String type;
  String link;
  bool onlyAdmin;
  Map<String, dynamic> source;

  QqPanelItemDraft copy() => QqPanelItemDraft(
        name: name,
        desc: desc,
        type: type,
        link: link,
        onlyAdmin: onlyAdmin,
        source: aiDeepCopyMap(source),
      );
}

class QqPanelDraft {
  QqPanelDraft({
    this.id = '',
    required this.scope,
    this.targetType = 'all',
    this.remark = '',
    List<QqPanelItemDraft>? items,
    List<String>? targets,
    Map<String, dynamic>? source,
    this.version,
  })  : items = items ?? <QqPanelItemDraft>[],
        targets = targets ?? <String>[],
        source = source ?? <String, dynamic>{};

  String id;
  String scope;
  String targetType;
  String remark;
  List<QqPanelItemDraft> items;
  List<String> targets;
  Map<String, dynamic> source;
  int? version;

  QqPanelDraft copy() => QqPanelDraft(
        id: id,
        scope: scope,
        targetType: targetType,
        remark: remark,
        items: items.map((e) => e.copy()).toList(),
        targets: List<String>.from(targets),
        source: aiDeepCopyMap(source),
        version: version,
      );
}

QqPanelDraft parseQqPanel(dynamic raw) {
  final data = qqOfficialPlatformData(raw);
  final id = '${data['panel_id'] ?? ''}';
  final scope = '${data['scope'] ?? ''}';
  final targetType = '${data['target_type'] ?? ''}';
  final rawPanel = data['panel'];
  if (id.isEmpty ||
      !kQqPanelScopes.contains(scope) ||
      (targetType != 'all' && targetType != 'specific') ||
      rawPanel is! Map) {
    throw const FormatException('invalid_response');
  }
  final panel = aiDeepCopyMap(rawPanel);
  final rawItems = panel['items'] ?? const [];
  if (rawItems is! List) {
    throw const FormatException('invalid_response');
  }
  final rawTargets =
      scope == 'group' ? data['group_openids'] : data['user_openids'];
  if (rawTargets != null && rawTargets is! List) {
    throw const FormatException('invalid_response');
  }
  final parsedItems = <QqPanelItemDraft>[];
  for (final entry in rawItems) {
    if (entry is! Map || entry.isEmpty) {
      throw const FormatException('invalid_response');
    }
    final src = aiDeepCopyMap(entry);
    parsedItems.add(QqPanelItemDraft(
      name: '${src['name'] ?? ''}',
      desc: '${src['desc'] ?? ''}',
      type: '${src['type'] ?? 'command'}',
      link: '${src['link'] ?? ''}',
      onlyAdmin: src['only_admin'] == true,
      source: src,
    ));
  }
  return QqPanelDraft(
    id: id,
    scope: scope,
    targetType: targetType,
    remark: '${panel['remark'] ?? ''}',
    items: parsedItems,
    targets: rawTargets is List
        ? rawTargets.map((e) => '$e').where((e) => e.isNotEmpty).toList()
        : <String>[],
    source: panel,
    version: _readVersion(data['version']) ?? _readVersion(panel['version']),
  );
}

({List<QqPanelDraft> records, String nextCursor}) parseQqPanelList(dynamic raw) {
  final data = qqOfficialPlatformData(raw);
  final rawRecords = data['records'];
  if (rawRecords is! List) {
    throw const FormatException('invalid_response');
  }
  final next = data['is_end'] == true ? '' : '${data['next_cursor'] ?? ''}';
  return (
    records: rawRecords.map(parseQqPanel).toList(),
    nextCursor: next,
  );
}

Map<String, dynamic> serializeQqPanelBody(QqPanelDraft draft, {bool? create}) {
  final isCreate = create ?? draft.id.isEmpty;
  final panel = aiDeepCopyMap(draft.source);
  panel.remove('version');
  panel['remark'] = draft.remark;
  panel['items'] = draft.items.map((item) {
    final out = aiDeepCopyMap(item.source);
    out['type'] = item.type;
    out['name'] = item.name;
    out['desc'] = item.desc;
    out['only_admin'] = item.onlyAdmin;
    out.remove('link');
    if (item.type == 'link') out['link'] = item.link;
    return out;
  }).toList();
  if (!isCreate) return {'panel': panel};
  final body = <String, dynamic>{
    'scope': draft.scope,
    'target_type': draft.targetType,
    'panel': panel,
  };
  if (draft.targetType == 'specific') {
    body[draft.scope == 'group' ? 'group_openids' : 'user_openids'] =
        List<String>.from(draft.targets);
  }
  return body;
}

List<String> parseQqTargets(String input) {
  final seen = <String>{};
  final out = <String>[];
  for (final part in input.split(RegExp(r'[\s,，;；]+'))) {
    final t = part.trim();
    if (t.isNotEmpty && seen.add(t)) out.add(t);
  }
  return out;
}

Map<String, dynamic> buildQqPanelTargetParams({
  required String panelId,
  required String scope,
  required String targetType,
  required String op,
  required List<String> targets,
}) {
  if (panelId.isEmpty ||
      targetType != 'specific' ||
      (scope != 'group' && scope != 'c2c') ||
      (op != 'add' && op != 'del') ||
      targets.isEmpty ||
      targets.length > 20 ||
      targets.any((id) => id.trim().isEmpty || id.length > 4096)) {
    throw const FormatException('invalid_targets');
  }
  return {
    'panelId': panelId,
    'op': op,
    scope == 'group' ? 'groupOpenIds' : 'userOpenIds': targets,
  };
}

List<String> validateQqPanel(QqPanelDraft draft) {
  final issues = <String>[];
  if (!kQqPanelScopes.contains(draft.scope) ||
      (draft.scope != 'group' &&
          draft.scope != 'c2c' &&
          draft.targetType != 'all')) {
    issues.add(appTr('qq_editor.errors_scope_invalid'));
  }
  if (draft.items.length > 20) {
    issues.add(appTr('qq_editor.errors_items_limit', {'max': '20'}));
  }
  if (draft.remark.runes.length > 255) {
    issues.add(appTr('qq_editor.errors_remark_limit', {'max': '255'}));
  }
  if (draft.id.isEmpty &&
      draft.targetType == 'specific' &&
      (draft.targets.isEmpty || draft.targets.length > 20)) {
    issues.add(appTr('qq_editor.errors_targets_limit', {'max': '20'}));
  }
  for (var i = 0; i < draft.items.length; i++) {
    final item = draft.items[i];
    final path = '${i + 1}';
    if (item.name.trim().isEmpty) {
      issues.add(appTr('qq_editor.errors_name_required', {'path': path}));
    }
    if (qqTextWidth(item.name) > 14 || qqTextWidth(item.desc) > 30) {
      issues.add(appTr('qq_editor.errors_panel_text_limit', {'path': path}));
    }
    if (item.type != 'command' && item.type != 'link') {
      issues.add(appTr('qq_editor.errors_type_invalid', {'path': path}));
    }
    if (item.type == 'link' && !isValidQqHttpsUrl(item.link)) {
      issues.add(appTr('qq_editor.errors_https_required', {'path': path}));
    }
  }
  return issues;
}

class QqCardComposerDraft {
  QqCardComposerDraft({
    this.mode = 'card',
    this.scope = 'group',
    this.target = '',
    this.title = '',
    this.description = '',
    this.url = '',
    this.picUrl = '',
    this.markdown = '',
    this.suggestions = '',
    this.replyMsgId = '',
    this.msgSeq = 1,
  });

  String mode; // 'card' | 'markdown' | 'text'
  String scope; // 'group' | 'c2c'
  String target;
  String title;
  String description;
  String url;
  String picUrl;
  String markdown;
  String suggestions;

  bool get supportsSuggestions => scope == 'c2c' && (mode == 'text' || mode == 'markdown');
  List<String> get prompts => supportsSuggestions
      ? suggestions.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
      : const [];

  String replyMsgId;
  int msgSeq;

  QqCardComposerDraft copy() => QqCardComposerDraft(
        mode: mode,
        scope: scope,
        target: target,
        title: title,
        description: description,
        url: url,
        picUrl: picUrl,
        markdown: markdown,
        suggestions: suggestions,
        replyMsgId: replyMsgId,
        msgSeq: msgSeq,
      );
}

List<String> validateQqCardDraft(QqCardComposerDraft draft) {
  final issues = <String>[];
  if (draft.target.trim().isEmpty) {
    issues.add(appTr('app_native.qq_card.target_required'));
  }
  if (draft.mode == 'card') {
    final tLen = draft.title.runes.length;
    final dLen = draft.description.runes.length;
    if (tLen < 1 || tLen > 50) issues.add(appTr('app_native.qq_card.title_length', {'count': '$tLen'}));
    if (dLen < 1 || dLen > 200) issues.add(appTr('app_native.qq_card.desc_length', {'count': '$dLen'}));
    if (!isValidQqHttpsUrl(draft.url) || draft.url.length > 1024) {
      issues.add(appTr('app_native.qq_card.link_invalid'));
    }
    if (!isValidQqHttpsUrl(draft.picUrl) || draft.picUrl.length > 1024) {
      issues.add(appTr('app_native.qq_card.image_invalid'));
    }
  } else {
    if (draft.markdown.trim().isEmpty) {
      issues.add(appTr(draft.mode == 'text' ? 'qq_editor.plain_required' : 'app_native.qq_card.markdown_required'));
    }
    final prompts = draft.prompts;
    if (prompts.length > 3 || prompts.any((s) => s.runes.length > 20)) {
      issues.add(appTr('qq_editor.prompt_limit'));
    }
  }
  return issues;
}

Map<String, dynamic> buildQqSendMessageParams(QqCardComposerDraft draft) {
  final body = draft.mode == 'card'
      ? <String, dynamic>{
          'msg_type': 8,
          'card': {
            'type': 'tuwen',
            'content': {
              'title': draft.title,
              'description': draft.description,
              'url': draft.url.trim(),
              'pic_url': draft.picUrl.trim(),
            },
          },
        }
      : <String, dynamic>{
          'msg_type': draft.mode == 'text' ? 0 : 2,
          if (draft.mode == 'text') 'content': draft.markdown else 'markdown': {'content': draft.markdown},
        };
  final prompts = draft.prompts;
  if (prompts.isNotEmpty) {
    body['suggest_prompt'] = [for (final text in prompts) {'text': text}];
  }
  body['msg_seq'] = draft.msgSeq;
  if (draft.replyMsgId.trim().isNotEmpty) {
    body['msg_id'] = draft.replyMsgId.trim();
  }
  return {
    draft.scope == 'group' ? 'groupId' : 'userOpenId': draft.target.trim(),
    'body': body,
  };
}

/// Holds isolated per-account drafts across category/tab switches.
class QqAccountDraftStore {
  String selectedAdapterId = '';
  final Map<String, QqMenuDraft> menuDrafts = {};
  final Map<String, QqMenuDraft> menuBaselines = {};
  final Map<String, String> panelScopeByAdapter = {};
  final Map<String, QqPanelDraft> activePanelDrafts = {};
  final Map<String, QqPanelDraft> activePanelBaselines = {};
  final Map<String, QqCardComposerDraft> cardDrafts = {};

  QqCardComposerDraft cardDraftFor(String adapterId) =>
      cardDrafts.putIfAbsent(adapterId, () => QqCardComposerDraft());

  void clear() {
    selectedAdapterId = '';
    menuDrafts.clear();
    menuBaselines.clear();
    panelScopeByAdapter.clear();
    activePanelDrafts.clear();
    activePanelBaselines.clear();
    cardDrafts.clear();
  }
}

Future<dynamic> invokeQqOfficialAction(
  CoreApiClient api,
  String adapterId,
  String action, {
  Map<String, dynamic> params = const {},
  Duration? timeout,
}) {
  return api.postJson(
    '/api/adapters/${Uri.encodeComponent(adapterId)}/qq-official-actions',
    body: {'action': action, 'params': params},
    timeout: timeout ?? const Duration(seconds: 30),
  );
}

// ============================================================================
// Workspace Container: Account Picker + Section Switch (Menu / Panel / Card)
// ============================================================================

class QqOfficialWorkspaceView extends StatefulWidget {
  const QqOfficialWorkspaceView({
    super.key,
    required this.section, // 'qq_menu' | 'qq_panel' | 'qq_card'
    required this.adapters,
    required this.draftStore,
    this.materialController,
  });

  final String section;
  final List<Map<String, dynamic>> adapters;
  final QqAccountDraftStore draftStore;

  /// Upload/refresh for the `qq_materials` section live in the page's
  /// toolbar or title bar, so the page owns this controller.
  final QqMaterialController? materialController;

  @override
  State<QqOfficialWorkspaceView> createState() =>
      _QqOfficialWorkspaceViewState();
}

class _QqOfficialWorkspaceViewState extends State<QqOfficialWorkspaceView> {
  final QqMaterialController _ownMaterials = QqMaterialController();

  @override
  void dispose() {
    _ownMaterials.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _officialAdapters => widget.adapters
      .where((a) => '${a['type'] ?? ''}' == 'qq_official')
      .toList();

  Map<String, dynamic>? get _selectedAdapter {
    final list = _officialAdapters;
    if (list.isEmpty) return null;
    final currentId = widget.draftStore.selectedAdapterId;
    for (final a in list) {
      if ('${a['id'] ?? ''}' == currentId) return a;
    }
    widget.draftStore.selectedAdapterId = '${list.first['id'] ?? ''}';
    return list.first;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final list = _officialAdapters;
    final active = _selectedAdapter;

    if (list.isEmpty || active == null) {
      return StudioGroupedSection(
        title: context.tr('qq_editor.account'),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('qq_editor.no_account'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  context.tr('app_native.qq_bot.no_account_hint'),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.mutedForeground,
                  ),
                ),
                const SizedBox(height: 12),
                V2Button(
                  label: context.tr('app_native.qq_bot.go_adapters'),
                  icon: LucideIcons.plugZap,
                  variant: V2ButtonVariant.secondary,
                  onPressed: () =>
                      StudioShellScope.navigate(context, '/adapters'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final adapterId = '${active['id'] ?? ''}';
    final accountName = '${active['name'] ?? adapterId}';
    final connected = '${active['status'] ?? ''}' == 'connected';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('qq_editor.account'),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('qq-official-account-selector'),
                      initialValue: adapterId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(tokens.r(8)),
                        ),
                      ),
                      items: [
                        for (final a in list)
                          DropdownMenuItem(
                            value: '${a['id'] ?? ''}',
                            child: OverflowText(
                              '${a['name'] ?? a['id']} (${a['id']})',
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null || v == adapterId) return;
                        setState(() => widget.draftStore.selectedAdapterId = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  V2Badge(
                    label: context.tr(
                      connected
                          ? 'adapters.status_connected'
                          : 'adapters.status_disconnected',
                    ),
                    variant: connected
                        ? V2BadgeVariant.success
                        : V2BadgeVariant.warning,
                  ),
                ],
              ),
            ),
            if (!connected)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: Text(
                  context.tr('app_native.qq_bot.offline_warn'),
                  style: TextStyle(fontSize: 12, color: tokens.warning),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        switch (widget.section) {
          'qq_menu' => QqMenuEditorSection(
              key: ValueKey('qq-menu:$adapterId'),
              adapterId: adapterId,
              accountName: accountName,
              draftStore: widget.draftStore,
            ),
          'qq_panel' => QqPanelEditorSection(
              key: ValueKey('qq-panel:$adapterId'),
              adapterId: adapterId,
              accountName: accountName,
              draftStore: widget.draftStore,
            ),
          'qq_materials' => QqMaterialLibrary(
              key: ValueKey('qq-materials:$adapterId'),
              adapterId: adapterId,
              controller: widget.materialController ?? _ownMaterials,
            ),
          _ => QqCardComposerSection(
              key: ValueKey('qq-card:$adapterId'),
              adapterId: adapterId,
              accountName: accountName,
              draftStore: widget.draftStore,
            ),
        },
      ],
    );
  }
}

// ============================================================================
// 1. Global Custom Menu Editor (`qq_get_menu`, `qq_set_menu`)
// ============================================================================

class QqMenuEditorSection extends StatefulWidget {
  const QqMenuEditorSection({
    super.key,
    required this.adapterId,
    required this.accountName,
    required this.draftStore,
  });

  final String adapterId;
  final String accountName;
  final QqAccountDraftStore draftStore;

  @override
  State<QqMenuEditorSection> createState() => _QqMenuEditorSectionState();
}

class _QqMenuEditorSectionState extends State<QqMenuEditorSection> {
  bool _loading = false;
  bool _saving = false;
  String? _error;
  int _reqEpoch = 0;

  // Never cache a placeholder as a successful read. A real empty menu
  // has an account-specific baseline just like a populated menu.
  QqMenuDraft? get _draft => widget.draftStore.menuDrafts[widget.adapterId];
  QqMenuDraft? get _baseline => widget.draftStore.menuBaselines[widget.adapterId];
  bool get _ready => _draft != null && _baseline != null;

  @override
  void initState() {
    super.initState();
    if (!_ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMenu());
    }
  }

  Future<void> _loadMenu() async {
    if (!mounted || _loading || _saving) return;
    if (_ready &&
        qqFingerprint(serializeQqMenu(_draft!)) !=
            qqFingerprint(serializeQqMenu(_baseline!))) {
      final discard = await showConfirmDialog(
        context,
        title: context.tr('common.discard_title'),
        message: context.tr('app_native.ai_cfg.discard_desc'),
        confirmLabel: context.tr('common.discard_changes'),
        cancelLabel: context.tr('common.keep_editing'),
        destructive: true,
      );
      if (!mounted || !discard) return;
    }
    final api = context.read<AppState>().api;
    final adapterId = widget.adapterId;
    final epoch = ++_reqEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await invokeQqOfficialAction(api, adapterId, 'qq_get_menu');
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      final parsed = parseQqMenu(raw);
      widget.draftStore.menuDrafts[adapterId] = parsed;
      widget.draftStore.menuBaselines[adapterId] = parsed.copy();
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _saveMenu() async {
    final draft = _draft;
    final baseline = _baseline;
    if (_loading || _saving || draft == null || baseline == null) return;
    final issues = validateQqMenu(draft);
    if (issues.isNotEmpty) {
      setState(() => _error = issues.join('\n'));
      return;
    }
    final api = context.read<AppState>().api;
    final adapterId = widget.adapterId;
    final epoch = ++_reqEpoch;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final latestRaw =
          await invokeQqOfficialAction(api, adapterId, 'qq_get_menu');
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      final latest = parseQqMenu(latestRaw);
      final changed = latest.version != baseline.version ||
          qqFingerprint(serializeQqMenu(latest)) !=
              qqFingerprint(serializeQqMenu(baseline));
      if (changed) {
        setState(() => _saving = false);
        final reload = await showConfirmDialog(
          context,
          title: context.tr('app_native.ai_cfg.conflict_title'),
          message: context.tr('app_native.ai_cfg.conflict_desc'),
          confirmLabel: context.tr('common.reload'),
          cancelLabel: context.tr('common.keep_editing'),
        );
        if (reload && mounted) {
          widget.draftStore.menuDrafts[adapterId] = latest;
          widget.draftStore.menuBaselines[adapterId] = latest.copy();
          setState(() {});
        }
        return;
      }
      final body = serializeQqMenu(draft);
      await invokeQqOfficialAction(
        api,
        adapterId,
        'qq_set_menu',
        params: {'body': body},
      );
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      final refreshed =
          parseQqMenu(await invokeQqOfficialAction(api, adapterId, 'qq_get_menu'));
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      widget.draftStore.menuDrafts[adapterId] = refreshed;
      widget.draftStore.menuBaselines[adapterId] = refreshed.copy();
      setState(() => _saving = false);
      showExtToast(context, context.tr('app_native.qq_bot.saved'));
    } catch (e) {
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  Widget _buildItemEditor(
    QqMenuItemDraft item,
    int index,
    List<QqMenuItemDraft> list, {
    bool isChild = false,
  }) {
    final tokens = AppTokens.of(context);
    final allowedTypes = isChild
        ? const ['send_message', 'link']
        : const ['send_message', 'link', 'menu', 'switch'];
    final isUnknownType = !allowedTypes.contains(item.type);
    final maxWidth = isChild ? 14 : 10;

    String typeLabel(String t) => switch (t) {
          'send_message' =>
            context.tr('app_native.qq_bot.type_send_message'),
          'link' => context.tr('app_native.qq_bot.type_link'),
          'menu' => context.tr('app_native.qq_bot.type_menu'),
          'switch' => context.tr('qq_editor.switch'),
          _ => '${context.tr('app_native.qq_bot.type_unknown')} ($t)',
        };

    return Container(
      margin: EdgeInsets.only(bottom: 10, left: isChild ? 16 : 0),
      padding: const EdgeInsets.all(12),
      decoration: tokens.skinned(
        'card',
        BoxDecoration(
          color: tokens.card,
          borderRadius: BorderRadius.circular(tokens.r(10)),
          border: Border.all(color: tokens.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${isChild ? '↳ ' : ''}#${index + 1} ${item.name.isEmpty ? '—' : item.name} (${qqTextWidth(item.name)}/$maxWidth)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.arrowUp, size: 15),
                onPressed: index == 0
                    ? null
                    : () => setState(() {
                          final tmp = list[index - 1];
                          list[index - 1] = list[index];
                          list[index] = tmp;
                        }),
              ),
              IconButton(
                icon: const Icon(LucideIcons.arrowDown, size: 15),
                onPressed: index >= list.length - 1
                    ? null
                    : () => setState(() {
                          final tmp = list[index + 1];
                          list[index + 1] = list[index];
                          list[index] = tmp;
                        }),
              ),
              IconButton(
                icon: Icon(LucideIcons.trash2,
                    size: 15, color: tokens.destructive),
                onPressed: () => setState(() => list.removeAt(index)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextFormField(
            key: ValueKey('menu-name-${isChild ? 'c' : 'p'}-$index-${item.hashCode}'),
            initialValue: item.name,
            decoration: InputDecoration(
              labelText:
                  '${context.tr('common.display_name')} (${qqTextWidth(item.name)}/$maxWidth)',
            ),
            onChanged: (v) => setState(() => item.name = v),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: item.type,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.tr('qq_editor.action_type'),
            ),
            items: [
              for (final t in allowedTypes)
                DropdownMenuItem(value: t, child: Text(typeLabel(t))),
              if (isUnknownType)
                DropdownMenuItem(
                  value: item.type,
                  child: Text(typeLabel(item.type)),
                ),
            ],
            onChanged: (v) {
              if (v == null || v == item.type) return;
              setState(() {
                item.type = v;
                if (v != 'menu') item.children.clear();
              });
            },
          ),
          const SizedBox(height: 8),
          if (item.type == 'send_message')
            TextFormField(
              initialValue: item.message,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: context.tr('app_native.qq_bot.message_content'),
                hintText: '.help',
                isDense: true,
              ),
              onChanged: (v) => setState(() => item.message = v),
            ),
          if (item.type == 'link')
            TextFormField(
              initialValue: item.link,
              decoration: InputDecoration(
                labelText: context.tr('qq_editor.link'),
                hintText: 'https://',
              ),
              onChanged: (v) => setState(() => item.link = v),
            ),
          if (item.type == 'switch') ...[
            TextFormField(
              initialValue: item.switchId,
              decoration: InputDecoration(
                labelText: context.tr('qq_editor.switch_id'),
              ),
              onChanged: (v) => setState(() => item.switchId = v),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.tr('qq_editor.default_on')),
              value: item.switchDefault,
              onChanged: (v) => setState(() => item.switchDefault = v),
            ),
          ],
          if (item.type == 'menu' && !isChild) ...[
            const SizedBox(height: 8),
            for (var ci = 0; ci < item.children.length; ci++)
              _buildItemEditor(item.children[ci], ci, item.children,
                  isChild: true),
            Align(
              alignment: Alignment.centerLeft,
              child: V2Button(
                label:
                    '${context.tr('qq_editor.add_child')} (${item.children.length}/5)',
                icon: LucideIcons.plus,
                variant: V2ButtonVariant.secondary,
                onPressed: item.children.length >= 5
                    ? null
                    : () => setState(() => item.children.add(
                        QqMenuItemDraft(name: '', type: 'send_message'))),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final draft = _draft ?? QqMenuDraft(items: []);
    final canEdit = _ready && !_loading && !_saving;
    final issues = validateQqMenu(draft);
    final payload = serializeQqMenu(draft);

    return StudioEditorPreview(
      minWidth: 700,
      separatePreviewOnCompact: true,
      previewTitle: context.tr('app_native.qq_bot.preview'),
      editor: StudioGroupedSection(
          title: context.tr('qq_editor.menu'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          V2Button(
                            key: const ValueKey('qq-menu-refresh-btn'),
                            label: context.tr(_error != null && !_ready
                                ? 'common.retry'
                                : 'common.refresh'),
                            icon: LucideIcons.refreshCw,
                            variant: V2ButtonVariant.secondary,
                            loading: _loading,
                            onPressed: _loading || _saving ? null : _loadMenu,
                          ),
                          V2Button(
                            key: const ValueKey('qq-menu-add-btn'),
                            label:
                                '${context.tr('qq_editor.add_item')} (${draft.items.length}/10)',
                            icon: LucideIcons.plus,
                            variant: V2ButtonVariant.secondary,
                            onPressed: !canEdit || draft.items.length >= 10
                                ? null
                                : () => setState(() => draft.items.add(
                                    QqMenuItemDraft(
                                        name: '', type: 'send_message'))),
                          ),
                        ],
                      ),
                      V2Button(
                        key: const ValueKey('qq-menu-save-btn'),
                        label: context.tr('app_native.qq_bot.save_menu'),
                        icon: LucideIcons.save,
                        loading: _saving,
                        onPressed:
                            !canEdit || issues.isNotEmpty
                                ? null
                                : _saveMenu,
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(fontSize: 12.5, color: tokens.destructive),
                    ),
                  ],
                  if (issues.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.destructive.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(tokens.r(8)),
                        border: Border.all(
                            color: tokens.destructive.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        issues.join('\n'),
                        style: TextStyle(
                            fontSize: 12, color: tokens.destructive),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (!_ready)
                    const SizedBox.shrink()
                  else if (draft.items.isEmpty)
                    Text(
                      context.tr('app_native.qq_bot.menu_empty'),
                      style: TextStyle(
                          fontSize: 13, color: tokens.mutedForeground),
                    )
                  else
                    for (var i = 0; i < draft.items.length; i++)
                      AbsorbPointer(
                        absorbing: !canEdit,
                        child: _buildItemEditor(draft.items[i], i, draft.items),
                      ),
                ],
              ),
            ),
          ],
        ),
      preview: StudioGroupedSection(
          title: context.tr('app_native.qq_bot.preview'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final item in draft.items)
                        Chip(
                          avatar: Icon(
                            item.type == 'menu'
                                ? LucideIcons.listTree
                                : item.type == 'link'
                                    ? LucideIcons.externalLink
                                    : item.type == 'switch'
                                        ? LucideIcons.toggleRight
                                        : LucideIcons.messageSquare,
                            size: 14,
                          ),
                          label: Text(item.name.isEmpty ? '—' : item.name),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _QqRawJsonDisclosure(payload: payload),
                ],
              ),
            ),
          ],
        ),
    );
  }
}

// ============================================================================
// 2. Command Panels Editor (`qq_list_panels`, `qq_get_panel`, CRUD, `qq_panel_target`)
// ============================================================================

class QqPanelEditorSection extends StatefulWidget {
  const QqPanelEditorSection({
    super.key,
    required this.adapterId,
    required this.accountName,
    required this.draftStore,
  });

  final String adapterId;
  final String accountName;
  final QqAccountDraftStore draftStore;

  @override
  State<QqPanelEditorSection> createState() => _QqPanelEditorSectionState();
}

class _QqPanelEditorSectionState extends State<QqPanelEditorSection> {
  bool _loading = false;
  bool _saving = false;
  String? _error;
  List<QqPanelDraft> _records = const [];
  String _nextCursor = '';
  int _reqEpoch = 0;

  String get _scope =>
      widget.draftStore.panelScopeByAdapter[widget.adapterId] ?? 'group';
  set _scope(String v) =>
      widget.draftStore.panelScopeByAdapter[widget.adapterId] = v;

  QqPanelDraft? get _draft =>
      widget.draftStore.activePanelDrafts[widget.adapterId];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPanels());
  }

  Future<void> _loadPanels({String cursor = ''}) async {
    if (!mounted) return;
    final api = context.read<AppState>().api;
    final adapterId = widget.adapterId;
    final scope = _scope;
    final epoch = ++_reqEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await invokeQqOfficialAction(
        api,
        adapterId,
        'qq_list_panels',
        params: {
          'scope': scope,
          'limit': 20,
          if (cursor.isNotEmpty) 'cursor': cursor,
        },
      );
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      final page = parseQqPanelList(raw);
      setState(() {
        _records = cursor.isEmpty ? page.records : [..._records, ...page.records];
        _nextCursor = page.nextCursor;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _openPanel(QqPanelDraft summary) async {
    final api = context.read<AppState>().api;
    final adapterId = widget.adapterId;
    final epoch = ++_reqEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await invokeQqOfficialAction(
        api,
        adapterId,
        'qq_get_panel',
        params: {'panelId': summary.id},
      );
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      final detail = parseQqPanel(raw);
      widget.draftStore.activePanelDrafts[adapterId] = detail;
      widget.draftStore.activePanelBaselines[adapterId] = detail.copy();
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _savePanel() async {
    final draft = _draft;
    if (draft == null) return;
    final issues = validateQqPanel(draft);
    if (issues.isNotEmpty) {
      setState(() => _error = issues.join('\n'));
      return;
    }
    final api = context.read<AppState>().api;
    final adapterId = widget.adapterId;
    final epoch = ++_reqEpoch;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (draft.id.isNotEmpty) {
        final baseline = widget.draftStore.activePanelBaselines[adapterId];
        if (baseline != null) {
          final latest = parseQqPanel(await invokeQqOfficialAction(
            api,
            adapterId,
            'qq_get_panel',
            params: {'panelId': draft.id},
          ));
          if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
            return;
          }
          final changed = latest.version != baseline.version ||
              qqFingerprint(serializeQqPanelBody(latest, create: false)) !=
                  qqFingerprint(serializeQqPanelBody(baseline, create: false));
          if (changed) {
            setState(() => _saving = false);
            final reload = await showConfirmDialog(
              context,
              title: context.tr('app_native.ai_cfg.conflict_title'),
              message: context.tr('app_native.ai_cfg.conflict_desc'),
              confirmLabel: context.tr('common.reload'),
              cancelLabel: context.tr('common.keep_editing'),
            );
            if (reload && mounted) {
              widget.draftStore.activePanelDrafts[adapterId] = latest;
              widget.draftStore.activePanelBaselines[adapterId] = latest.copy();
              setState(() {});
            }
            return;
          }
        }
      }
      final isUpdate = draft.id.isNotEmpty;
      final res = await invokeQqOfficialAction(
        api,
        adapterId,
        isUpdate ? 'qq_update_panel' : 'qq_create_panel',
        params: {
          if (isUpdate) 'panelId': draft.id,
          'body': serializeQqPanelBody(draft, create: !isUpdate),
        },
      );
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      final resData = res is Map ? qqOfficialPlatformData(res) : const {};
      final newId = isUpdate ? draft.id : '${resData['panel_id'] ?? ''}';
      if (newId.isNotEmpty) {
        final refreshed = parseQqPanel(await invokeQqOfficialAction(
          api,
          adapterId,
          'qq_get_panel',
          params: {'panelId': newId},
        ));
        if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
          return;
        }
        widget.draftStore.activePanelDrafts[adapterId] = refreshed;
        widget.draftStore.activePanelBaselines[adapterId] = refreshed.copy();
      }
      setState(() => _saving = false);
      showExtToast(context, context.tr('app_native.qq_bot.saved'));
      await _loadPanels();
    } catch (e) {
      if (!mounted || epoch != _reqEpoch || widget.adapterId != adapterId) {
        return;
      }
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  Future<void> _deletePanel(QqPanelDraft record) async {
    final ok = await showConfirmDialog(
      context,
      title: context.tr('common.delete'),
      message: context.tr(
        'app_native.qq_bot.delete_panel_confirm',
        {'id': record.id},
      ),
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await invokeQqOfficialAction(
        context.read<AppState>().api,
        widget.adapterId,
        'qq_delete_panel',
        params: {'panelId': record.id},
      );
      if (!mounted) return;
      if (_draft?.id == record.id) {
        widget.draftStore.activePanelDrafts.remove(widget.adapterId);
        widget.draftStore.activePanelBaselines.remove(widget.adapterId);
      }
      await _loadPanels();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _manageTargets(QqPanelDraft panel) async {
    final api = context.read<AppState>().api;
    var op = 'add';
    final ctrl = TextEditingController();
    var current = panel;
    String? dlgError;
    var busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => StudioAlertDialog(
          title: Text(context.tr('app_native.qq_bot.manage_targets')),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${widget.accountName} · ${current.id}'),
                  const SizedBox(height: 10),
                  Text(
                    context.tr(
                      'qq_editor.associated',
                      {'count': '${current.targets.length}'},
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    current.targets.isEmpty ? '—' : current.targets.join('\n'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: op,
                    isExpanded: true,
                    decoration: const InputDecoration(),
                    items: [
                      DropdownMenuItem(
                        value: 'add',
                        child: Text(context.tr('app_native.qq_bot.target_op_add')),
                      ),
                      DropdownMenuItem(
                        value: 'del',
                        child: Text(context.tr('app_native.qq_bot.target_op_del')),
                      ),
                    ],
                    onChanged: busy
                        ? null
                        : (v) {
                            if (v != null) setDlg(() => op = v);
                          },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    maxLines: 4,
                    enabled: !busy,
                    decoration: InputDecoration(
                      labelText: context.tr('app_native.qq_bot.targets_input'),
                    ),
                  ),
                  if (dlgError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      dlgError!,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTokens.of(ctx).destructive,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(ctx).pop(),
              child: Text(context.tr('common.cancel')),
            ),
            V2Button(
              label: op == 'add'
                  ? context.tr('app_native.qq_bot.target_op_add')
                  : context.tr('app_native.qq_bot.target_op_del'),
              variant: op == 'del'
                  ? V2ButtonVariant.destructive
                  : V2ButtonVariant.primary,
              loading: busy,
              onPressed: busy
                  ? null
                  : () async {
                      final targets = parseQqTargets(ctrl.text);
                      try {
                        final params = buildQqPanelTargetParams(
                          panelId: current.id,
                          scope: current.scope,
                          targetType: current.targetType,
                          op: op,
                          targets: targets,
                        );
                        setDlg(() {
                          busy = true;
                          dlgError = null;
                        });
                        await invokeQqOfficialAction(
                          api,
                          widget.adapterId,
                          'qq_panel_target',
                          params: params,
                        );
                        final refreshed = parseQqPanel(
                          await invokeQqOfficialAction(
                            api,
                            widget.adapterId,
                            'qq_get_panel',
                            params: {'panelId': current.id},
                          ),
                        );
                        current = refreshed;
                        if (_draft?.id == refreshed.id) {
                          widget.draftStore.activePanelDrafts[widget.adapterId] =
                              refreshed;
                        }
                        ctrl.clear();
                        setDlg(() => busy = false);
                      } catch (e) {
                        setDlg(() {
                          busy = false;
                          dlgError = '$e';
                        });
                      }
                    },
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (mounted) await _loadPanels();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final draft = _draft;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: context.tr('qq_editor.panels'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 190,
                        child: DropdownButtonFormField<String>(
                          key: const ValueKey('qq-panel-scope-selector'),
                          initialValue: _scope,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: context.tr('app_native.qq_bot.scope'),
                          ),
                          items: [
                            for (final s in kQqPanelScopes)
                              DropdownMenuItem(
                                value: s,
                                child: Text(context
                                    .tr('app_native.qq_bot.scope_$s')),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == null || v == _scope) return;
                            setState(() => _scope = v);
                            _loadPanels();
                          },
                        ),
                      ),
                      V2Button(
                        label: context.tr('common.refresh'),
                        icon: LucideIcons.refreshCw,
                        variant: V2ButtonVariant.secondary,
                        loading: _loading,
                        onPressed: _loading ? null : () => _loadPanels(),
                      ),
                      V2Button(
                        key: const ValueKey('qq-panel-create-btn'),
                        label: context.tr('qq_editor.create_panel'),
                        icon: LucideIcons.plus,
                        onPressed: () {
                          widget.draftStore.activePanelDrafts[widget.adapterId] =
                              QqPanelDraft(scope: _scope);
                          widget.draftStore.activePanelBaselines
                              .remove(widget.adapterId);
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style:
                          TextStyle(fontSize: 12.5, color: tokens.destructive),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (_records.isEmpty)
                    Text(
                      context.tr('app_native.qq_bot.panel_empty'),
                      style: TextStyle(
                          fontSize: 13, color: tokens.mutedForeground),
                    )
                  else
                    for (final rec in _records)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: OverflowText(
                          rec.remark.isEmpty ? rec.id : '${rec.remark} (${rec.id})',
                        ),
                        subtitle: Text(
                          '${rec.scope} · ${rec.targetType} · ${rec.items.length} items',
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            if (rec.targetType == 'specific' &&
                                (rec.scope == 'group' || rec.scope == 'c2c'))
                              IconButton(
                                tooltip: context
                                    .tr('app_native.qq_bot.manage_targets'),
                                icon: const Icon(LucideIcons.users, size: 16),
                                onPressed: () => _manageTargets(rec),
                              ),
                            IconButton(
                              tooltip: context.tr('common.edit'),
                              icon: const Icon(LucideIcons.pencil, size: 16),
                              onPressed: () => _openPanel(rec),
                            ),
                            IconButton(
                              tooltip: context.tr('common.delete'),
                              icon: Icon(LucideIcons.trash2,
                                  size: 16, color: tokens.destructive),
                              onPressed: () => _deletePanel(rec),
                            ),
                          ],
                        ),
                        onTap: () => _openPanel(rec),
                      ),
                  if (_nextCursor.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: V2Button(
                        label: context.tr('common.next_page'),
                        variant: V2ButtonVariant.secondary,
                        onPressed:
                            _loading ? null : () => _loadPanels(cursor: _nextCursor),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (draft != null) ...[
          const SizedBox(height: 14),
          _buildPanelDraftEditor(draft),
        ],
      ],
    );
  }

  Widget _buildPanelDraftEditor(QqPanelDraft draft) {
    final tokens = AppTokens.of(context);
    final issues = validateQqPanel(draft);
    final body = serializeQqPanelBody(draft);
    final allowSpecific = draft.scope == 'group' || draft.scope == 'c2c';

    final editorSection = StudioGroupedSection(
      title: draft.id.isEmpty
          ? context.tr('qq_editor.create_panel')
          : '${context.tr('qq_editor.edit_panel')} · ${draft.id}',
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (draft.id.isEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: allowSpecific ? draft.targetType : 'all',
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('app_native.qq_bot.target_type'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'all',
                      child: Text(context.tr('app_native.qq_bot.target_all')),
                    ),
                    if (allowSpecific)
                      DropdownMenuItem(
                        value: 'specific',
                        child: Text(
                            context.tr('qq_editor.specific')),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => draft.targetType = v);
                  },
                ),
                const SizedBox(height: 10),
                if (draft.targetType == 'specific') ...[
                  TextFormField(
                    initialValue: draft.targets.join('\n'),
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: context.tr('app_native.qq_bot.targets_input'),
                    ),
                    onChanged: (v) =>
                        setState(() => draft.targets = parseQqTargets(v)),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
              TextFormField(
                key: ValueKey('panel-remark-${draft.id}'),
                initialValue: draft.remark,
                decoration: InputDecoration(
                  labelText: context.tr('common.remark'),
                ),
                onChanged: (v) => setState(() => draft.remark = v),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < draft.items.length; i++)
                _buildPanelItemCard(draft.items[i], i, draft.items),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  V2Button(
                    label:
                        '${context.tr('app_native.qq_bot.add_panel_item')} (${draft.items.length}/20)',
                    icon: LucideIcons.plus,
                    variant: V2ButtonVariant.secondary,
                    onPressed: draft.items.length >= 20
                        ? null
                        : () => setState(() => draft.items
                            .add(QqPanelItemDraft(name: '', desc: ''))),
                  ),
                  V2Button(
                    key: const ValueKey('qq-panel-save-btn'),
                    label: context.tr('common.save'),
                    icon: LucideIcons.save,
                    loading: _saving,
                    onPressed:
                        _saving || issues.isNotEmpty ? null : _savePanel,
                  ),
                ],
              ),
              if (issues.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  issues.join('\n'),
                  style: TextStyle(fontSize: 12, color: tokens.destructive),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final previewSection = StudioGroupedSection(
      title: context.tr('app_native.qq_bot.preview'),
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  V2Badge(label: draft.scope, variant: V2BadgeVariant.neutral),
                  V2Badge(
                    label: draft.targetType,
                    variant: V2BadgeVariant.info,
                  ),
                  if (draft.remark.trim().isNotEmpty)
                    V2Badge(
                      label: draft.remark.trim(),
                      variant: V2BadgeVariant.neutral,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (draft.items.isEmpty)
                Text(
                  context.tr('common.empty'),
                  style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in draft.items)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.card,
                          borderRadius: BorderRadius.circular(tokens.r(8)),
                          border: Border.all(color: tokens.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  item.name.isEmpty ? '—' : item.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.foreground,
                                  ),
                                ),
                                if (item.onlyAdmin) ...[
                                  const SizedBox(width: 6),
                                  V2Badge(
                                    label: context.tr(
                                      'qq_editor.only_admin',
                                    ),
                                    variant: V2BadgeVariant.warning,
                                  ),
                                ],
                              ],
                            ),
                            if (item.desc.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                item.desc,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: tokens.mutedForeground,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              _QqRawJsonDisclosure(payload: body),
            ],
          ),
        ),
      ],
    );

    return StudioEditorPreview(
      minWidth: 700,
      separatePreviewOnCompact: true,
      previewTitle: context.tr('app_native.qq_bot.preview'),
      editor: editorSection,
      preview: previewSection,
    );
  }

  Widget _buildPanelItemCard(
    QqPanelItemDraft item,
    int index,
    List<QqPanelItemDraft> list,
  ) {
    final tokens = AppTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: tokens.skinned(
        'card',
        BoxDecoration(
          color: tokens.card,
          borderRadius: BorderRadius.circular(tokens.r(10)),
          border: Border.all(color: tokens.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '#${index + 1} ${item.name.isEmpty ? '—' : item.name}',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.arrowUp, size: 15),
                onPressed: index == 0
                    ? null
                    : () => setState(() {
                          final tmp = list[index - 1];
                          list[index - 1] = list[index];
                          list[index] = tmp;
                        }),
              ),
              IconButton(
                icon: const Icon(LucideIcons.arrowDown, size: 15),
                onPressed: index >= list.length - 1
                    ? null
                    : () => setState(() {
                          final tmp = list[index + 1];
                          list[index + 1] = list[index];
                          list[index] = tmp;
                        }),
              ),
              IconButton(
                icon: Icon(LucideIcons.trash2,
                    size: 15, color: tokens.destructive),
                onPressed: () => setState(() => list.removeAt(index)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextFormField(
            initialValue: item.name,
            decoration: InputDecoration(
              labelText:
                  '${context.tr('common.display_name')} (${qqTextWidth(item.name)}/14)',
              hintText: '.help',
            ),
            onChanged: (v) => setState(() => item.name = v),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: item.type,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.tr('qq_editor.action_type'),
            ),
            items: [
              DropdownMenuItem(
                value: 'command',
                child: Text(context.tr('common.command')),
              ),
              DropdownMenuItem(
                value: 'link',
                child: Text(context.tr('app_native.qq_bot.type_link')),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => item.type = v);
            },
          ),
          const SizedBox(height: 8),
          TextFormField(
            initialValue: item.desc,
            decoration: InputDecoration(
              labelText:
                  '${context.tr('common.description')} (${qqTextWidth(item.desc)}/30)',
            ),
            onChanged: (v) => setState(() => item.desc = v),
          ),
          if (item.type == 'link') ...[
            const SizedBox(height: 8),
            TextFormField(
              initialValue: item.link,
              decoration: InputDecoration(
                labelText: context.tr('qq_editor.link'),
                hintText: 'https://',
              ),
              onChanged: (v) => setState(() => item.link = v),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.tr('qq_editor.only_admin')),
            value: item.onlyAdmin,
            onChanged: (v) => setState(() => item.onlyAdmin = v),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. Message Cards & Markdown Composer (`qq_send_message` + Materials picker)
// ============================================================================

class QqCardComposerSection extends StatefulWidget {
  const QqCardComposerSection({
    super.key,
    required this.adapterId,
    required this.accountName,
    required this.draftStore,
  });

  final String adapterId;
  final String accountName;
  final QqAccountDraftStore draftStore;

  @override
  State<QqCardComposerSection> createState() => _QqCardComposerSectionState();
}

class _QqCardComposerSectionState extends State<QqCardComposerSection> {
  late final TextEditingController _targetCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _picCtrl;
  late final TextEditingController _mdCtrl;
  late final TextEditingController _suggestionsCtrl;
  late final TextEditingController _replyIdCtrl;

  bool _sending = false;
  String? _error;
  bool _sent = false;

  QqCardComposerDraft get _draft =>
      widget.draftStore.cardDraftFor(widget.adapterId);

  @override
  void initState() {
    super.initState();
    final d = _draft;
    _targetCtrl = TextEditingController(text: d.target);
    _titleCtrl = TextEditingController(text: d.title);
    _descCtrl = TextEditingController(text: d.description);
    _urlCtrl = TextEditingController(text: d.url);
    _picCtrl = TextEditingController(text: d.picUrl);
    _mdCtrl = TextEditingController(text: d.markdown);
    _suggestionsCtrl = TextEditingController(text: d.suggestions);
    _replyIdCtrl = TextEditingController(text: d.replyMsgId);
  }

  @override
  void dispose() {
    _targetCtrl.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _urlCtrl.dispose();
    _picCtrl.dispose();
    _mdCtrl.dispose();
    _suggestionsCtrl.dispose();
    _replyIdCtrl.dispose();
    super.dispose();
  }

  void _syncDraft() {
    final d = _draft;
    d.target = _targetCtrl.text;
    d.title = _titleCtrl.text;
    d.description = _descCtrl.text;
    d.url = _urlCtrl.text;
    d.picUrl = _picCtrl.text;
    d.markdown = _mdCtrl.text;
    d.suggestions = _suggestionsCtrl.text;
    d.replyMsgId = _replyIdCtrl.text;
  }

  Future<void> _openMaterialPicker() async {
    final api = context.read<AppState>().api;
    final adapterId = widget.adapterId;
    var items = <Map<String, dynamic>>[];
    var busy = true;
    String? dlgError;
    String nextCursor = '';
    var initialized = false;

    Future<void> loadList(StateSetter setDlg, {String cursor = ''}) async {
      setDlg(() {
        busy = true;
        dlgError = null;
      });
      try {
        final raw = await invokeQqOfficialAction(
          api,
          adapterId,
          'qq_material_list',
          params: {'cursor': cursor},
        );
        final data = qqOfficialPlatformData(raw);
        final rawImages = data['images'] is List ? data['images'] as List : const [];
        final parsed = rawImages
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        setDlg(() {
          items = cursor.isEmpty ? parsed : [...items, ...parsed];
          nextCursor = '${data['next_cursor'] ?? ''}';
          busy = false;
        });
      } catch (e) {
        setDlg(() {
          busy = false;
          dlgError = '$e';
        });
      }
    }

    final chosenUrl = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          if (!initialized) {
            initialized = true;
            Future.microtask(() => loadList(setDlg));
          }
          return StudioAlertDialog(
            title: Text(context.tr('image_resources.officialHost')),
            content: SizedBox(
              width: 500,
              height: 380,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      V2Button(
                        label: context.tr('qq_editor.upload_image'),
                        icon: LucideIcons.upload,
                        variant: V2ButtonVariant.secondary,
                        onPressed: busy
                            ? null
                            : () async {
                                final picked = await pickLocalFile(
                                  ctx,
                                  title: context.tr(
                                      'qq_editor.upload_image'),
                                  extensions: const [
                                    'png',
                                    'jpg',
                                    'jpeg',
                                    'gif',
                                    'webp',
                                    'bmp',
                                  ],
                                );
                                if (picked == null) return;
                                setDlg(() => busy = true);
                                try {
                                  await invokeQqOfficialAction(
                                    api,
                                    adapterId,
                                    'qq_material_upload',
                                    params: {
                                      'fileName': picked.name,
                                      'base64': base64Encode(picked.bytes),
                                      'source': 'manual',
                                    },
                                    timeout: const Duration(seconds: 120),
                                  );
                                  await loadList(setDlg);
                                } catch (e) {
                                  setDlg(() {
                                    busy = false;
                                    dlgError = '$e';
                                  });
                                }
                              },
                      ),
                      const SizedBox(width: 8),
                      V2Button(
                        label: context.tr('common.refresh'),
                        icon: LucideIcons.refreshCw,
                        variant: V2ButtonVariant.secondary,
                        onPressed: busy ? null : () => loadList(setDlg),
                      ),
                    ],
                  ),
                  if (dlgError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      dlgError!,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTokens.of(ctx).destructive,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Expanded(
                    child: busy && items.isEmpty
                        ? const Center(child: StudioLoading())
                        : items.isEmpty
                            ? Center(
                                child: Text(context.tr('common.empty')),
                              )
                            : ListView.separated(
                                itemCount: items.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (_, i) {
                                  final item = items[i];
                                  final url = '${item['url'] ?? ''}';
                                  final imageId = '${item['image_id'] ?? ''}';
                                  final name = '${item['file_name'] ?? imageId}';
                                  return ListTile(
                                    title: OverflowText(name),
                                    subtitle: OverflowText(url,
                                        style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11)),
                                    trailing: Wrap(
                                      spacing: 4,
                                      children: [
                                        TextButton(
                                          onPressed: url.isEmpty
                                              ? null
                                              : () => Navigator.of(ctx).pop(url),
                                          child: Text(context.tr(
                                              'app_native.qq_bot.use_material')),
                                        ),
                                        IconButton(
                                          tooltip: context.tr(
                                              'app_native.qq_bot.pin_material'),
                                          icon: const Icon(LucideIcons.pin,
                                              size: 15),
                                          onPressed: imageId.isEmpty || busy
                                              ? null
                                              : () async {
                                                  await invokeQqOfficialAction(
                                                    api,
                                                    adapterId,
                                                    'qq_material_pin',
                                                    params: {
                                                      'imageId': imageId,
                                                      'url': url,
                                                      'source': 'manual',
                                                    },
                                                  );
                                                  await loadList(setDlg);
                                                },
                                        ),
                                        IconButton(
                                          tooltip: context.tr('common.delete'),
                                          icon: Icon(LucideIcons.trash2,
                                              size: 15,
                                              color: AppTokens.of(ctx)
                                                  .destructive),
                                          onPressed: imageId.isEmpty || busy
                                              ? null
                                              : () async {
                                                  await invokeQqOfficialAction(
                                                    api,
                                                    adapterId,
                                                    'qq_material_delete',
                                                    params: {'imageId': imageId},
                                                  );
                                                  await loadList(setDlg);
                                                },
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                  ),
                  if (nextCursor.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: busy
                            ? null
                            : () => loadList(setDlg, cursor: nextCursor),
                        child: Text(context.tr('common.next_page')),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(context.tr('common.cancel')),
              ),
            ],
          );
        },
      ),
    );
    if (chosenUrl != null && mounted) {
      setState(() {
        _picCtrl.text = chosenUrl;
        _syncDraft();
      });
    }
  }

  Future<void> _send() async {
    _syncDraft();
    final issues = validateQqCardDraft(_draft);
    if (issues.isNotEmpty) {
      setState(() => _error = issues.join('\n'));
      return;
    }
    final scopeLabel = _draft.scope == 'group'
        ? context.tr('app_native.qq_bot.scope_group')
        : context.tr('app_native.qq_bot.scope_c2c');
    final modeLabel = switch (_draft.mode) {
      'card' => context.tr('app_native.qq_bot.mode_card'),
      'text' => context.tr('qq_editor.plain_message'),
      _ => context.tr('app_native.qq_bot.mode_markdown'),
    };

    final confirmed = await showConfirmDialog(
      context,
      title: context.tr('app_native.qq_bot.send_confirm_title'),
      message: context.tr('app_native.qq_bot.send_confirm_desc', {
        'account': widget.accountName,
        'scope': scopeLabel,
        'target': _draft.target.trim(),
        'mode': modeLabel,
      }),
      confirmLabel: context.tr('common.send_message'),
    );
    if (!confirmed || !mounted) return;

    final api = context.read<AppState>().api;
    final adapterId = widget.adapterId;
    setState(() {
      _sending = true;
      _error = null;
      _sent = false;
    });
    try {
      final params = buildQqSendMessageParams(_draft);
      await invokeQqOfficialAction(
        api,
        adapterId,
        'qq_send_message',
        params: params,
      );
      if (!mounted) return;
      _draft.msgSeq++;
      setState(() {
        _sending = false;
        _sent = true;
      });
      showExtToast(context, context.tr('app_native.qq_bot.send_ok'));
    } catch (e) {
      // Preserve draft verbatim on failure!
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = context.tr('app_native.qq_bot.draft_kept', {'err': '$e'});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    _syncDraft();
    final issues = validateQqCardDraft(_draft);
    final payload = buildQqSendMessageParams(_draft)['body'];

    return StudioEditorPreview(
      minWidth: 700,
      separatePreviewOnCompact: true,
      previewTitle: context.tr('app_native.qq_bot.preview'),
      editor: StudioGroupedSection(
          title: context.tr('app_native.qq_bot.card_title_sec'),
          footer: context.tr('app_native.qq_bot.auto_card_limit_note'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, box) {
                      final modeField = DropdownButtonFormField<String>(
                        key: const ValueKey('qq-card-mode-selector'),
                        initialValue: _draft.mode,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.tr('qq_editor.type'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 'card',
                            child: OverflowText(
                              context.tr('app_native.qq_bot.mode_card'),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'text',
                            child: OverflowText(context.tr('qq_editor.plain_message')),
                          ),
                          DropdownMenuItem(
                            value: 'markdown',
                            child: OverflowText(
                              context.tr('app_native.qq_bot.mode_markdown'),
                            ),
                          ),
                        ],
                        onChanged: _sending
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() => _draft.mode = v);
                                }
                              },
                      );
                      final scopeField = DropdownButtonFormField<String>(
                        key: const ValueKey('qq-card-scope-selector'),
                        initialValue: _draft.scope,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.tr('app_native.qq_bot.scope'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 'group',
                            child: OverflowText(
                              context.tr('app_native.qq_bot.scope_group'),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'c2c',
                            child: OverflowText(
                              context.tr('app_native.qq_bot.scope_c2c'),
                            ),
                          ),
                        ],
                        onChanged: _sending
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() => _draft.scope = v);
                                }
                              },
                      );
                      if (box.maxWidth < 360) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            modeField,
                            const SizedBox(height: 8),
                            scopeField,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: modeField),
                          const SizedBox(width: 10),
                          Expanded(child: scopeField),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  if (_draft.mode == 'card') ...[
                    TextField(
                      key: const ValueKey('qq-card-title-input'),
                      controller: _titleCtrl,
                      enabled: !_sending,
                      decoration: InputDecoration(
                        labelText: context.tr('qq_editor.card_title'),
                      ),
                      onChanged: (_) => setState(_syncDraft),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('qq-card-desc-input'),
                      controller: _descCtrl,
                      enabled: !_sending,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: context.tr('qq_editor.card_description'),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(_syncDraft),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('qq-card-url-input'),
                      controller: _urlCtrl,
                      enabled: !_sending,
                      decoration: InputDecoration(
                        labelText: context.tr('qq_editor.card_link'),
                        hintText: 'https://',
                      ),
                      onChanged: (_) => setState(_syncDraft),
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, box) {
                        final picField = TextField(
                          key: const ValueKey('qq-card-pic-input'),
                          controller: _picCtrl,
                          enabled: !_sending,
                          decoration: InputDecoration(
                            labelText:
                                context.tr('qq_editor.card_image'),
                            hintText: 'https://',
                          ),
                          onChanged: (_) => setState(_syncDraft),
                        );
                        final pickBtn = V2Button(
                          key: const ValueKey('qq-card-pick-material-btn'),
                          label: context.tr('app_native.qq_bot.pick_material'),
                          icon: LucideIcons.image,
                          variant: V2ButtonVariant.secondary,
                          onPressed: _sending ? null : _openMaterialPicker,
                        );
                        if (box.maxWidth < 360) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              picField,
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: pickBtn,
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: picField),
                            const SizedBox(width: 8),
                            pickBtn,
                          ],
                        );
                      },
                    ),
                  ] else ...[
                    TextField(
                      key: const ValueKey('qq-card-markdown-input'),
                      controller: _mdCtrl,
                      enabled: !_sending,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: _draft.mode == 'text' ? context.tr('qq_editor.plain_message') : 'Markdown',
                      ),
                      onChanged: (_) => setState(_syncDraft),
                    ),
                    if (_draft.supportsSuggestions) ...[
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey('qq-card-suggestions-input'),
                        controller: _suggestionsCtrl,
                        enabled: !_sending,
                        minLines: 2,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: context.tr('qq_editor.prompt_title'),
                          helperText: context.tr('qq_editor.prompt_help'),
                          helperMaxLines: 4,
                        ),
                        onChanged: (_) => setState(_syncDraft),
                      ),
                    ],
                    if (_draft.scope == 'group' && _draft.mode == 'markdown') ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: V2Button(
                          label: context.tr('qq_editor.mention_all'),
                          variant: V2ButtonVariant.secondary,
                          onPressed: _sending
                              ? null
                              : () {
                                  _mdCtrl.text =
                                      '${_mdCtrl.text}<qqbot-at-everyone />';
                                  setState(_syncDraft);
                                },
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, box) {
                      final targetField = TextField(
                        key: const ValueKey('qq-card-target-input'),
                        controller: _targetCtrl,
                        enabled: !_sending,
                        decoration: InputDecoration(
                          labelText:
                              context.tr('qq_editor.target_id'),
                        ),
                        onChanged: (_) => setState(_syncDraft),
                      );
                      final replyField = TextField(
                        controller: _replyIdCtrl,
                        enabled: !_sending,
                        decoration: InputDecoration(
                          labelText:
                              context.tr('qq_editor.reply_id'),
                        ),
                        onChanged: (_) => setState(_syncDraft),
                      );
                      if (box.maxWidth < 360) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            targetField,
                            const SizedBox(height: 8),
                            replyField,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: targetField),
                          const SizedBox(width: 10),
                          Expanded(child: replyField),
                        ],
                      );
                    },
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style:
                          TextStyle(fontSize: 12.5, color: tokens.destructive),
                    ),
                  ],
                  if (_sent) ...[
                    const SizedBox(height: 8),
                    Text(
                      context.tr('app_native.qq_bot.send_ok'),
                      style: TextStyle(fontSize: 12.5, color: tokens.success),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      V2Button(
                        label: context
                            .tr('app_native.qq_bot.open_files_materials'),
                        icon: LucideIcons.folderOpen,
                        variant: V2ButtonVariant.secondary,
                        onPressed: () => StudioShellScope.navigate(
                          context,
                          '/files?part=official',
                        ),
                      ),
                      V2Button(
                        key: const ValueKey('qq-card-send-btn'),
                        label: context.tr('common.send_message'),
                        icon: LucideIcons.send,
                        loading: _sending,
                        onPressed: _sending || issues.isNotEmpty ? null : _send,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      preview: StudioGroupedSection(
          title: context.tr('app_native.qq_bot.preview'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_draft.mode == 'card')
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.card,
                        borderRadius: BorderRadius.circular(tokens.r(10)),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _draft.title.isEmpty
                                ? context.tr('common.empty')
                                : _draft.title,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.foreground,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _draft.description.isEmpty
                                ? context.tr('common.empty')
                                : _draft.description,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: tokens.mutedForeground,
                            ),
                          ),
                          if (_draft.url.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              _draft.url,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.card,
                        borderRadius: BorderRadius.circular(tokens.r(10)),
                        border: Border.all(color: tokens.border),
                      ),
                      child: SelectableText(
                        _draft.markdown.isEmpty
                            ? context.tr('common.empty')
                            : _draft.markdown,
                        style: TextStyle(
                          fontSize: 13,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  _QqRawJsonDisclosure(payload: payload),
                ],
              ),
            ),
          ],
        ),
    );
  }
}

class _QqRawJsonDisclosure extends StatefulWidget {
  const _QqRawJsonDisclosure({required this.payload});

  final Object? payload;

  @override
  State<_QqRawJsonDisclosure> createState() => _QqRawJsonDisclosureState();
}

class _QqRawJsonDisclosureState extends State<_QqRawJsonDisclosure> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: Icon(
              _open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
              size: 14,
            ),
            label: Text(context.tr('app_native.qq_bot.raw_json')),
            onPressed: () => setState(() => _open = !_open),
          ),
        ),
        if (_open)
          SelectableText(
            const JsonEncoder.withIndent('  ').convert(widget.payload),
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'monospace',
              color: tokens.mutedForeground,
            ),
          ),
      ],
    );
  }
}
