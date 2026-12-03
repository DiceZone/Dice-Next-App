import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../theme/app_tokens.dart';
import 'brand_icons.dart';
import 'entity_avatar.dart';

class AdapterAvatar extends StatelessWidget {
  const AdapterAvatar({super.key, required this.adapter, required this.size});

  final BotAdapter adapter;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final fallback = Container(
      decoration: BoxDecoration(
        color: tokens.card,
        shape: BoxShape.circle,
        border: Border.all(color: tokens.hairline),
      ),
      alignment: Alignment.center,
      child: PlatformSvgIcon(platform: adapter.type, size: size * 0.475),
    );

    String? qqPortrait(String? id) => entityAvatarUrl(
          group: false,
          id: id?.trim() ?? '',
          platform: 'onebot_v11',
        );

    final qqAvatar = switch (adapter.type) {
      'onebot_v11' || 'milky' || 'openopq' =>
        qqPortrait(adapter.loginId) ?? qqPortrait(adapter.qqNumber),
      'qq_official' => qqPortrait(adapter.qqNumber),
      _ => null,
    };
    final avatar = entityAvatarUrl(
      group: false,
      id: '',
      platform: adapter.type,
      avatarUrl: adapter.avatarUrl,
    );

    Widget photo(String url, Widget onError) => Image.network(
          url,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          frameBuilder: (_, child, frame, sync) =>
              frame != null || sync ? child : fallback,
          errorBuilder: (_, _, _) => onError,
        );

    final qqPhoto = qqAvatar == null ? fallback : photo(qqAvatar, fallback);
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: avatar == null || avatar == qqAvatar
            ? qqPhoto
            : photo(avatar, qqPhoto),
      ),
    );
  }
}
