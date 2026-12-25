/// 皮肤规范（格式 1）。
///
/// 完整说明在 WebUI 仓库的 `skins/SPEC.md`，零件与默认值以那里的
/// `src/skin/spec.ts` 为准。`test/skin_test.dart` 会核对两边是否一致。
library;

const int skinFormat = 1;

/// 由低到高：同时处于多个状态时，以排在后面的为准。
///
/// scrolled 是页面向下滚动后的顶栏，只在 WebUI 使用。
enum SkinState { hover, selected, pressed, focus, disabled, scrolled }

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

/// 未填写时沿用另一个颜色，排在后面的可以引用前面的。primaryText 是强调文字与图标的颜色；
/// load 三项是占用率的进度条与折线，依次为低于 70%、低于 90%、90% 以上；chart 三项是其余折线。
const Map<String, String> skinColorFallbacks = {
  'primaryText': 'primary', 'loadLow': 'success', 'loadMedium': 'warning', 'loadHigh': 'destructive',
  'chart1': 'primaryText', 'chart2': 'info', 'chart3': 'warning',
};
final List<String> skinColorKeys = [...skinDefaultColors[SkinMode.light]!.keys, ...skinColorFallbacks.keys];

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
const _active = [..._box, 'motion'];
const _sign = ['fill', 'border', 'motion', 'symbol'];

const Map<String, SkinPartSpec> skinParts = {
  'page': SkinPartSpec([..._flat, 'effects']),
  'sidebar': SkinPartSpec(_flat),
  'topbar': SkinPartSpec([..._flat, 'blur'], [SkinState.scrolled]),
  'brand': SkinPartSpec(['iconColor', 'iconSize', 'text', 'accent', 'font']),
  'breadcrumb': SkinPartSpec(['text', 'accent', 'font']),
  'nav.item': SkinPartSpec(_active, [SkinState.hover, SkinState.selected, SkinState.pressed, SkinState.focus]),
  'nav.destructive': SkinPartSpec(_active, [SkinState.hover, SkinState.selected, SkinState.pressed, SkinState.focus]),
  'page.header': SkinPartSpec(_header),
  'page.title': SkinPartSpec(_title),
  'section.title': SkinPartSpec(_title),
  'card': SkinPartSpec(_box),
  'row': SkinPartSpec(_flat, [SkinState.hover, SkinState.pressed]),
  'button.primary': SkinPartSpec(_active, _button),
  'button.secondary': SkinPartSpec(_active, _button),
  'button.outline': SkinPartSpec(_active, _button),
  'button.ghost': SkinPartSpec(_active, _button),
  'button.destructive': SkinPartSpec(_active, _button),
  'button.step': SkinPartSpec(_active, _button),
  'input': SkinPartSpec(_active, [SkinState.hover, SkinState.focus, SkinState.disabled]),
  'switch': SkinPartSpec(_box, [SkinState.selected, SkinState.focus, SkinState.disabled]),
  'switch.thumb': SkinPartSpec(_box, [SkinState.selected, SkinState.disabled]),
  'checkbox': SkinPartSpec(_box, [SkinState.hover, SkinState.selected, SkinState.focus, SkinState.disabled]),
  'tabs': SkinPartSpec(_box),
  'tabs.item': SkinPartSpec(_active, [SkinState.hover, SkinState.selected, SkinState.focus, SkinState.disabled]),
  'badge.neutral': SkinPartSpec(_box),
  'badge.primary': SkinPartSpec(_box),
  'badge.success': SkinPartSpec(_box),
  'badge.warning': SkinPartSpec(_box),
  'badge.danger': SkinPartSpec(_box),
  'badge.info': SkinPartSpec(_box),
  'dialog': SkinPartSpec([..._box, 'effects']),
  'dialog.body': SkinPartSpec(_box),
  'overlay': SkinPartSpec(['fill', 'texture', 'blur']),
  'menu': SkinPartSpec(_box),
  'menu.item': SkinPartSpec(_active, [SkinState.hover, SkinState.selected, SkinState.disabled]),
  'tooltip': SkinPartSpec(_box),
  'toast': SkinPartSpec(_box),
  'progress': SkinPartSpec([..._box, 'thickness']),
  'progress.bar': SkinPartSpec(_active),
  'scrollbar': SkinPartSpec(['fill', 'shape', 'thickness'], [SkinState.hover]),
  'loading': SkinPartSpec(['text', 'spinner', 'label']),
  'login': SkinPartSpec(['fill', 'texture', 'marks', 'place', 'effects']),
  'login.card': SkinPartSpec([..._box, 'frame']),
  'sign.new': SkinPartSpec([..._sign, 'label']),
  'sign.alert': SkinPartSpec(_sign),
  'table.header': SkinPartSpec(_flat),
  'table.row': SkinPartSpec(_flat, [SkinState.hover, SkinState.selected]),
};

/// 各种底纹的最小、最大与默认大小。
const Map<String, (double, double, double)> skinTextureSizes = {
  'dots': (3, 64, 12), 'grid': (3, 240, 12), 'lattice': (40, 320, 160), 'stripes': (3, 64, 12), 'hatch': (3, 64, 5), 'cross': (8, 240, 32), 'checker': (3, 64, 12),
  'contour': (200, 1200, 640), 'halftone': (4, 24, 8),
};

/// 半调网点由边缘向内逐行缩小的行数。
const int skinHalftoneRows = 14;

const int skinMaxMarks = 8;

/// 自带图形可以放的位置：四角、四边的中间与正中。
const skinSpots = ['tl', 'top', 'tr', 'left', 'center', 'right', 'bl', 'bottom', 'br'];

/// 自带图形与字体的上限：数量，以及轮廓的长度。
const int skinMostShapes = 48, skinMostFonts = 4, skinMostGlyphs = 400;
const int skinShapeLimit = 16 << 10, skinGlyphLimit = 12 << 10, skinAssetsLimit = 448 << 10, skinAdvanceLimit = 20000;
const (int, int) skinShapeWidth = (20, 20000);

/// 装饰文字里代表当前页面英文名称的写法。
const String skinPageName = '{page}';

/// 可以使用页面名称与页码的零件。
const skinNamedParts = ['page.header', 'login'];

/// 登录页的名称，页码固定为 00。
const String skinLoginName = 'LOGIN';

/// 页面的英文名称，按导航顺序排列；页码就是所在的位置。
const skinPages = [
  'OVERVIEW', 'STATISTICS', 'PLAYGROUND', 'CONNECTIONS', 'REPLIES', 'TEMPLATES', 'COMMANDS', 'HELP', 'MODULES', 'RULES', 'DECKS', 'FILES',
  'GROUPS', 'PLAYERS', 'RECORDS', 'PERMISSIONS', 'MODELS', 'AI CHAT', 'NPC', 'POLISH', 'TRANSLATE', 'KNOWLEDGE', 'SCHEDULES', 'SETTINGS',
  'WEBUI', 'SKIN', 'NOTICES', 'CLOUD', 'MCP', 'PERFORMANCE', 'FEEDBACK', 'BACKUP', 'ROADMAP', 'ABOUT', 'EXTENSIONS', 'DATA', 'CONTROL', 'LOGS',
];

/// 页面名称最多占页首宽度的比例，避免在窄屏上压住标题。
const double skinPageNameSpan = 0.62;

/// 页码组合颜色较实，在页首里最多占的比例；标题会为它让出位置。
const double skinIndexSpan = 0.4;

/// 页码组合的高度与页码字高之比。
const double skinIndexHeight = 0.95;

/// 各种动效一轮的秒数。来回变化的动效以单程计算。
const skinMotionSeconds = {'wipe': .28, 'glow': .25, 'pulse': 1.8, 'pop': .85, 'drive': .85, 'halo': .85, 'tip': 1.6, 'march': .83, 'hop': 1.5};

/// 底纹每秒移动的像素数：英文与箭头。
const double skinWordsSpeed = 15, skinArrowSpeed = 37.6;

/// 可以设置放大幅度的元件，以及默认放大的百分比。
bool skinGrows(String part) => part.startsWith('button') || part == 'tabs.item';
double skinGrowOf(String part) => part == 'tabs.item' ? 10 : 6.5;

/// 动效没有填写颜色时使用的颜色。
String skinMotionColor(String kind) => switch (kind) { 'march' => '#0000003D', 'hop' => '#FFBE5C', _ => r'$primary' };
const String skinHopNext = '#F7C6F2';

/// 过场色块两侧的形状：箭头形、斜边、直边。
const skinSweepEdges = ['arrow', 'slant', 'straight'];

/// 登录卡片的外框：上下带开口的机壳，或只有加宽的卡片。
const skinFrameKinds = ['reel', 'wide'];

/// 元件的动效：wipe 悬停时底色从左侧展开，glow 悬停时发光，pulse 持续的呼吸光。
const skinMotions = ['wipe', 'glow', 'pulse', 'pop'];

/// 进度条的动效：tip 前端留出一小段，缓慢明暗变化；march 深浅相间的箭头条纹向右推进。
const skinBarMotions = ['tip', 'march'];

/// 零件可以使用的动效。
List<String> skinMotionsOf(String part) {
  if (part == 'progress.bar') return skinBarMotions;
  if (part == 'input' || part == 'menu.item') return const ['pop'];
  if (part.startsWith('sign.')) return const ['hop'];
  if (part == 'button.step') return const [...skinMotions, 'drive', 'halo'];
  return part.startsWith('button.') ? const [...skinMotions, 'drive'] : skinMotions;
}
const skinDrifts = ['left', 'right', 'up', 'down', 'tl', 'tr', 'bl', 'br'];
const skinParticles = ['rise', 'fall', 'float', 'link'];

/// 粒子骰子的形状；all 依次变换。
const skinDice = ['all', 'd20', 'd12', 'd10', 'd8', 'd6', 'd4'];

/// 装饰文字与载入文字的字形。line 是细线字母。
const skinFaces = ['bold', 'mono', 'line'];
const skinSpinners = ['ring', 'blocks', 'diamond', 'line', 'bar', 'pill', 'bracket', 'rise'];

/// 自带图形作为载入动画的动作与一轮的秒数；来回变化的以单程计算。
/// spin 旋转，swing 左右摆动，beat 放大缩小，bounce 上下跳动，flip 左右翻转。
const skinSpinMoves = {'spin': 1.6, 'swing': .7, 'beat': .7, 'bounce': .45, 'flip': 1.6};
const skinPlaces = ['left', 'center', 'right'];

/// 装饰文字可以使用的字符；其余字符会被去掉。
const String skinTextChars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#%&()+-./:<>?[]_|'*= ";

/// 分组：只用来被同名零件继承，自身不对应界面元素。
const skinGroups = ['button', 'badge'];

/// 未填写的内容取自另一个零件。
const skinInherits = {'login.card': 'card', 'button.step': 'button.outline'};
