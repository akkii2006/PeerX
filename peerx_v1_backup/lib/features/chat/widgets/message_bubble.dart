import '../../../shared/widgets/app_sheet.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:intl/intl.dart';
import '../../../data/db/database.dart';
import '../../../core/identity/identity_service.dart';
import '../../../shared/theme/app_theme.dart';
import '../../../core/attachments/attachment.dart';
import '../../../core/messages/reply.dart';
import '../../../core/messages/erase.dart';
import '../../../core/messages/marks.dart';
import '../../../core/theme/theme_settings.dart';
import '../../../core/messages/call_log.dart';
import '../../../core/messages/group_events.dart';
import 'link_preview_card.dart';
import 'attachment_view.dart';
import 'linkified_text.dart';

class MessageBubble extends StatefulWidget {
  final Message message;
  final bool    isMe;
  final bool    showTime;

  /// Called when the message is swiped to reply.
  final void Function(Message message)? onReply;

  /// How the other person is named, for quotes of their messages.
  final String peerName;

  /// Called with the quoted message's id when the quote is tapped.
  final void Function(String quotedId)? onQuoteTap;

  /// Emoji reactions on this message.
  final List<Reaction> reactions;

  /// Called when the person picks (or taps) an emoji.
  final void Function(Message message, String emoji)? onReact;

  /// Called to delete this message: just here, or for everyone.
  final void Function(Message message, bool forEveryone)? onDelete;

  /// In a group, who wrote this (shown above incoming messages).
  final String? senderName;

  /// Called to edit this message (the person's own text only).
  final void Function(Message message)? onEdit;

  /// Called when the person accepts or declines an erase request.
  final void Function(Message message, bool accept)? onEraseAnswer;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    required this.showTime,
    this.onReply,
    this.peerName = '',
    this.onQuoteTap,
    this.reactions = const [],
    this.onReact,
    this.onDelete,
    this.senderName,
    this.onEraseAnswer,
    this.onEdit,
  });

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double>   _scale;
  late final Animation<double>   _opacity;
  bool _showTimestamp = false;

  // Swipe-to-reply: how far the bubble has been pulled to the right.
  double _dx = 0;
  bool   _dragging = false;
  static const _replyAt = 56.0;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync:    this,
      duration: const Duration(milliseconds: 350),
    );
    _scale = CurvedAnimation(parent: _anim, curve: Curves.easeOutBack);
    _opacity = CurvedAnimation(parent: _anim, curve: Curves.easeOut);
    _anim.forward();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content:         Text(msg),
          duration:        const Duration(milliseconds: 1400),
          backgroundColor: AppTheme.menuRaised,
          behavior:        SnackBarBehavior.floating,
          shape:           RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  /// Opens the full emoji list, for reacting with anything.
  void _showEmojiPicker() {
    final dark = AppTheme.menu;
    showAppSheet(
      context: context,
      backgroundColor: dark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) => SafeArea(
        child: SizedBox(
          height: 360,
          child: EmojiPicker(
            onEmojiSelected: (category, emoji) {
              Navigator.pop(sheet);
              widget.onReact?.call(widget.message, emoji.emoji);
            },
            config: Config(
              height: 360,
              emojiViewConfig: EmojiViewConfig(
                backgroundColor: dark,
                columns: 8,
                emojiSizeMax: 30,
              ),
              categoryViewConfig: CategoryViewConfig(
                backgroundColor: dark,
                indicatorColor: AppTheme.primary,
                iconColor: AppTheme.textMuted,
                iconColorSelected: AppTheme.primary,
                backspaceColor: AppTheme.primary,
              ),
              bottomActionBarConfig: BottomActionBarConfig(
                showBackspaceButton: false,
                backgroundColor: dark,
                buttonColor: AppTheme.menuRaised,
                buttonIconColor: Colors.white,
              ),
              searchViewConfig: SearchViewConfig(
                backgroundColor: dark,
                buttonIconColor: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _quickReactions = ['\u{1F44D}', '\u2764\uFE0F', '\u{1F602}', '\u{1F62E}', '\u{1F622}', '\u{1F64F}'];

  void _copyText(String text) {
    Clipboard.setData(ClipboardData(text: messageBody(text)));
    _snack('Copied');
  }

  Future<void> _confirmDelete(bool forEveryone) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        backgroundColor: AppTheme.menuRaised,
        title: Text(forEveryone ? 'Delete for everyone?' : 'Delete message?'),
        content: Text(
          forEveryone
              ? 'It is removed for everyone in this chat.'
              : 'It is removed from this phone only.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) widget.onDelete?.call(widget.message, forEveryone);
  }

  /// Long-press: react, reply, copy, save, delete.
  void _showMenu() {
    final text    = widget.message.plaintext;
    final deleted = isDeleted(text);
    final media   = AttachmentInfo.fromRef(text);
    if (media != null && media.pending) return; // still arriving
    HapticFeedback.mediumImpact();

    final marks = MessageMarks();
    final mine = IdentityService().deviceId;
    final myEmoji = widget.reactions.where((r) => r.reactorId == mine).map((r) => r.emoji).firstOrNull;

    showAppSheet(
      context: context,
      backgroundColor: AppTheme.menu,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) {
        Widget item(IconData icon, String title, VoidCallback onTap, {Color? color}) => ListTile(
              leading: Icon(icon, color: color ?? AppTheme.primary),
              title: Text(title,
                  style: TextStyle(color: color ?? Colors.white, fontWeight: FontWeight.w600)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              onTap: () {
                Navigator.pop(sheet);
                onTap();
              },
            );

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40, height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.border, borderRadius: BorderRadius.circular(2),
                  ),
                ),
                if (!deleted && widget.onReact != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (final e in _quickReactions)
                          GestureDetector(
                            onTap: () {
                              Navigator.pop(sheet);
                              widget.onReact!(widget.message, e);
                            },
                            child: Container(
                              width: 46, height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: myEmoji == e
                                    ? AppTheme.primary.withOpacity(0.25)
                                    : Colors.white.withOpacity(0.06),
                              ),
                              child: Text(e, style: const TextStyle(fontSize: 24)),
                            ),
                          ),
                        // Any other emoji
                        GestureDetector(
                          onTap: () {
                            Navigator.pop(sheet);
                            WidgetsBinding.instance.addPostFrameCallback(
                              (_) => _showEmojiPicker(),
                            );
                          },
                          child: Container(
                            width: 46, height: 46,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withOpacity(0.06),
                            ),
                            child: const Icon(Icons.add_rounded, color: Colors.white, size: 24),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!deleted && widget.onReply != null)
                  item(Icons.reply_rounded, 'Reply', () => widget.onReply!(widget.message)),
                if (!deleted && media == null && text != null)
                  item(Icons.copy_rounded, 'Copy', () => _copyText(text)),
                if (widget.isMe && !deleted && media == null && text != null &&
                    widget.onEdit != null && !text.startsWith('[') && parseErase(text) == null)
                  item(Icons.edit_rounded, 'Edit', () => widget.onEdit!(widget.message)),
                if (!deleted && parseErase(text) == null)
                  item(
                    marks.isPinned(widget.message.conversationId, widget.message.messageId)
                        ? Icons.push_pin
                        : Icons.push_pin_outlined,
                    marks.isPinned(widget.message.conversationId, widget.message.messageId) ? 'Unpin' : 'Pin',
                    () => marks.togglePin(widget.message.conversationId, widget.message.messageId),
                  ),
                if (!deleted && parseErase(text) == null)
                  item(
                    marks.isStarred(widget.message.messageId) ? Icons.star_rounded : Icons.star_outline_rounded,
                    marks.isStarred(widget.message.messageId) ? 'Unstar' : 'Star',
                    () => marks.toggleStar(widget.message.conversationId, widget.message.messageId),
                  ),
                if (!deleted && media != null)
                  item(
                    media.kind == 'image' ? Icons.download_rounded : Icons.save_alt_rounded,
                    media.kind == 'image' ? 'Save to Photos' : 'Save to Files',
                    () async {
                      try {
                        _snack(await saveAttachmentToDevice(media));
                      } catch (_) {
                        _snack('Could not save');
                      }
                    },
                  ),
                if (!deleted && media != null && media.kind != 'image' && media.kind != 'audio')
                  item(Icons.open_in_new_rounded, 'Open', () => OpenFilex.open(media.path)),
                if (widget.onDelete != null) ...[
                  item(Icons.delete_outline_rounded, 'Delete for me',
                      () => _confirmDelete(false), color: Colors.orangeAccent),
                  if (widget.isMe && !deleted)
                    item(Icons.delete_forever_outlined, 'Delete for everyone',
                        () => _confirmDelete(true), color: Colors.redAccent),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _callCard(CallLog l) {
    final bad = l.result == CallResult.missed || l.result == CallResult.failed;
    final color = bad ? const Color(0xFFFF6B6B) : AppTheme.textSecondary;
    final icon = l.result == CallResult.missed
        ? Icons.call_missed_rounded
        : (l.outgoing ? Icons.call_made_rounded : Icons.call_received_rounded);
    final time = DateFormat('HH:mm').format(
      DateTime.fromMillisecondsSinceEpoch(widget.message.sentAt),
    );
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.surfaceCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.call_rounded, size: 15, color: AppTheme.primary),
            const SizedBox(width: 8),
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(l.title, style: TextStyle(fontSize: 13.5, color: bad ? color : Colors.white)),
            if (l.detail != null) ...[
              const SizedBox(width: 6),
              Text(l.detail!, style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
            ],
            const SizedBox(width: 8),
            Text(time, style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted)),
          ],
        ),
      ),
    );
  }

  Widget _eraseCard(EraseState state) {
    final who = widget.isMe ? 'You asked ${widget.peerName}' : '${widget.peerName} asked you';
    final status = switch (state) {
      EraseState.pending when widget.isMe => 'Waiting for their answer',
      EraseState.pending => 'Accepting erases this chat on both phones',
      EraseState.accepted => 'Chat erased',
      EraseState.declined => 'Declined',
    };
    final canAnswer = !widget.isMe && state == EraseState.pending && widget.onEraseAnswer != null;
    return Center(
      child: Container(
        margin:  const EdgeInsets.symmetric(vertical: 8, horizontal: 24),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color:        AppTheme.surfaceCard,
          borderRadius: BorderRadius.circular(18),
          border:       Border.all(color: Colors.orangeAccent.withOpacity(0.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.delete_sweep_rounded, color: Colors.orangeAccent, size: 26),
            const SizedBox(height: 8),
            const Text(
              'Erase this chat for both?',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white),
            ),
            const SizedBox(height: 4),
            Text(
              '$who to erase every message between you.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 10),
            if (canAnswer)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => widget.onEraseAnswer!(widget.message, false),
                      child: const Text('Decline'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => widget.onEraseAnswer!(widget.message, true),
                      style: FilledButton.styleFrom(backgroundColor: Colors.orangeAccent),
                      child: const Text('Accept'),
                    ),
                  ),
                ],
              )
            else
              Text(status, style: const TextStyle(fontSize: 12.5, color: Colors.orangeAccent)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final erase = parseErase(widget.message.plaintext);
    if (erase != null) return _eraseCard(erase);
    final event = parseGroupEvent(widget.message.plaintext);
    if (event != null) {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 32),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.06),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            event.text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
          ),
        ),
      );
    }
    final callLog = parseCallLog(widget.message.plaintext);
    if (callLog != null) return _callCard(callLog);
    final attachment = AttachmentInfo.fromRef(widget.message.plaintext);
    final reply      = parseReply(widget.message.plaintext);
    final deleted    = isDeleted(widget.message.plaintext);
    // A photo is shown on its own, without a bubble around it.
    final bareImage  = attachment != null && attachment.kind == 'image' && !attachment.pending;
    return FadeTransition(
      opacity: _opacity,
      child:   ScaleTransition(
        scale:     _scale,
        alignment: widget.isMe
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: GestureDetector(
          onTap: () => setState(() => _showTimestamp = !_showTimestamp),
          onLongPress: _showMenu,
          onHorizontalDragStart: (_) => _dragging = true,
          onHorizontalDragUpdate: (d) {
            if (widget.onReply == null) return;
            setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, 80.0));
          },
          onHorizontalDragEnd: (_) {
            final trigger = _dx >= _replyAt;
            setState(() {
              _dragging = false;
              _dx = 0;
            });
            if (trigger) {
              HapticFeedback.selectionClick();
              widget.onReply?.call(widget.message);
            }
          },
          onHorizontalDragCancel: () => setState(() {
            _dragging = false;
            _dx = 0;
          }),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              // The reply arrow that appears as you pull.
              Positioned(
                left: 6,
                child: Opacity(
                  opacity: (_dx / _replyAt).clamp(0.0, 1.0),
                  child: Icon(
                    Icons.reply_rounded,
                    size: 22,
                    color: _dx >= _replyAt ? AppTheme.primary : AppTheme.textMuted,
                  ),
                ),
              ),
              AnimatedPadding(
                duration: _dragging ? Duration.zero : const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                padding: EdgeInsets.only(left: _dx),
                child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child:   Column(
              crossAxisAlignment: widget.isMe
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: widget.isMe
                      ? MainAxisAlignment.end
                      : MainAxisAlignment.start,
                  children: [
                    if (!widget.isMe) const SizedBox(width: 4),
                    Flexible(
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.72,
                        ),
                        padding:    bareImage
                            ? EdgeInsets.zero
                            : const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical:   10,
                              ),
                        decoration: BoxDecoration(
                          color:        bareImage
                              ? Colors.transparent
                              : (widget.isMe ? AppTheme.primary : AppTheme.received),
                          borderRadius: BorderRadius.only(
                            topLeft:     Radius.circular(ThemeSettings().radius),
                            topRight:    Radius.circular(ThemeSettings().radius),
                            bottomLeft:  Radius.circular(widget.isMe ? ThemeSettings().radius : 4),
                            bottomRight: Radius.circular(widget.isMe ? 4 : ThemeSettings().radius),
                          ),
                        ),
                        child: deleted
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.block_rounded, size: 15,
                                      color: Colors.white.withOpacity(0.55)),
                                  const SizedBox(width: 6),
                                  Text(
                                    'This message was deleted',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontStyle: FontStyle.italic,
                                      color: Colors.white.withOpacity(0.6),
                                    ),
                                  ),
                                ],
                              )
                            : attachment != null
                            ? AttachmentView(
                                info: attachment,
                                isMe: widget.isMe,
                                messageId: widget.message.messageId,
                              )
                            : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.senderName != null && !widget.isMe)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Text(
                                  widget.senderName!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: _nameColor(widget.message.fromId),
                                  ),
                                ),
                              ),
                            if (reply != null) _QuoteBox(reply: reply, bubbleIsMe: widget.isMe, peerName: widget.peerName, onTap: widget.onQuoteTap == null ? null : () => widget.onQuoteTap!(reply.quotedId)),
                            LinkifiedText(
                          text: reply?.text ?? widget.message.plaintext ?? '···',
                          style: TextStyle(
                            fontSize: 15,
                            color:    widget.isMe ? AppTheme.onSent : Colors.white,
                            height:   1.35,
                          ),
                          // White on the teal bubble, light teal on the dark one.
                          linkStyle: TextStyle(
                            fontSize:        15,
                            height:          1.35,
                            fontWeight:      FontWeight.w600,
                            color:           widget.isMe ? AppTheme.onSent : AppTheme.link,
                            decoration:      TextDecoration.underline,
                            decorationColor: widget.isMe ? AppTheme.onSent : AppTheme.link,
                          ),
                        ),
                            if (attachment == null)
                              LinkPreviewCard(text: reply?.text ?? widget.message.plaintext ?? ''),
                            ListenableBuilder(
                              listenable: MessageMarks(),
                              builder: (context, _) {
                                final m = MessageMarks();
                                final edited  = m.isEdited(widget.message.messageId);
                                final pinned  = m.isPinned(widget.message.conversationId, widget.message.messageId);
                                final starred = m.isStarred(widget.message.messageId);
                                if (!edited && !pinned && !starred) return const SizedBox.shrink();
                                return Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (pinned)
                                        Icon(Icons.push_pin, size: 12, color: Colors.white.withOpacity(0.7)),
                                      if (starred)
                                        const Padding(
                                          padding: EdgeInsets.only(left: 3),
                                          child: Icon(Icons.star_rounded, size: 13, color: Colors.amberAccent),
                                        ),
                                      if (edited)
                                        Padding(
                                          padding: EdgeInsets.only(left: (pinned || starred) ? 6 : 0),
                                          child: Text(
                                            'edited',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontStyle: FontStyle.italic,
                                              color: Colors.white.withOpacity(0.6),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (widget.isMe) ...[
                      const SizedBox(width: 4),
                      _DeliveryIcon(
                        delivered: widget.message.delivered,
                        isQueued:  widget.message.isQueued,
                        seen:      widget.message.seenAt != null,
                      ),
                    ],
                  ],
                ),

                // Reactions
                if (widget.reactions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final entry in _grouped(widget.reactions).entries)
                          GestureDetector(
                            onTap: widget.onReact == null
                                ? null
                                : () => widget.onReact!(widget.message, entry.key),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1F1F1F),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: entry.value.any((r) => r.reactorId == IdentityService().deviceId)
                                      ? AppTheme.primary
                                      : AppTheme.border,
                                ),
                              ),
                              child: Text(
                                entry.value.length > 1
                                    ? '${entry.key} ${entry.value.length}'
                                    : entry.key,
                                style: const TextStyle(fontSize: 13, color: Colors.white),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                // Timestamp, shown on tap
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  child:    _showTimestamp || widget.showTime
                      ? Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                    child:   Text(
                      DateFormat('HH:mm').format(
                        DateTime.fromMillisecondsSinceEpoch(widget.message.sentAt),
                      ),
                      style: const TextStyle(
                        fontSize: 11,
                        color:    AppTheme.textMuted,
                      ),
                    ),
                  )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The quoted message shown at the top of a reply.
class _QuoteBox extends StatelessWidget {
  final ReplyInfo reply;
  final bool      bubbleIsMe;
  final String    peerName;
  final VoidCallback? onTap;
  const _QuoteBox({required this.reply, required this.bubbleIsMe, required this.peerName, this.onTap});

  @override
  Widget build(BuildContext context) {
    // Who wrote the quoted message, from this phone's point of view.
    final quotedIsMe = reply.quotedMine == bubbleIsMe;
    final author = quotedIsMe ? 'You' : (peerName.isEmpty ? 'Them' : peerName);
    final bar = bubbleIsMe ? Colors.white : AppTheme.primary;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(bubbleIsMe ? 0.18 : 0.30),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: bar, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: bar),
          ),
          const SizedBox(height: 2),
          Text(
            reply.quote,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: Colors.white.withOpacity(0.8)),
          ),
        ],
      ),
      ),
    );
  }
}

// ── Delivery Icon ─────────────────────────────────────────────────────────────

Map<String, List<Reaction>> _grouped(List<Reaction> all) {
  final out = <String, List<Reaction>>{};
  for (final r in all) {
    out.putIfAbsent(r.emoji, () => []).add(r);
  }
  return out;
}

/// A steady colour per person, so a group's senders are easy to tell apart.
Color _nameColor(String id) {
  const palette = [
    Color(0xFF4DB6AC), Color(0xFFFFB74D), Color(0xFF9575CD), Color(0xFF64B5F6),
    Color(0xFFF06292), Color(0xFFAED581), Color(0xFFFF8A65), Color(0xFF4DD0E1),
  ];
  return palette[id.codeUnits.fold<int>(0, (a, b) => a + b) % palette.length];
}

class _DeliveryIcon extends StatelessWidget {
  final bool delivered;
  final bool isQueued;
  final bool seen;

  const _DeliveryIcon({
    required this.delivered,
    required this.isQueued,
    this.seen = false,
  });

  @override
  Widget build(BuildContext context) {
    if (isQueued) {
      return const Icon(Icons.access_time_rounded, size: 12, color: AppTheme.textMuted);
    }
    // Seen is the accent colour; delivered but not yet seen is grey.
    if (seen) {
      return Icon(Icons.done_all_rounded, size: 12, color: AppTheme.primary);
    }
    if (delivered) {
      return const Icon(Icons.done_all_rounded, size: 12, color: AppTheme.textMuted);
    }
    return const Icon(Icons.done_rounded, size: 12, color: AppTheme.textMuted);
  }
}