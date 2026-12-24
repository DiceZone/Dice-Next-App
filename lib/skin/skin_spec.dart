/// 皮肤规范（格式 1）。
///
/// 完整说明在 WebUI 仓库的 `skins/SPEC.md`，零件与默认值以那里的
/// `src/skin/spec.ts` 为准。`test/skin_test.dart` 会核对两边是否一致。
library;

const int skinFormat = 1;

/// 由低到高：同时处于多个状态时，以排在后面的为准。
enum SkinState { hover, selected, pressed, focus, disabled }

enum SkinMode { light, dark }

const Map<SkinMode, Map<String, String>> skinDefaultColors = {
  SkinMode.light: {
    'background': '#F6F7F9', 'foreground': '#252A37', 'card': '#FFFFFF', 'cardForeground': '#252A37',
    'popover': '#FFFFFF', 'popoverForeground': '#252A37', 'primary': '#3A3DEE', 'primaryForeground': '#F8FAFC',
    'secondary': '#F0F2F4', 'secondaryForeground': '#252A37', 'muted': '#F0F2F4', 'mutedForeground': '#6B7280',
    'accent': '#EEEFF2', 'accentForeground': '#252A37', 'destructive': '#EF4444', 'destructiveForeground': '#F8FAFC',
    'border': '#DFE2E7', 'input': '#D1D4DC', 'ring': '#3A3DEE',
    'sidebar': '#FFFFFF', 'success': '#22C55E', 'warning': '#F59E0B', 'info': '#3B82F6',
  },
  SkinMode.dark: {
    'background': '#13151B', 'foreground': '#EBECEF', 'card': '#1A1D23', 'cardForeground': '#EBECEF',
    'popover': '#1E2229', 'popoverForeground': '#EBECEF', 'primary': '#5659F0', 'primaryForeground': '#0F172A',
    'secondary': '#272B34', 'secondaryForeground': '#EBECEF', 'muted': '#272B34', 'mutedForeground': '#9DA3AF',
    'accent': '#2C303A', 'accentForeground': '#EBECEF', 'destructive': '#7F1D1D', 'destructiveForeground': '#F8FAFC',
    'border': '#31353F', 'input': '#3E4451', 'ring': '#5659F0',
    'sidebar': '#1A1D23', 'success': '#22C55E', 'warning': '#F59E0B', 'info': '#3B82F6',
  },
};

/// primaryText 是强调文字与图标的颜色，未填写时等于 primary。
final List<String> skinColorKeys = [...skinDefaultColors[SkinMode.light]!.keys, 'primaryText'];

class SkinPartSpec {
  const SkinPartSpec(this.allows, [this.states = const []]);
  final List<String> allows;
  final List<SkinState> states;
}

const _box = ['fill', 'text', 'border', 'shape', 'image', 'texture', 'marks', 'shadow', 'font'];
const _flat = ['fill', 'text', 'border', 'texture', 'marks', 'font'];
const _header = ['fill', 'border', 'shape', 'image', 'texture', 'marks', 'pad'];
const _title = ['fill', 'text', 'shape', 'texture', 'marks', 'font', 'pad'];
const _button = [SkinState.hover, SkinState.pressed, SkinState.focus, SkinState.disabled];

const Map<String, SkinPartSpec> skinParts = {
  'page': SkinPartSpec(_flat),
  'sidebar': SkinPartSpec(_flat),
  'topbar': SkinPartSpec(_flat),
  'nav.item': SkinPartSpec(_box, [SkinState.hover, SkinState.selected, SkinState.pressed, SkinState.focus]),
  'page.header': SkinPartSpec(_header),
  'page.title': SkinPartSpec(_title),
  'section.title': SkinPartSpec(_title),
  'card': SkinPartSpec(_box),
  'row': SkinPartSpec(_flat, [SkinState.hover, SkinState.pressed]),
  'button.primary': SkinPartSpec(_box, _button),
  'button.secondary': SkinPartSpec(_box, _button),
  'button.outline': SkinPartSpec(_box, _button),
  'button.ghost': SkinPartSpec(_box, _button),
  'button.destructive': SkinPartSpec(_box, _button),
  'input': SkinPartSpec(_box, [SkinState.hover, SkinState.focus, SkinState.disabled]),
  'switch': SkinPartSpec(_box, [SkinState.selected, SkinState.focus, SkinState.disabled]),
  'switch.thumb': SkinPartSpec(_box, [SkinState.selected, SkinState.disabled]),
  'checkbox': SkinPartSpec(_box, [SkinState.hover, SkinState.selected, SkinState.focus, SkinState.disabled]),
  'tabs': SkinPartSpec(_box),
  'tabs.item': SkinPartSpec(_box, [SkinState.hover, SkinState.selected, SkinState.focus, SkinState.disabled]),
  'badge.neutral': SkinPartSpec(_box),
  'badge.primary': SkinPartSpec(_box),
  'badge.success': SkinPartSpec(_box),
  'badge.warning': SkinPartSpec(_box),
  'badge.danger': SkinPartSpec(_box),
  'badge.info': SkinPartSpec(_box),
  'dialog': SkinPartSpec(_box),
  'menu': SkinPartSpec(_box),
  'menu.item': SkinPartSpec(_box, [SkinState.hover, SkinState.selected, SkinState.disabled]),
  'tooltip': SkinPartSpec(_box),
  'toast': SkinPartSpec(_box),
  'progress': SkinPartSpec(_box),
  'progress.bar': SkinPartSpec(_box),
  'table.header': SkinPartSpec(_flat),
  'table.row': SkinPartSpec(_flat, [SkinState.hover, SkinState.selected]),
};

/// 各种底纹的最小、最大与默认大小。
const Map<String, (double, double, double)> skinTextureSizes = {
  'dots': (3, 64, 12), 'grid': (3, 64, 12), 'stripes': (3, 64, 12), 'cross': (8, 96, 32), 'checker': (3, 64, 12),
  'contour': (200, 1200, 640), 'halftone': (4, 24, 8),
};

/// 半调网点由边缘向内逐行缩小的行数。
const int skinHalftoneRows = 14;

const int skinMaxMarks = 8;

/// 装饰文字里代表当前页面英文名称的写法，只能用在 page.header。
const String skinPageName = '{page}';

/// 页面名称最多占页首宽度的比例，避免在窄屏上压住标题。
const double skinPageNameSpan = 0.62;

/// 装饰文字可以使用的字符；其余字符会被去掉。
const String skinTextChars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#%&()+-./:<>?[]_|'*= ";

/// 分组：只用来被同名零件继承，自身不对应界面元素。
const skinGroups = ['button', 'badge'];
