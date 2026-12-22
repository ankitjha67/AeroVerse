import 'package:flutter/material.dart';

import 'theme.dart';

class EmojiCategory {
  const EmojiCategory(this.name, this.emojis);

  final String name;
  final List<String> emojis;
}

const List<EmojiCategory> emojiCategories = <EmojiCategory>[
  EmojiCategory('Smileys', <String>[
    '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣', '🙂', '🙃',
    '😉', '😊', '😇', '🥰', '😍', '🤩', '😘', '😗', '😚', '😙',
    '😋', '😛', '😜', '🤪', '😝', '🤗', '🤭', '🤫', '🤔', '😐',
    '😑', '😶', '😏', '😒', '🙄', '😬', '😌', '😔', '😪', '😴',
    '😷', '🤒', '🤕', '🤢', '🥵', '🥶', '😵', '🤯', '🤠', '🥳',
    '😎', '🤓', '😕', '😟', '🙁', '😮', '😯', '😲', '😳', '🥺',
    '😢', '😭', '😱', '😖', '😣', '😞', '😓', '😩', '😫', '🥱',
    '😤', '😡', '😠', '🤬',
  ]),
  EmojiCategory('Gestures', <String>[
    '👍', '👎', '👌', '🤌', '✌️', '🤞', '🤟', '🤘', '🤙', '👈',
    '👉', '👆', '👇', '☝️', '✋', '🤚', '🖐️', '🖖', '👋', '🤝',
    '🙏', '👏', '🙌', '👐', '🤲', '💪', '✍️',
  ]),
  EmojiCategory('Hearts', <String>[
    '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '🤎', '💔',
    '❣️', '💕', '💞', '💓', '💗', '💖', '💘', '💝',
  ]),
  EmojiCategory('Travel', <String>[
    '✈️', '🛫', '🛬', '🛩️', '💺', '🧳', '🌍', '🌎', '🌏', '🗺️',
    '🏔️', '🏖️', '🏝️', '🏙️', '🌅', '🌄', '🌙', '⭐', '☀️', '⛅',
    '☁️', '🌧️', '⛈️', '❄️', '🌈', '🚆', '🚄', '🚌', '🚕', '🚗',
    '🚢', '🏨',
  ]),
  EmojiCategory('Food', <String>[
    '☕', '🍵', '🥤', '🧃', '🍽️', '🍕', '🍔', '🍟', '🥪', '🍜',
    '🍛', '🍚', '🍎', '🍌', '🍊', '🍇', '🍰', '🍪', '🍫', '🎉',
    '🎁', '🎈', '📷', '📱', '💻', '⌚', '🔋', '💡', '📖', '📝',
    '✅', '❌', '❓', '❗', '⏰', '🔔', '🔕',
  ]),
];

/// Emoji reactions offered on a message, alongside the earlier word reactions.
const List<String> emojiReactions = <String>['👍', '❤️', '😂', '😮', '😢', '🙏', '👏', '🎉'];

const List<String> wordReactions = <String>['Agree', 'Thanks', 'Noted'];

bool isAllowedReaction(String reaction) {
  return wordReactions.contains(reaction) || emojiReactions.contains(reaction);
}

/// Inserts [emoji] at the current selection, replacing selected text.
void insertEmoji(TextEditingController controller, String emoji) {
  final text = controller.text;
  final selection = controller.selection;
  final start = selection.isValid ? selection.start.clamp(0, text.length) : text.length;
  final end = selection.isValid ? selection.end.clamp(0, text.length) : text.length;
  final from = start <= end ? start : end;
  final to = start <= end ? end : start;
  final next = text.replaceRange(from, to, emoji);
  controller.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: from + emoji.length),
  );
}

class EmojiPicker extends StatefulWidget {
  const EmojiPicker({super.key, required this.onSelected});

  final ValueChanged<String> onSelected;

  @override
  State<EmojiPicker> createState() => _EmojiPickerState();
}

class _EmojiPickerState extends State<EmojiPicker> {
  int _category = 0;

  @override
  Widget build(BuildContext context) {
    final category = emojiCategories[_category];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              for (var i = 0; i < emojiCategories.length; i++)
                ChoiceChip(
                  label: Text(emojiCategories[i].name),
                  selected: i == _category,
                  onSelected: (_) => setState(() => _category = i),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 220,
          child: GridView.builder(
            key: ValueKey<String>('emoji-${category.name}'),
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 48,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
            ),
            itemCount: category.emojis.length,
            itemBuilder: (context, index) {
              final emoji = category.emojis[index];
              return Semantics(
                button: true,
                label: 'Emoji $emoji',
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => widget.onSelected(emoji),
                  child: Center(
                    child: Text(emoji, style: const TextStyle(fontSize: 26, color: AeroColors.textPrimary)),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
