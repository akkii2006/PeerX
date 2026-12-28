import '../../../core/library/media_library.dart';
import '../../../core/messages/disappearing.dart';
import 'context_menu.dart' show liftedMessage;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../core/attachments/attachment.dart';
import '../../../core/chats/formatting.dart';
import '../../../core/identity/identity_service.dart';
import '../../../core/messages/marks.dart';
import '../../../core/messages/reply.dart';
import '../../../core/settings/app_prefs.dart';
import '../../../data/db/database.dart';
import '../../../design/haptics.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/avatar.dart';
import '../../../design/widgets/linkified_text.dart';
import 'attachments.dart';
import 'bubble_shape.dart';
import 'link_card.dart';

/// Colours for one chat's bubbles (a chat can have its own bubble colour).
class BubbleColors {
  final Color mine;
  final Color onMine;
  final Color theirs;
  final Color onTheirs;
  const BubbleColors(this.mine, this.onMine, this.theirs, this.onTheirs);
}

/// One message: the bubble, its tail on the last of a run, the time and
/// ticks inside, tapbacks on the corner, and the gestures (swipe to reply,
/// double tap to react, long press for the menu).
class MessageBubble extends StatefulWidget {
  final Message message;
  final bool mine;
  final bool tail;          // last of a run from the same person
  final bool first;         // first of a run
  final String? senderName; // groups: shown above someone else's first bubble
  final List<AttachmentInfo>? album; // photos sent together with this one
  final int albumIndex;
  final int albumMore; // how many more photos are behind this one
  final Color? senderColor;
  final bool showAvatar;    // groups: small picture beside the last bubble
  final List<Reaction> reactions;
  final BubbleColors colors;
  final bool highlighted;
  final String peerName;
  final GlobalKey bubbleKey;
  final void Function(GlobalKey key) onLongPress;
  final VoidCallback onDoubleTap;
  final VoidCallback? onSwipeReply;
  final void Function(String quotedId)? onQuoteTap;
  final VoidCallback? onReactionsTap;

  const MessageBubble({
    super.key,
    required this.message,
    required this.mine,
    required this.tail,
    required this.first,
    this.senderName,
    this.album,
    this.albumIndex = 0,
    this.albumMore = 0,
    this.senderColor,
    this.showAvatar = false,
    this.reactions = const [],
    required this.colors,
    this.highlighted = false,
    required this.peerName,
    required this.bubbleKey,
    required this.onLongPress,
    required this.onDoubleTap,
    this.onSwipeReply,
    this.onQuoteTap,
    this.onReactionsTap,
  });

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> with SingleTickerProviderStateMixin {
  double _dx = 0;
  bool _armed = false;
  double get _trigger => AppPrefs.instance.d('swipeDistance');

  late final AnimationController _in = AnimationController(vsync: this, duration: AppPrefs.instance.reduceMotion ? Duration.zero : Motion.normal)..forward();

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (widget.onSwipeReply == null) return;
    final dir = AppPrefs.instance.replySwipeLeft ? -1 : 1;
    final next = (_dx + d.delta.dx * dir).clamp(0.0, 96.0);
    final armed = next >= _trigger;
    if (armed && !_armed && AppPrefs.instance.b('swipeHaptic')) Haptics.tick();
    setState(() {
      _dx = next;
      _armed = armed;
    });
  }

  void _dragEnd([_]) {
    if (_armed) widget.onSwipeReply?.call();
    setState(() {
      _dx = 0;
      _armed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final m = widget.message;
    final att = AttachmentInfo.fromRef(m.plaintext);
    final deleted = isDeleted(m.plaintext);
    final reply = parseReply(m.plaintext);
    final bareImage = att != null && (att.kind == 'image' || att.kind == 'video') && !att.pending && !deleted && !isOnceName(att.name);
    final ap = AppPrefs.instance;
    final plain = ap.bubblesOff;
    // With 'align all left', my messages keep their colour but sit on the left.
    final right = widget.mine && !ap.b('leftAlign');
    final bg = plain ? Colors.transparent : (widget.mine ? widget.colors.mine : widget.colors.theirs).withOpacity(ap.bubbleOpacity);
    final customText = widget.mine ? ap.sentTextColor : ap.receivedTextColor;
    final fg = customText != null ? Color(customText) : (plain ? c.label : (widget.mine ? widget.colors.onMine : widget.colors.onTheirs));
    final maxW = MediaQuery.of(context).size.width * ap.bubbleMaxWidth;
    final padV = const [Space.xs + 1, Space.s, Space.m - 2][ap.bubblePadding];
    final padH = const [Space.s + 2, Space.m, Space.l][ap.bubblePadding];
    final font = const [null, 'serif', 'monospace'][ap.chatFont];
    final weight = ap.boldText ? FontWeight.w600 : FontWeight.w400;

    Widget content;
    if (deleted) {
      content = Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(CupertinoIcons.nosign, size: 15, color: fg.withOpacity(0.6)),
        const SizedBox(width: 6),
        Text('This message was deleted', style: PxType.subhead.copyWith(color: fg.withOpacity(0.65), fontStyle: FontStyle.italic)),
      ]);
    } else if (att != null && att.pending) {
      content = ReceivingContent(info: att, transferId: m.messageId, foreground: fg);
    } else if (att != null && att.kind == 'audio') {
      content = VoiceContent(info: att, seed: m.messageId, foreground: fg, messageId: m.messageId);
    } else if (att != null && (att.kind == 'image' || att.kind == 'video') && isOnceName(att.name)) {
      content = OnceContent(info: att, messageId: m.messageId, mine: widget.mine, foreground: fg);
    } else if (att != null && att.kind == 'image' && isStickerName(att.name)) {
      content = StickerContent(info: att);
    } else if (att != null && att.kind == 'video' && isClipName(att.name)) {
      content = ClipContent(info: att);
    } else if (att != null && att.kind == 'image') {
      content = ImageContent(info: att, heroTag: 'img-${m.messageId}', album: widget.album, albumIndex: widget.albumIndex, more: widget.albumMore);
    } else if (att != null && att.kind == 'video') {
      content = VideoContent(info: att, foreground: fg);
    } else if (att != null) {
      content = FileContent(info: att, foreground: fg);
    } else {
      final text = reply?.text ?? m.plaintext ?? '';
      final emojiOnly = AppPrefs.instance.bigEmoji && _isEmojiOnly(text);
      final ts = AppPrefs.instance.chatTextScale;
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (reply != null)
            _Quote(
              reply: reply,
              bubbleMine: widget.mine,
              peerName: widget.peerName,
              color: fg,
              onTap: widget.onQuoteTap == null ? null : () => widget.onQuoteTap!(reply.quotedId),
            ),
          LinkifiedText(
            text: text,
            style: (emojiOnly ? PxType.largeTitle.copyWith(fontSize: 44, height: 1.15) : PxType.body.copyWith(fontSize: 17 * ts, fontFamily: font, fontWeight: weight)).copyWith(color: fg),
            linkStyle: PxType.body.copyWith(fontSize: 17 * ts, color: fg, fontWeight: FontWeight.w600, decoration: AppPrefs.instance.b('underlineLinks') ? TextDecoration.underline : TextDecoration.none, decorationColor: fg.withOpacity(0.7)),
          ),
          if (AppPrefs.instance.b('linkCards')) LinkCard(text: text, background: fg.withOpacity(0.10), foreground: fg),
        ],
      );
    }

    final meta = _Meta(message: m, mine: widget.mine, showTime: !ap.b('timeOnlyLast') || widget.tail, color: bareImage ? Colors.white : fg.withOpacity(0.62), onImage: bareImage);

    Widget bubble;
    if (bareImage) {
      bubble = Stack(children: [
        content,
        Positioned(right: Space.s, bottom: Space.s, child: meta),
      ]);
    } else {
      bubble = Container(
        decoration: ShapeDecoration(
          color: (ap.b('bubbleGradient') && !plain) ? null : bg,
          gradient: (ap.b('bubbleGradient') && !plain)
              ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(bg, Colors.white, 0.18)!, bg])
              : null,
          shadows: ap.b('bubbleShadow') && !plain ? [BoxShadow(color: Colors.black.withOpacity(0.18), blurRadius: 8, offset: const Offset(0, 2))] : null,
          shape: BubbleShape(mine: right, tail: widget.tail && ap.bubbleTails && !plain, radius: ap.bubbleRadius),
        ),
        padding: plain
            ? EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.xs)
            : EdgeInsets.fromLTRB(
                (right ? padH : padH + BubbleShape.tailWidth),
                padV,
                (right ? padH + BubbleShape.tailWidth : padH),
                padV - 1,
              ),
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 10,
          runSpacing: 1,
          children: [content, meta],
        ),
      );
    }

    bubble = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxW),
      child: ValueListenableBuilder<String?>(
        valueListenable: liftedMessage,
        // Hidden while its lifted copy floats above the long-press menu.
        builder: (context, lifted, child) => Opacity(opacity: lifted == m.messageId ? 0 : 1, child: child),
        child: RepaintBoundary(key: widget.bubbleKey, child: bubble),
      ),
    );

    // Tapbacks sit on the top corner, half over the bubble.
    if (widget.reactions.isNotEmpty) {
      bubble = Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            bubble,
            Positioned(
              top: -18,
              left: right ? -4 : null,
              right: right ? null : -4,
              child: _Tapbacks(reactions: widget.reactions, onTap: widget.onReactionsTap),
            ),
          ],
        ),
      );
    }

    final row = Row(
      mainAxisAlignment: right ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (widget.senderName != null || widget.showAvatar) ...[
          SizedBox(
            width: 30,
            child: widget.showAvatar
                ? PxAvatar(id: m.fromId, name: widget.senderName ?? '', size: 28)
                : null,
          ),
          const SizedBox(width: Space.xs),
        ],
        Flexible(child: bubble),
      ],
    );

    final body = Column(
      crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (widget.senderName != null && widget.first && !widget.mine)
          Padding(
            padding: const EdgeInsets.only(left: 34 + Space.m, bottom: 2, top: Space.xs),
            child: Text(widget.senderName!, style: PxType.caption.copyWith(fontSize: AppPrefs.instance.d('senderNameSize'), color: widget.senderColor ?? c.secondaryLabel, fontWeight: FontWeight.w600)),
          ),
        row,
      ],
    );

    return FadeTransition(
      opacity: CurvedAnimation(parent: _in, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween(begin: Offset(right ? 0.06 : -0.06, 0.12), end: Offset.zero)
            .animate(CurvedAnimation(parent: _in, curve: Curves.easeOutCubic)),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onLongPress: () {
            Haptics.lift();
            widget.onLongPress(widget.bubbleKey);
          },
          onDoubleTap: deleted ? null : widget.onDoubleTap,
          onHorizontalDragUpdate: _dragUpdate,
          onHorizontalDragEnd: _dragEnd,
          onHorizontalDragCancel: _dragEnd,
          child: AnimatedContainer(
            duration: Motion.normal,
            decoration: BoxDecoration(
              color: widget.highlighted ? c.accent.withOpacity(AppPrefs.instance.d('highlightStrength')) : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            padding: EdgeInsets.only(
              top: widget.first ? const [2.0, Space.s, Space.l][ap.messageSpacing] : const [0.0, 1.0, 3.0][ap.messageSpacing],
              bottom: widget.tail ? const [1.0, 3.0, 6.0][ap.messageSpacing] : const [0.0, 1.0, 3.0][ap.messageSpacing]),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Positioned(
                  left: AppPrefs.instance.replySwipeLeft ? null : 4,
                  right: AppPrefs.instance.replySwipeLeft ? 4 : null,
                  child: Opacity(
                    opacity: (_dx / _trigger).clamp(0.0, 1.0),
                    child: AnimatedScale(
                      scale: _armed ? 1.15 : 0.8,
                      duration: Motion.fast,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(color: c.fill, shape: BoxShape.circle),
                        child: Icon(AppPrefs.instance.replySwipeLeft ? CupertinoIcons.arrowshape_turn_up_left_fill : CupertinoIcons.arrowshape_turn_up_right_fill, size: 16, color: _armed ? c.accent : c.secondaryLabel),
                      ),
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: _dx == 0 ? Motion.normal : Duration.zero,
                  curve: Curves.easeOutBack,
                  transform: Matrix4.translationValues(AppPrefs.instance.replySwipeLeft ? -_dx : _dx, 0, 0),
                  child: body,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static final _emoji = RegExp(
    r'^(?:[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}\u{1F1E6}-\u{1F1FF}\u{1F3FB}-\u{1F3FF}]|\s){1,12}$',
    unicode: true,
  );

  // One to three emoji on their own are shown big, without much bubble.
  bool _isEmojiOnly(String t) {
    final s = t.trim();
    if (s.isEmpty || s.runes.length > 12) return false;
    return _emoji.hasMatch(s) && s.characters.length <= 3;
  }
}

/// Time, "edited", star and ticks, small, at the bottom right of a bubble.
class _Meta extends StatelessWidget {
  final Message message;
  final bool mine;
  final Color color;
  final bool onImage;
  final bool showTime;
  const _Meta({required this.message, required this.mine, required this.color, this.onImage = false, this.showTime = true});

  @override
  Widget build(BuildContext context) {
    final marks = MessageMarks();
    final style = PxType.caption2.copyWith(fontSize: AppPrefs.instance.d('timeSize'), color: color, fontFeatures: const [FontFeature.tabularFigures()]);
    final row = ListenableBuilder(
      listenable: marks,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (AppPrefs.instance.b('showMarkIcons') && marks.isStarred(message.messageId)) ...[Icon(CupertinoIcons.star_fill, size: 10, color: color), const SizedBox(width: 3)],
          if (AppPrefs.instance.b('showMarkIcons') && marks.isPinned(message.conversationId, message.messageId)) ...[Icon(CupertinoIcons.pin_fill, size: 10, color: color), const SizedBox(width: 3)],
          if (AppPrefs.instance.b('showEditedLabel') && marks.isEdited(message.messageId)) Text('edited  ', style: style.copyWith(fontStyle: FontStyle.italic)),
          if (AppPrefs.instance.showBubbleTime && showTime) Text(clockTime(context, message.sentAt), style: style),
          // Sent, delivered, seen: one tick, two, two filled in.
          if (mine && AppPrefs.instance.showTicks && showTime) ...[
            const SizedBox(width: 3),
            if (message.isQueued)
              Icon(CupertinoIcons.clock, size: 10, color: color)
            else
              Text(message.seenAt != null || message.delivered ? '✓✓' : '✓',
                  style: style.copyWith(letterSpacing: -3, fontWeight: message.seenAt != null ? FontWeight.w900 : FontWeight.w500)),
          ],
        ],
      ),
    );
    if (!onImage) return row;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: Colors.black.withOpacity(0.35), borderRadius: BorderRadius.circular(100)),
      child: row,
    );
  }
}

class _Quote extends StatelessWidget {
  final ReplyInfo reply;
  final bool bubbleMine;
  final String peerName;
  final Color color;
  final VoidCallback? onTap;
  const _Quote({required this.reply, required this.bubbleMine, required this.peerName, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final quotedIsMe = reply.quotedMine == bubbleMine;
    final author = quotedIsMe ? 'You' : (peerName.isEmpty ? 'Them' : peerName);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.s - 2, top: 2),
        padding: const EdgeInsets.fromLTRB(Space.s + 2, Space.s - 2, Space.m, Space.s - 2),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border(left: BorderSide(color: color.withOpacity(0.8), width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(author, style: PxType.caption.copyWith(color: color, fontWeight: FontWeight.w700)),
            const SizedBox(height: 1),
            Text(reply.quote, maxLines: AppPrefs.instance.i('quoteLines'), overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: color.withOpacity(0.85))),
          ],
        ),
      ),
    );
  }
}

/// The little round tapback badge with the reactions on a message.
class _Tapbacks extends StatelessWidget {
  final List<Reaction> reactions;
  final VoidCallback? onTap;
  const _Tapbacks({required this.reactions, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final me = IdentityService().deviceId;
    final counts = <String, int>{};
    for (final r in reactions) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }
    final emojis = counts.keys.take(3).toList();
    final mineReacted = reactions.any((r) => r.reactorId == me);
    return GestureDetector(
      onTap: onTap,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.4, end: 1),
        duration: Motion.slow,
        curve: Curves.elasticOut,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: mineReacted ? c.accent : c.elevated,
            borderRadius: BorderRadius.circular(100),
            border: Border.all(color: c.background, width: 2),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 6, offset: const Offset(0, 2))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in emojis) Text(e, style: TextStyle(fontSize: AppPrefs.instance.d('reactionSize'))),
              if (reactions.length > 1 && AppPrefs.instance.b('showReactionCount')) ...[
                const SizedBox(width: 3),
                Text('${reactions.length}', style: PxType.caption.copyWith(color: mineReacted ? c.onAccent : c.label, fontWeight: FontWeight.w600)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
