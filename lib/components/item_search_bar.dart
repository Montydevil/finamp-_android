import 'package:finamp/models/jellyfin_models.dart';
import 'package:flutter/material.dart';

const double kItemSearchBarHeight = 56;

/// Case-insensitive match against an item's name, album, album artist and artists.
bool itemMatchesSearch(BaseItemDto item, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final fields = <String?>[item.name, item.album, item.albumArtist, ...?item.artists];
  return fields.any((s) => s != null && s.toLowerCase().contains(q));
}

/// Search field shown under the app bar of the album, playlist and artist screens.
class ItemSearchBar extends StatelessWidget implements PreferredSizeWidget {
  const ItemSearchBar({super.key, required this.controller, required this.onChanged, required this.onClose});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  @override
  Size get preferredSize => const Size.fromHeight(kItemSearchBarHeight);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: kItemSearchBarHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: TextField(
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: onChanged,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            hintText: 'Search',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(icon: const Icon(Icons.close), tooltip: 'Close search', onPressed: onClose),
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
          ),
        ),
      ),
    );
  }
}
