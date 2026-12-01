import 'package:material_ui/material_ui.dart';

import 'chat_page.dart';

/// Compatibility wrapper keeping `PlaygroundPage` backed by the unified native
/// QQ/CatOfficial-style [ChatPage] pre-opened to the Playground Group room.
class PlaygroundPage extends StatelessWidget {
  const PlaygroundPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const ChatPage(initialRoomId: 'sim:group');
  }
}
