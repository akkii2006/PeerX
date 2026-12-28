import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/mail/mail_box.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import 'mail_thread.dart' show mailDarkJs;

/// What the cursor is sitting in: shown as lit buttons.
class EditorState {
  final bool bold, italic, underline, strike, bullets, numbers, quote;
  const EditorState({this.bold = false, this.italic = false, this.underline = false, this.strike = false, this.bullets = false, this.numbers = false, this.quote = false});
}

/// The body of an email, with formatting (an editable page). Where pages
/// can't run (tests), a plain text box.
class MailEditor extends StatefulWidget {
  final String html;
  final String quote;
  final void Function(String html, String text) onChanged;
  final ValueChanged<bool>? onFocus;
  final ValueChanged<EditorState>? onState;
  const MailEditor({super.key, required this.html, this.quote = '', required this.onChanged, this.onFocus, this.onState});

  static bool get available => WebViewPlatform.instance != null;

  @override
  State<MailEditor> createState() => MailEditorState();
}

String _js(String s) => jsonEncode(s);

class MailEditorState extends State<MailEditor> {
  WebViewController? _web;
  TextEditingController? _plain;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    if (!MailEditor.available) {
      _plain = TextEditingController(text: htmlToText(widget.html));
      _plain!.addListener(() {
        final t = _plain!.text;
        widget.onChanged(const HtmlEscape(HtmlEscapeMode.element).convert(t).replaceAll('\n', '<br>'), t);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_web == null && MailEditor.available) _build(context.px);
  }

  @override
  void dispose() {
    _plain?.dispose();
    super.dispose();
  }

  void _build(PxColors c) {
    final dark = c.isDark;
    String hex(Color x) => '#${(x.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final style = 'html,body{margin:0;padding:0;background:transparent;height:100%}'
        'body{font:17px/1.45 -apple-system,system-ui,sans-serif;color:${hex(c.label)};-webkit-text-size-adjust:100%;word-wrap:break-word;overflow-wrap:anywhere}'
        '#ed{min-height:calc(100% - 24px);padding:12px 16px;outline:none;caret-color:${hex(c.accent)}}'
        '#ed:empty:before{content:"";}a{color:${hex(c.accent)}}img{max-width:100%;height:auto}'
        'blockquote{margin:4px 0 4px 2px;border-left:3px solid ${hex(c.separator)};padding-left:10px;color:${hex(c.secondaryLabel)}}'
        'hr{border:none;border-top:1px solid ${hex(c.separator)};margin:12px 0}'
        '#qb{display:inline-block;margin:0 16px 12px;padding:0 10px;border-radius:8px;background:${hex(c.fill)};color:${hex(c.secondaryLabel)};font-weight:700;letter-spacing:1px}'
        '#q{display:none;padding:0 16px 16px;color:${hex(c.secondaryLabel)}}#q.on{display:block}'
        'ul.px-check{list-style:none;padding-left:2px}ul.px-check>li{position:relative;padding-left:30px;margin:4px 0}'
        'ul.px-check>li:before{content:"";position:absolute;left:0;top:2px;width:18px;height:18px;border:2px solid ${hex(c.tertiaryLabel)};border-radius:50%}'
        'ul.px-check>li.done{color:${hex(c.secondaryLabel)};text-decoration:line-through}'
        'ul.px-check>li.done:before{background:${hex(c.accent)};border-color:${hex(c.accent)};box-shadow:inset 0 0 0 3px ${hex(c.background)}}'
        ':root{color-scheme:${dark ? 'dark' : 'light'}}';
    final quote = widget.quote.isEmpty ? '' : '<div id="qb" contenteditable="false">•••</div><div id="q" contenteditable="false">${widget.quote}</div>';
    final js = '''
var ed=document.getElementById('ed'),R=null,T=null;
document.execCommand('styleWithCSS',false,true);document.execCommand('defaultParagraphSeparator',false,'div');
function save(){var s=getSelection();if(s.rangeCount&&ed.contains(s.anchorNode))R=s.getRangeAt(0).cloneRange()}
function back(){ed.focus();if(R){var s=getSelection();s.removeAllRanges();s.addRange(R)}}
function text(){var c=ed.cloneNode(true);var g=c.querySelectorAll('.px-sig');for(var i=0;i<g.length;i++)g[i].remove();return c.innerText}
function send(){clearTimeout(T);T=setTimeout(function(){PxE.postMessage(JSON.stringify({t:'c',h:ed.innerHTML,x:text()}))},250)}
function st(){var q=false,n=getSelection().anchorNode;while(n&&n!==ed){if(n.nodeName=='BLOCKQUOTE')q=true;n=n.parentNode}
PxE.postMessage(JSON.stringify({t:'s',b:document.queryCommandState('bold'),i:document.queryCommandState('italic'),u:document.queryCommandState('underline'),s:document.queryCommandState('strikeThrough'),ul:document.queryCommandState('insertUnorderedList'),ol:document.queryCommandState('insertOrderedList'),q:q}))}
ed.addEventListener('input',send);
ed.addEventListener('click',function(e){var li=e.target.closest&&e.target.closest('ul.px-check>li');if(li&&e.clientX-li.getBoundingClientRect().left<28){li.classList.toggle('done');e.preventDefault();send()}});
document.addEventListener('selectionchange',function(){save();st()});
ed.addEventListener('focus',function(){PxE.postMessage('{"t":"f","v":1}')});
ed.addEventListener('blur',function(){PxE.postMessage('{"t":"f","v":0}')});
var Y0=null;document.addEventListener('touchstart',function(e){Y0=e.touches.length==1?e.touches[0].clientY:null},{passive:true});
document.addEventListener('touchmove',function(e){if(Y0!==null&&document.activeElement===ed&&e.touches[0].clientY-Y0>50){ed.blur();Y0=null}},{passive:true});
window.pxBlur=function(){ed.blur()};
window.px=function(cmd,v){back();if(cmd=='quote'){var inq=false,n=getSelection().anchorNode;while(n&&n!==ed){if(n.nodeName=='BLOCKQUOTE')inq=true;n=n.parentNode}document.execCommand('formatBlock',false,inq?'div':'blockquote')}
else if(cmd=='link'){var u=v.u,t=v.t;var s=getSelection();if(!s.rangeCount||s.isCollapsed){var a=document.createElement('a');a.href=u;a.textContent=t||u;var r=s.getRangeAt(0);r.insertNode(a);r.setStartAfter(a);r.collapse(true);s.removeAllRanges();s.addRange(r)}else document.execCommand('createLink',false,u)}
else if(cmd=='hr'){document.execCommand('insertHTML',false,'<hr><div><br></div>')}
else if(cmd=='check'){var n0=getSelection().anchorNode;var ul0=n0&&(n0.nodeType==1?n0:n0.parentElement).closest('ul');if(ul0&&ul0.classList.contains('px-check')){document.execCommand('insertUnorderedList')}else{if(!ul0)document.execCommand('insertUnorderedList');var n1=getSelection().anchorNode;var ul1=n1&&(n1.nodeType==1?n1:n1.parentElement).closest('ul');if(ul1)ul1.classList.add('px-check')}}
else if(cmd=='clear'){document.execCommand('removeFormat');document.execCommand('unlink')}
else document.execCommand(cmd,false,v===undefined?null:v);save();st();send()};
var qb=document.getElementById('qb');if(qb)qb.addEventListener('click',function(){document.getElementById('q').classList.toggle('on')});
${dark && widget.quote.isNotEmpty ? '$mailDarkJs;try{pxDark(document.getElementById("q"))}catch(e){}' : ''}
PxE.postMessage('{"t":"r"}');
''';
    final nonce = base64Url.encode(List.generate(12, (_) => Random.secure().nextInt(256)));
    final doc = '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">'
        "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:; script-src 'nonce-$nonce'\">"
        '<style>$style</style></head><body><div id="ed" contenteditable="true" autocorrect="on" autocapitalize="sentences" spellcheck="true">${widget.html}</div>$quote<script nonce="$nonce">$js</script></body></html>';
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel('PxE', onMessageReceived: (m) {
        final j = jsonDecode(m.message) as Map<String, dynamic>;
        switch (j['t']) {
          case 'c':
            widget.onChanged(j['h'] as String? ?? '', j['x'] as String? ?? '');
          case 's':
            widget.onState?.call(EditorState(bold: j['b'] == true, italic: j['i'] == true, underline: j['u'] == true, strike: j['s'] == true, bullets: j['ul'] == true, numbers: j['ol'] == true, quote: j['q'] == true));
          case 'f':
            widget.onFocus?.call(j['v'] == 1);
          case 'r':
            if (mounted) setState(() => _ready = true);
        }
      })
      ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (r) => r.url == 'about:blank' || r.url.startsWith('data:') ? NavigationDecision.navigate : NavigationDecision.prevent))
      ..loadHtmlString(doc);
  }

  /// Runs a formatting command where the cursor is.
  /// Puts the keyboard away (the editor is a web page: Flutter's own
  /// unfocus doesn't reach it).
  Future<void> blur() async {
    try {
      await _web?.runJavaScript('pxBlur()');
    } catch (_) {}
  }

  Future<void> run(String cmd, [Object? value]) async {
    Haptics.tick();
    final web = _web;
    if (web == null) return;
    await web.runJavaScript('px(${_js(cmd)}${value == null ? '' : ',${jsonEncode(value)}'})');
  }

  Future<void> focus() async => _web?.runJavaScript('back()');

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    if (_plain != null) {
      return CupertinoTextField(
        key: const ValueKey('mail-compose-body'),
        controller: _plain,
        decoration: null,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 12),
        style: PxType.body.copyWith(color: c.label),
      );
    }
    return AnimatedOpacity(opacity: _ready ? 1 : 0, duration: const Duration(milliseconds: 120), child: WebViewWidget(key: const ValueKey('mail-compose-body'), controller: _web!));
  }
}

/// The "Aa" bar above the keyboard.
class MailFormatBar extends StatelessWidget {
  final EditorState state;
  final void Function(String cmd, [Object? value]) run;
  final VoidCallback onLink;
  /// Notes: a checklist button too.
  final bool checklist;
  const MailFormatBar({super.key, required this.state, required this.run, required this.onLink, this.checklist = false});

  static const textColours = [Color(0xFF000000), Color(0xFF8E8E93), Color(0xFFFF3B30), Color(0xFFFF9500), Color(0xFFFFCC00), Color(0xFF34C759), Color(0xFF00C7BE), Color(0xFF007AFF), Color(0xFF5856D6), Color(0xFFAF52DE), Color(0xFFFF2D55), Color(0xFFFFFFFF)];
  static const highlights = [Color(0xFFFFF59D), Color(0xFFC8E6C9), Color(0xFFB3E5FC), Color(0xFFF8BBD0), Color(0xFFFFE0B2), Color(0xFFE1BEE7)];

  String _hex(Color x) => '#${(x.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  Future<void> _colours(BuildContext context, {required bool highlight}) async {
    final c = context.px;
    final list = highlight ? highlights : textColours;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, MediaQuery.of(ctx).padding.bottom + Space.l),
        decoration: BoxDecoration(color: c.elevated, borderRadius: const BorderRadius.vertical(top: Radius.circular(20))),
        child: Material(
          color: Colors.transparent,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(highlight ? 'Highlight' : 'Text colour', style: PxType.headline.copyWith(color: c.label)),
            const SizedBox(height: Space.m),
            Wrap(spacing: 12, runSpacing: 12, children: [
              if (highlight)
                _swatch(ctx, c, null, () => run('hiliteColor', 'transparent')),
              for (final col in list) _swatch(ctx, c, col, () => run(highlight ? 'hiliteColor' : 'foreColor', _hex(col))),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _swatch(BuildContext ctx, PxColors c, Color? col, VoidCallback onTap) => GestureDetector(
        onTap: () {
          Navigator.pop(ctx);
          onTap();
        },
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: col ?? c.fill, shape: BoxShape.circle, border: Border.all(color: c.separator, width: 1)),
          child: col == null ? Icon(CupertinoIcons.nosign, size: 18, color: c.secondaryLabel) : null,
        ),
      );

  Future<void> _size(BuildContext context) async {
    final c = context.px;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          for (final (label, v, px) in const [('Small', '2', 13.0), ('Normal', '3', 17.0), ('Large', '5', 22.0), ('Huge', '6', 28.0)])
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                run('fontSize', v);
              },
              child: Text(label, style: TextStyle(fontSize: px, color: c.label)),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget b(String key, Widget icon, VoidCallback onTap, {bool on = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: GestureDetector(
            key: ValueKey('mail-fmt-$key'),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 40,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: on ? c.accent.withOpacity(0.16) : Colors.transparent, borderRadius: BorderRadius.circular(9)),
              child: IconTheme(data: IconThemeData(color: on ? c.accent : c.label, size: 20), child: DefaultTextStyle(style: TextStyle(color: on ? c.accent : c.label, fontSize: 18), child: icon)),
            ),
          ),
        );
    Widget sep() => Container(width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 4), color: c.separator);
    return SizedBox(
      height: 44,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.s), children: [
        b('b', const Text('B', style: TextStyle(fontWeight: FontWeight.w800)), () => run('bold'), on: state.bold),
        b('i', const Text('I', style: TextStyle(fontStyle: FontStyle.italic, fontFamily: 'Georgia')), () => run('italic'), on: state.italic),
        b('u', const Text('U', style: TextStyle(decoration: TextDecoration.underline)), () => run('underline'), on: state.underline),
        b('s', const Text('S', style: TextStyle(decoration: TextDecoration.lineThrough)), () => run('strikeThrough'), on: state.strike),
        sep(),
        b('size', const Icon(CupertinoIcons.textformat_size), () => _size(context)),
        b('color', const Icon(CupertinoIcons.paintbrush), () => _colours(context, highlight: false)),
        b('hl', const Icon(Icons.border_color_outlined), () => _colours(context, highlight: true)),
        sep(),
        if (checklist) b('check', const Icon(CupertinoIcons.checkmark_circle), () => run('check')),
        b('ul', const Icon(CupertinoIcons.list_bullet), () => run('insertUnorderedList'), on: state.bullets),
        b('ol', const Icon(CupertinoIcons.list_number), () => run('insertOrderedList'), on: state.numbers),
        b('quote', const Icon(CupertinoIcons.text_quote), () => run('quote'), on: state.quote),
        b('hr', const Icon(CupertinoIcons.minus), () => run('hr')),
        b('link', const Icon(CupertinoIcons.link), onLink),
        sep(),
        b('clear', const Icon(Icons.format_clear), () => run('clear')),
      ]),
    );
  }
}
