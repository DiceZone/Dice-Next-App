import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../theme/app_tokens.dart';
import '../../utils/local_file_io.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/v2_ui.dart';
import 'groups_players_pages.dart';

/// Both entry points bind the material library to one selected QQ account.
class QqMaterialLibrary extends StatefulWidget {
  const QqMaterialLibrary({super.key, required this.adapterId});

  final String adapterId;

  @override
  State<QqMaterialLibrary> createState() => _QqMaterialLibraryState();
}

class _QqMaterialLibraryState extends State<QqMaterialLibrary> {
  String get _selectedQqAdapterId => widget.adapterId;
  bool _busy = false;
  List<Map<String, dynamic>> _qqMaterials = const [];
  int? _qqTotal;
  List<String> _qqCursors = const [''];
  String _qqNextCursor = '';


  @override
  void initState() {
    super.initState();
    _loadQqMaterials(widget.adapterId);
  }

  Future<void> _loadQqMaterials(
    String adapterId, {
    List<String> cursors = const [''],
  }) async {
    if (adapterId.isEmpty) return;
    setState(() => _busy = true);
    try {
      final raw = await context.read<AppState>().api.postJson(
        '/api/adapters/${Uri.encodeComponent(adapterId)}/qq-official-actions',
        body: {
          'action': 'qq_material_list',
          'params': {'cursor': cursors.last},
        },
      );
      if (!mounted) return;
      final inner = (raw is Map && raw['platform_data'] is Map)
          ? raw['platform_data'] as Map
          : (raw is Map ? raw : const {});
      setState(() {
        _qqMaterials = extractDataMaps(inner, ['images', 'items', 'materials']);
        _qqTotal = (inner['total'] as num?)?.toInt();
        _qqNextCursor = '${inner['next_cursor'] ?? ''}';
        _qqCursors = cursors;
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showDataToast(context, context.tr('app_native.ui.logs_files.s074', {'p0': '$e'}));
      }
    }
  }

  Future<void> _uploadQqMaterial() async {
    if (_selectedQqAdapterId.isEmpty) return;
    final picked = await pickLocalFile(
      context,
      title: context.tr('app_native.ui.logs_files.s075'),
      extensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'],
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.postJson(
        '/api/adapters/${Uri.encodeComponent(_selectedQqAdapterId)}/qq-official-actions',
        body: {
          'action': 'qq_material_upload',
          'params': {
            'fileName': picked.name,
            'base64': base64Encode(picked.bytes),
            'source': 'manual',
          },
        },
        timeout: const Duration(seconds: 120),
      );
      if (!mounted) return;
      await _loadQqMaterials(_selectedQqAdapterId, cursors: _qqCursors);
      if (mounted) showDataToast(context, context.tr('app_native.ui.logs_files.s034', {'p0': picked.name}));
    } catch (e) {
      if (mounted) showDataToast(context, context.tr('app_native.ui.logs_files.s004', {'p0': '$e'}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  Future<void> _modify(Map<String,dynamic> item, {required bool pin}) async {
    if (_busy) return;
    if (!pin) {
      final ok = await showConfirmDialog(
        context,
        title: context.tr('common.delete'),
        message: '${item['file_name'] ?? item['name'] ?? item['image_id']}',
        confirmLabel: context.tr('common.delete'),
        cancelLabel: context.tr('common.cancel'),
        destructive: true,
      );
      if (!mounted || !ok) return;
    }
    setState(() => _busy = true);
    try {
      await context.read<AppState>().api.postJson(
        '/api/adapters/${Uri.encodeComponent(widget.adapterId)}/qq-official-actions',
        body: {
          'action': pin ? 'qq_material_pin' : 'qq_material_delete',
          'params': {
            'imageId': item['image_id'],
            if (pin) ...{'url':item['url'], 'source':'manual'},
          }
        },
      );
      if (mounted) {
        await _loadQqMaterials(widget.adapterId, cursors: _qqCursors);
      }
    } catch(e) {
      if (mounted) showDataToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch,children:[
      StudioGroupedSection(children:[
        StudioGroupedRow(
          leading: Icon(LucideIcons.upload, color: tokens.primary, size: 18),
          title: context.tr('app_native.ui.logs_files.s089'),
          titleColor: tokens.primary,
          onTap: _busy ? null : _uploadQqMaterial,
          trailing: IconButton(
            icon: const Icon(LucideIcons.refreshCw, size: 17),
            tooltip: context.tr('common.refresh'),
            onPressed: _busy ? null : () => _loadQqMaterials(widget.adapterId),
          ),
        ),
      ]),
      const SizedBox(height: 16),
      if (_busy) const LinearProgressIndicator(),
      if (_busy && _qqMaterials.isEmpty) const SizedBox.shrink()
                      else if (_qqMaterials.isEmpty)
                        V2EmptyState(
                          icon: LucideIcons.image,
                          title: context.tr('app_native.ui.logs_files.s107'),
                          description: context.tr('app_native.ui.logs_files.s108'),
                        )
                      else ...[
                        StudioGroupedSection(
                          title:
                              context.tr('app_native.ui.logs_files.s109', {'p0': '${_qqTotal ?? _qqMaterials.length}'}),
                          children: [
                            for (final m in _qqMaterials)
                              StudioGroupedRow(
                                leading: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: tokens.info.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    LucideIcons.image,
                                    size: 16,
                                    color: tokens.info,
                                  ),
                                ),
                                title:
                                    '${m['file_name'] ?? m['name'] ?? m['image_id'] ?? context.tr('app_native.ui.logs_files.f03')}',
                                subtitle: [
                                  m['source'] == 'manual'
                                      ? context.tr('app_native.ui.logs_files.s111')
                                      : (m['source'] == 'cache'
                                          ? context.tr('app_native.ui.logs_files.s112')
                                          : context.tr('app_native.ui.logs_files.s113')),
                                  '${m['image_id'] ?? ''}',
                                ].join(' · '),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (m['source'] != 'manual')
                                      V2Button(
                                        variant: V2ButtonVariant.ghost,
                                        size: V2ButtonSize.icon,
                                        icon: LucideIcons.pin,
                                        tooltip: context.tr('app_native.ui.logs_files.s114'),
                                        onPressed: _busy ? null : () => _modify(m, pin: true),
                                      ),
                                    V2Button(
                                      variant: V2ButtonVariant.ghost,
                                      size: V2ButtonSize.icon,
                                      icon: LucideIcons.copy,
                                      tooltip: context.tr('app_native.ui.logs_files.s115'),
                                      onPressed: () {
                                        final url = '${m['url'] ?? ''}';
                                        Clipboard.setData(
                                          ClipboardData(
                                            text: '![image]($url)',
                                          ),
                                        );
                                        showDataToast(context, context.tr('app_native.ui.logs_files.s116'));
                                      },
                                    ),
                                    V2Button(
                                      variant: V2ButtonVariant.ghost,
                                      size: V2ButtonSize.icon,
                                      destructiveText: true,
                                      icon: LucideIcons.trash2,
                                      tooltip: context.tr('common.delete'),
                                      onPressed: _busy ? null : () => _modify(m, pin: false),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        if (_qqCursors.length > 1 || _qqNextCursor.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                label: context.tr('app_native.ui.logs_files.s027'),
                                onPressed: !_busy && _qqCursors.length > 1
                                    ? () => _loadQqMaterials(
                                          _selectedQqAdapterId,
                                          cursors: _qqCursors.sublist(
                                            0,
                                            _qqCursors.length - 1,
                                          ),
                                        )
                                    : null,
                              ),
                              const SizedBox(width: 8),
                              V2Button(
                                variant: V2ButtonVariant.outline,
                                size: V2ButtonSize.sm,
                                label: context.tr('app_native.ui.logs_files.s029'),
                                onPressed: !_busy && _qqNextCursor.isNotEmpty
                                    ? () => _loadQqMaterials(
                                          _selectedQqAdapterId,
                                          cursors: [
                                            ..._qqCursors,
                                            _qqNextCursor,
                                          ],
                                        )
                                    : null,
                              ),
                            ],
                          ),
                        ],
                      ],

    ]);
  }
}
