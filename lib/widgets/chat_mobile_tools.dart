import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

typedef ChatMobileTool = (IconData icon, String label, VoidCallback action);

class ChatMobileTools extends StatefulWidget {
  const ChatMobileTools({super.key, required this.pages, required this.height});

  final List<List<ChatMobileTool>> pages;
  final double height;

  @override
  State<ChatMobileTools> createState() => _ChatMobileToolsState();
}

class _ChatMobileToolsState extends State<ChatMobileTools> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final pageCount = widget.pages.length;
    return SizedBox(
      height: widget.height,
      child: Column(
        children: [
          Expanded(
            child: PageView.builder(
              key: const ValueKey('chat-mobile-tools-pages'),
              itemCount: pageCount,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (_, page) => LayoutBuilder(
                builder: (_, constraints) {
                  final tools = widget.pages[page];
                  return GridView.count(
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 4,
                    mainAxisExtent: constraints.maxHeight / 2,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    children: [
                      for (final (icon, label, action) in tools)
                        InkWell(
                          onTap: action,
                          borderRadius: BorderRadius.circular(tokens.r(10)),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon, size: 23, color: tokens.foreground),
                              const SizedBox(height: 5),
                              Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: tokens.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          if (pageCount > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var index = 0; index < pageCount; index++)
                    Container(
                      width: index == _page ? 12 : 5,
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: index == _page
                            ? tokens.primary
                            : tokens.hairline,
                        borderRadius: BorderRadius.circular(tokens.r(2.5)),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
