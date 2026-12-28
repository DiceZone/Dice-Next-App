import 'dart:ui' as ui;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../../log_render/log_message.dart';
import '../../../log_render/log_model.dart';
import '../../../log_render/log_viewer_controller.dart';
import '../../../theme/app_tokens.dart';
import '../../../utils/local_file_io.dart';
import '../../../widgets/confirm_dialog.dart';
import '../../../widgets/overflow_text.dart';
import '../../../widgets/v2_ui.dart';
import '../../personalization_settings_view.dart';
import '../groups_players_pages.dart' show showDataToast;
import '../shared_detail_views.dart';
import 'log_avatar.dart';

/// Display options; changes apply at once.
Future<void> showLogOptions(BuildContext context, LogViewerController log) =>
    showStudioDesktopModal<void>(
      context,
      title: context.tr('log_viewer.options'),
      maxWidth: 480,
      maxHeight: 660,
      child: ListenableBuilder(
        listenable: log,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: StudioGroupedSection(
            footer: context.tr('app_native.log_viewer.options_help'),
            children: [
              for (final option in LogOption.values)
                StudioGroupedRow(
                  title: context.tr('log_viewer.opt_${option.name}'),
                  subtitle: context.tr('log_viewer.opt_${option.name}_help'),
                  subtitleMaxLines: 3,
                  onTap: () => log.setOption(
                    option,
                    !log.store.options.contains(option),
                  ),
                  trailing: V2Switch(
                    value: log.store.options.contains(option),
                    onChanged: (on) => log.setOption(option, on),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

/// Characters of the log; changes apply at once.
Future<void> showLogCharacters(BuildContext context, LogViewerController log) =>
    showStudioDesktopModal<void>(
      context,
      title: context.tr('log_viewer.characters'),
      maxWidth: 720,
      maxHeight: 720,
      child: ListenableBuilder(
        listenable: log,
        builder: (context, _) => _Characters(log: log),
      ),
    );

enum _CharacterAction { rename, link, unlink, upload, restore, delete }

class _Characters extends StatelessWidget {
  const _Characters({required this.log});

  final LogViewerController log;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final doc = log.doc;
    final links = doc.links.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final inner = constraints.maxWidth - 32;
        final width = inner >= 520 ? (inner - gap) / 2 : inner;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('app_native.log_viewer.characters_help'),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: tokens.mutedForeground,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    icon: links > 0 ? LucideIcons.unlink : LucideIcons.link2,
                    label: links > 0
                        ? context.tr('log_viewer.unlink_all', {
                            'count': '$links',
                          })
                        : context.tr('log_viewer.link_same'),
                    onPressed: links > 0
                        ? () => log.update((doc) => doc.copyWith(links: {}))
                        : doc.hasSameAccount
                        ? () => log.update((doc) => doc.linkSameAccount())
                        : null,
                  ),
                  V2Button(
                    variant: V2ButtonVariant.outline,
                    icon: LucideIcons.palette,
                    label: context.tr('log_viewer.reset_colors'),
                    onPressed: doc.characters.isEmpty ? null : log.resetColors,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (doc.characters.isEmpty)
                Text(
                  context.tr('log_viewer.no_characters'),
                  style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
                ),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final who in doc.characters)
                    SizedBox(
                      key: ValueKey(who.key),
                      width: width,
                      child: _CharacterCard(log: log, who: who),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CharacterCard extends StatelessWidget {
  const _CharacterCard({required this.log, required this.who});

  final LogViewerController log;
  final LogCharacter who;

  LogCharacter? get _target {
    final key = log.doc.links[who.key];
    return key == null
        ? null
        : log.doc.characters.where((other) => other.key == key).firstOrNull;
  }

  Future<void> _rename(BuildContext context) async {
    final name = await showStudioInputDialog(
      context,
      title: context.tr('log_viewer.character_name'),
      description: context.tr('app_native.log_viewer.rename_help', {
        'name': who.name,
      }),
      initialValue: who.name,
      validator: (value) => value.trim().isEmpty
          ? context.tr('app_native.log_viewer.name_required')
          : null,
    );
    if (name != null) log.update((doc) => doc.rename(who.key, name.trim()));
  }

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showDestructiveConfirm(
      context,
      title: context.tr('log_viewer.delete_title', {'name': who.name}),
      message: context.tr('log_viewer.delete_desc'),
      confirmLabel: context.tr('common.delete'),
    );
    if (confirmed) log.update((doc) => doc.removeCharacter(who.key));
  }

  Future<void> _uploadAvatar(BuildContext context) async {
    final file = await pickLocalFile(
      context,
      title: context.tr('log_viewer.avatar_upload'),
      extensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
    );
    if (file == null || !context.mounted) return;
    final ui.Image image;
    try {
      final codec = await ui.instantiateImageCodec(file.bytes);
      image = (await codec.getNextFrame()).image;
      codec.dispose();
    } catch (_) {
      if (context.mounted) {
        showDataToast(context, context.tr('log_viewer.avatar_invalid'));
      }
      return;
    }
    try {
      if (!context.mounted) return;
      final cropped = await showAvatarCropper(context, image);
      if (cropped == null) return;
      final saved = await log.setAvatar(who.account, cropped);
      if (!saved && context.mounted) {
        showDataToast(context, context.tr('app_native.log_viewer.avatar_fail'));
      }
    } finally {
      // The cropper still shows it while it closes.
      Future<void>.delayed(const Duration(seconds: 1), image.dispose);
    }
  }

  Future<void> _link(BuildContext context) async {
    final to = await showStudioPopoverMenu<CharacterKey>(
      context: context,
      alignRight: true,
      minWidth: 220,
      entries: [
        StudioPopoverHeader(title: context.tr('log_viewer.link')),
        for (final other in log.doc.characters)
          if (other.key != who.key && !log.doc.links.containsKey(other.key))
            StudioPopoverItem(
              value: other.key,
              label: other.account.isEmpty
                  ? other.name
                  : '${other.name}（${other.account}）',
            ),
      ],
    );
    if (to != null) log.update((doc) => doc.link(who.key, to));
  }

  Future<void> _openMenu(BuildContext context) async {
    final linked = _target != null;
    final others = log.doc.characters.any(
      (other) => other.key != who.key && !log.doc.links.containsKey(other.key),
    );
    final action = await showStudioPopoverMenu<_CharacterAction>(
      context: context,
      alignRight: true,
      entries: [
        StudioPopoverItem(
          value: _CharacterAction.rename,
          label: context.tr('app_native.log_viewer.rename'),
          icon: LucideIcons.pencil,
        ),
        if (linked)
          StudioPopoverItem(
            value: _CharacterAction.unlink,
            label: context.tr('log_viewer.unlink'),
            icon: LucideIcons.unlink,
          )
        else
          StudioPopoverItem(
            value: _CharacterAction.link,
            label: context.tr('log_viewer.link'),
            icon: LucideIcons.link2,
            enabled: others,
          ),
        const StudioPopoverDivider(),
        StudioPopoverItem(
          value: _CharacterAction.upload,
          label: context.tr('log_viewer.avatar_upload'),
          icon: LucideIcons.imageUp,
          enabled: who.account.isNotEmpty,
        ),
        if (log.store.avatars.containsKey(who.account))
          StudioPopoverItem(
            value: _CharacterAction.restore,
            label: context.tr('log_viewer.avatar_reset'),
            icon: LucideIcons.rotateCcw,
          ),
        const StudioPopoverDivider(),
        StudioPopoverItem(
          value: _CharacterAction.delete,
          label: context.tr('log_viewer.delete_character'),
          icon: LucideIcons.trash2,
          destructive: true,
        ),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _CharacterAction.rename:
        await _rename(context);
      case _CharacterAction.link:
        await _link(context);
      case _CharacterAction.unlink:
        log.update((doc) => doc.unlink(who.key));
      case _CharacterAction.upload:
        await _uploadAvatar(context);
      case _CharacterAction.restore:
        await log.setAvatar(who.account, null);
      case _CharacterAction.delete:
        await _delete(context);
    }
  }

  void _pickColor(BuildContext context) => showStudioDesktopModal<void>(
    context,
    title: '${who.name} · ${context.tr('log_viewer.color')}',
    maxWidth: 420,
    maxHeight: 460,
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: HsvColorPickerPage(
        title: '',
        footer: '',
        initialColor: log.colorOf(who.key),
        onApply: (color) => log.setColor(who.key, color.toARGB32() & 0xFFFFFF),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final target = _target;
    final hidden = who.role == LogRole.hidden;
    final color = log.colorOf((target ?? who).key);
    final hideLabel = context.tr(
      hidden ? 'log_viewer.show' : 'log_viewer.hide',
    );
    return V2Card(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Opacity(
                opacity: hidden ? 0.4 : 1,
                child: LogAvatar(
                  name: who.name,
                  account: who.account,
                  color: color,
                  uploaded: log.store.avatars[who.account],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OverflowText(
                      who.name,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                    if (who.account.isNotEmpty)
                      OverflowText(
                        who.account,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.mutedForeground,
                        ),
                      ),
                  ],
                ),
              ),
              V2Button(
                key: ValueKey(('log-hide', who.key)),
                variant: V2ButtonVariant.ghost,
                size: V2ButtonSize.icon,
                icon: hidden ? LucideIcons.eyeOff : LucideIcons.eye,
                tooltip: hideLabel,
                onPressed: () => log.toggleHidden(who),
              ),
              Builder(
                builder: (anchor) => V2Button(
                  key: ValueKey(('log-more', who.key)),
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.icon,
                  icon: LucideIcons.ellipsis,
                  tooltip: context.tr('common.more_actions'),
                  onPressed: () => _openMenu(anchor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (target != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                context.tr('log_viewer.linked_to', {'name': target.name}),
                style: TextStyle(fontSize: 13, color: tokens.foreground),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: V2Select<LogRole>(
                    value: who.role,
                    tonal: true,
                    options: [
                      for (final role in LogRole.values)
                        V2SelectOption(
                          value: role,
                          label: context.tr('log_viewer.role_${role.name}'),
                        ),
                    ],
                    onChanged: (role) => log.setRole(who.key, role),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: context.tr('log_viewer.color'),
                  child: InkWell(
                    key: ValueKey(('log-color', who.key)),
                    borderRadius: BorderRadius.circular(tokens.r(8)),
                    onTap: () => _pickColor(context),
                    child: Container(
                      width: 40,
                      height: 40,
                      padding: const EdgeInsets.all(9),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
