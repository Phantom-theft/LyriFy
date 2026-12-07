import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/catalog_provider.dart';
import '../widgets/empty_state.dart';
import '../widgets/song_card.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final catalog = context.read<CatalogProvider>();
    if (value.trim().isEmpty) {
      catalog.clearSearch();
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 450), () {
      catalog.search(value);
    });
  }

  Future<void> _submit(String value) async {
    _debounce?.cancel();
    await context.read<CatalogProvider>().search(value);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogProvider>();
    final hasQuery = _controller.text.trim().isNotEmpty;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Text(
                'Search',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _controller,
                textInputAction: TextInputAction.search,
                onChanged: _onQueryChanged,
                onSubmitted: _submit,
                decoration: InputDecoration(
                  hintText: 'Search lyrics videos',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: hasQuery
                      ? IconButton(
                          tooltip: 'Clear',
                          onPressed: () {
                            _controller.clear();
                            context.read<CatalogProvider>().clearSearch();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close),
                        )
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildBody(catalog, hasQuery: hasQuery)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(CatalogProvider catalog, {required bool hasQuery}) {
    if (!hasQuery) {
      return EmptyState(
        icon: Icons.search,
        title: 'Find a lyrics video',
        message: catalog.usesHttpMediaApi
            ? 'Search by song title or artist. Results come from the media API.'
            : 'Search by song title or artist.',
      );
    }

    if (catalog.isSearching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (catalog.searchError != null) {
      final canRetry = catalog.searchErrorCode != 'validation';
      return EmptyState(
        icon: Icons.error_outline,
        title: 'Search failed',
        message: catalog.searchError!,
        actionLabel: canRetry ? 'Retry' : null,
        onAction: canRetry ? () => catalog.retrySearch() : null,
      );
    }

    if (catalog.searchResults.isEmpty) {
      return const EmptyState(
        icon: Icons.music_off_outlined,
        title: 'No results',
        message: 'Try a different song title or artist.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      itemCount: catalog.searchResults.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final song = catalog.searchResults[index];
        return SongCard(
          song: song,
          onTap: () {
            // Recently played is updated when PlayerScreen starts playback.
            catalog.cacheSong(song);
            context.push('/player/${song.id}', extra: song);
          },
        );
      },
    );
  }
}
