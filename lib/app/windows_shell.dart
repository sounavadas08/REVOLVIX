part of 'library_shell.dart';

typedef _DesktopShelf = ({String name, List<LocalTrack> tracks, String? id});
typedef _DesktopLocation = ({_Page page, int tab, _DesktopShelf? shelf});

enum _DesktopPanel { lyrics, queue, audio }

extension _WindowsShell on _LibraryShellState {
  ColorScheme get _colors => Theme.of(context).colorScheme;
  bool get _black => _colors.brightness == Brightness.dark;
  Color get _muted => _colors.onSurfaceVariant;
  Color get _card => _colors.surfaceContainerHigh;
  Color get _rim => _colors.onSurface.withValues(alpha: .08);
  Color get _green => _colors.primary;
  Color get _ink => _black ? const Color(0xff07140c) : Colors.white;
  _DesktopLocation get _here => (page: _page, tab: _libraryTab, shelf: _shelf);

  void _visit(_DesktopLocation location, {bool record = true}) {
    if (location == _here) return;
    if (record) {
      _back.add(_here);
      if (_back.length > 50) _back.removeAt(0);
      _forward.clear();
    }
    if (_page == _Page.search) _rememberSearch();
    FocusManager.instance.primaryFocus?.unfocus();
    _updateDesktop(() {
      _playRequest++;
      _resolvingKey = null;
      _page = location.page;
      _libraryTab = location.tab;
      _shelf = location.shelf;
    });
    if (_page == _Page.home) _refreshIfStale();
  }

  void _step(List<_DesktopLocation> from, List<_DesktopLocation> to) {
    if (from.isEmpty) return;
    to.add(_here);
    _visit(from.removeLast(), record: false);
  }

  void _openLibraryTab(int tab) =>
      _visit((page: _Page.library, tab: tab, shelf: null));
  void _openList(LocalPlaylist p) =>
      _openShelf(p.name, const [], playlistId: p.id);

  Future<void> _createList() async {
    final list = await showCreatePlaylistDialog(context, library);
    if (!mounted || list == null) return;
    _refreshTracks();
    _openList(list);
  }

  Widget _desktopTitle(String label, {double size = 30}) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Text(
      label,
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w800,
        letterSpacing: -.9,
      ),
    ),
  );

  Widget _icon(
    String label,
    IconData icon,
    VoidCallback? tap, {
    bool active = false,
    double size = 19,
  }) => IconButton(
    tooltip: label,
    onPressed: tap,
    icon: Icon(icon, size: size),
    color: active ? _green : _colors.onSurface,
    style: IconButton.styleFrom(
      minimumSize: const Size.square(32),
      padding: const EdgeInsets.all(5),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
  );

  Widget _pill(String label, IconData icon, VoidCallback? tap) =>
      FilledButton.icon(
        onPressed: tap,
        icon: Icon(icon, size: 15),
        label: Text(label),
        style: FilledButton.styleFrom(
          backgroundColor: _green,
          foregroundColor: _ink,
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 15),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      );

  Widget _windowsShell(double width) {
    _ensureHomeSnapshot();
    final slim = width < 1000;
    final side = slim ? 204.0 : 256.0;
    final drawer = _panel != null;
    final overlay = width < 1190;
    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              SizedBox(width: side, child: _sidebar()),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      right: drawer && !overlay ? 360 : 0,
                      child: Column(
                        children: [
                          _topBar(),
                          if (_importing) const LinearProgressIndicator(),
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                slim ? 18 : 32,
                                20,
                                slim ? 18 : 32,
                                0,
                              ),
                              child: AnimatedSwitcher(
                                duration: _reduced
                                    ? Duration.zero
                                    : const Duration(milliseconds: 175),
                                child: KeyedSubtree(
                                  key: ValueKey(_here),
                                  child: Align(
                                    alignment: Alignment.topLeft,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1400,
                                      ),
                                      child: _desktopPage(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (drawer && overlay)
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: () => _updateDesktop(() => _panel = null),
                          child: const ColoredBox(color: Colors.black38),
                        ),
                      ),
                    if (drawer)
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        width: 360,
                        child: _drawer(),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ListenableBuilder(
          listenable: playback,
          builder: (_, _) => _transport(width),
        ),
      ],
    );
  }

  Widget _desktopPage() {
    if (_shelf case final shelf?) return _collectionPage(shelf);
    return switch (_page) {
      _Page.home => _desktopHome(),
      _Page.library => _desktopLibrary(),
      _Page.liked => _desktopLikes(),
      _Page.settings => Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 850),
          child: _settings(true),
        ),
      ),
      _Page.search => _searchView(true),
    };
  }

  Widget _heartArt(double size) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff19663a), Color(0xff68dc92)],
      ),
    ),
    child: Icon(
      Icons.favorite,
      size: size * .45,
      color: const Color(0xff07140c),
    ),
  );

  Widget _sidebar() {
    final active = _sync?.active == true;
    final count = active
        ? _sync!.favorites.length
        : _likedIds.length + _guestFavorites.length;
    Widget row(
      String text,
      Widget icon,
      VoidCallback tap, {
      bool selected = false,
      Widget? trailing,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? _green.withValues(alpha: .14) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                icon,
                const SizedBox(width: 13),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? _colors.onSurface : _muted,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
    Widget square(IconData icon, Color color) => Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: color.withValues(alpha: .15),
      ),
      child: Icon(icon, color: color, size: 17),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _black ? const Color(0xff050607) : const Color(0xfff7efe0),
        border: Border(right: BorderSide(color: _rim)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
        children: [
          InkWell(
            onTap: () => _navigate(_Page.home),
            child: Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 18),
              child: Row(
                children: [
                  Image.asset(
                    'assets/branding/revolvix_planet.png',
                    width: 40,
                    height: 40,
                  ),
                  const SizedBox(width: 9),
                  const Flexible(
                    child: FittedBox(
                      child: Text(
                        'REVOLVIX',
                        style: TextStyle(
                          fontSize: 16,
                          letterSpacing: 3.4,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          for (final (page, label, icon) in const [
            (_Page.home, 'Home', Icons.home_outlined),
            (_Page.search, 'Search', Icons.search),
            (_Page.library, 'Your Library', Icons.library_music_outlined),
            (_Page.settings, 'Settings', Icons.settings_outlined),
          ])
            row(
              label,
              Icon(
                icon,
                size: 21,
                color: _page == page && _shelf == null ? _green : _muted,
              ),
              () => page == _Page.search
                  ? _focusSearch()
                  : page == _Page.library
                  ? _openLibraryTab(0)
                  : _navigate(page),
              selected: _page == page && _shelf == null,
            ),
          Divider(color: _rim, height: 30),
          row(
            'Import Audio',
            square(Icons.file_upload_outlined, _green),
            () => _import(),
          ),
          row('Create Playlist', square(Icons.add, _muted), _createList),
          row(
            'Liked Songs',
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: _heartArt(28),
            ),
            () => _navigate(_Page.liked),
            selected: _page == _Page.liked,
            trailing: Text(
              '$count',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
          ),
          Divider(color: _rim, height: 30),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 0, 8),
            child: Text(
              'PLAYLISTS',
              style: TextStyle(
                letterSpacing: 1.4,
                fontSize: 11,
                color: _muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final p in _cachedPlaylists)
            _listLink(p.name, () => _openList(p), _shelf?.id == p.id),
          for (final p in _savedImportedPlaylists())
            _listLink(
              p.name,
              () => _showSaavnSongs(
                p.id,
                p.name,
                Future.value(p.songs),
                cover: p.cover,
              ),
              false,
            ),
        ],
      ),
    );
  }

  Widget _listLink(String name, VoidCallback tap, bool selected) => InkWell(
    onTap: tap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: selected ? _green : _muted),
      ),
    ),
  );

  Widget _topBar() => Container(
    height: 66,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: _rim)),
    ),
    child: Row(
      children: [
        _icon(
          'Back',
          Icons.chevron_left,
          _back.isEmpty ? null : () => _step(_back, _forward),
          size: 23,
        ),
        _icon(
          'Forward',
          Icons.chevron_right,
          _forward.isEmpty ? null : () => _step(_forward, _back),
          size: 23,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 448),
              child: Material(
                color: _card,
                shape: StadiumBorder(side: BorderSide(color: _rim)),
                clipBehavior: Clip.antiAlias,
                child: _page == _Page.search
                    ? TextField(
                        textAlignVertical: TextAlignVertical.center,
                        controller: _search,
                        focusNode: _searchFocus,
                        onChanged: _onSearchChanged,
                        onSubmitted: (_) => _runOnlineSearchNow(),
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          prefixIcon: const Icon(Icons.search, size: 18),
                          hintText: 'Search songs, artists, albums, or online…',
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : _icon(
                                  'Clear search',
                                  Icons.close,
                                  _clearSearch,
                                ),
                        ),
                      )
                    : InkWell(
                        onTap: _focusSearch,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 8,
                            horizontal: 16,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.search, size: 15, color: _muted),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Search music…     Ctrl+K',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: _muted),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
        if (_publisher != null)
          _icon(
            'Control another device',
            Icons.devices,
            () => showGlassSheet(
              context: context,
              builder: (_) => DeviceControls(account: widget.account!),
            ),
          ),
        TextButton.icon(
          onPressed: _equalizer,
          icon: const Icon(Icons.tune, size: 16),
          label: const Text('EQ'),
          style: TextButton.styleFrom(
            backgroundColor: _card,
            foregroundColor: _colors.onSurface,
            minimumSize: const Size(52, 32),
          ),
        ),
        const SizedBox(width: 10),
        _pill(
          'Import Audio',
          Icons.file_upload_outlined,
          _importing ? null : () => _import(),
        ),
        const SizedBox(width: 10),
        Material(
          shape: const CircleBorder(),
          color: _card,
          child: _icon(
            'Toggle color theme',
            _black ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            widget.onDarkModeChanged == null
                ? null
                : () => widget.onDarkModeChanged!(!_black),
          ),
        ),
      ],
    ),
  );

  static const _genres = [
    'All',
    'Electronic',
    'Indie',
    'Pop',
    'Chill',
    'Focus',
    'Workout',
  ];

  Widget _chips(List<String> labels, int selected, ValueChanged<int> change) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, label) in labels.indexed)
            ChoiceChip(
              label: Text(label),
              selected: i == selected,
              onSelected: (_) => change(i),
              showCheckmark: false,
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: i == selected ? _ink : _colors.onSurface,
              ),
              selectedColor: _green,
              backgroundColor: _card,
              side: BorderSide(color: _rim),
              shape: const StadiumBorder(),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
        ],
      );

  Widget _heading(String label, {int? tab}) => Padding(
    padding: const EdgeInsets.only(top: 30, bottom: 14),
    child: Row(
      children: [
        Expanded(child: Text(label, style: MusicTheme.heading)),
        if (tab != null)
          TextButton(
            onPressed: () => _openLibraryTab(tab),
            child: Text(
              'See all',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
          ),
      ],
    ),
  );

  Widget _moods(String title) {
    const palette = [
      (0xff19663a, 0xff153a48),
      (0xff2d5a42, 0xff1f2b3a),
      (0xff2a6f59, 0xff1b3629),
      (0xff1f4f5c, 0xff14262e),
      (0xff2f483b, 0xff171d1b),
      (0xff1e6e3f, 0xff143322),
    ];
    return Column(
      children: [
        _heading(title),
        LayoutBuilder(
          builder: (_, box) {
            final cols = box.maxWidth > 760 ? 6 : 3;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final (i, pair) in palette.indexed)
                  Material(
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.circular(16),
                    child: Ink(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(pair.$1), Color(pair.$2)],
                        ),
                      ),
                      child: InkWell(
                        onTap: () {
                          _navigate(_Page.search);
                          _searchScope = SearchScope.all;
                          _searchFor(_genres[i + 1]);
                        },
                        child: Container(
                          width: (box.maxWidth + 12) / cols - 12,
                          height: 96,
                          padding: const EdgeInsets.all(14),
                          alignment: Alignment.bottomLeft,
                          child: Text(
                            _genres[i + 1],
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 26),
      ],
    );
  }

  Widget _desktopHome() {
    final hour = DateTime.now().hour;
    final songs = _genreIndex == 0
        ? _tracks
        : _tracks
              .where(
                (t) =>
                    t.genre?.toLowerCase().contains(
                      _genres[_genreIndex].toLowerCase(),
                    ) ==
                    true,
              )
              .toList();
    return CustomScrollView(
      key: const PageStorageKey('windows-home'),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _desktopTitle(
                hour < 12
                    ? 'Good morning'
                    : hour < 18
                    ? 'Good afternoon'
                    : 'Good evening',
                size: 36,
              ),
              _chips(
                _genres,
                _genreIndex,
                (i) => _updateDesktop(() => _genreIndex = i),
              ),
              const SizedBox(height: 20),
              ListenableBuilder(
                listenable: playback,
                builder: (_, _) {
                  _ensureHomeSnapshot();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((_sync?.active == true ? null : _cachedResume)
                          case final resume?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 576),
                            child: _localResumeCard(resume),
                          ),
                        ),
                      _jumpBackIn(true),
                    ],
                  );
                },
              ),
              _heading('Made For You', tab: 0),
              FutureBuilder(
                future: widget.preview ? null : (_homeCatalog ??= _loadHome()),
                builder: (_, snapshot) {
                  final items =
                      snapshot.data?.values.expand((e) => e).toList() ??
                      <SaavnCollection>[];
                  final cards = <Widget Function(double)>[
                    ..._playlistCards(),
                    for (final a in _cachedAlbums.take(6))
                      (w) => _coverCard(
                        w,
                        a.name,
                        a.artist,
                        () => _openShelf(a.name, a.tracks),
                        path: a.coverPath,
                        play: () => playback.playTracks(a.tracks, 0),
                      ),
                    for (final item
                        in items.where((i) => i.song == null).take(6))
                      (w) => _coverCard(
                        w,
                        item.title,
                        item.subtitle,
                        () => _openCollection(item),
                        url: item.artworkUrl,
                      ),
                  ];
                  final trending = items
                      .where((i) => i.song != null)
                      .take(6)
                      .toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (cards.isNotEmpty)
                        _coverGrid(cards.take(6).toList(), oneRow: true)
                      else if (snapshot.connectionState ==
                          ConnectionState.waiting)
                        const LinearProgressIndicator()
                      else
                        _emptyLibrary(),
                      if (trending.isNotEmpty) ...[
                        _heading('Trending Online'),
                        _coverGrid([
                          for (final t in trending)
                            (w) => _coverCard(
                              w,
                              t.title,
                              t.song!.artist,
                              () => _playOnlineItem(t.song!),
                              url: t.artworkUrl,
                            ),
                        ], oneRow: true),
                      ],
                    ],
                  );
                },
              ),
              _heading(
                _genreIndex == 0
                    ? 'Popular Songs'
                    : '${_genres[_genreIndex]} Tracks',
                tab: 1,
              ),
            ],
          ),
        ),
        _songTable(songs, limit: 8),
        SliverToBoxAdapter(child: _moods('Browse Moods & Genres')),
        if (!widget.preview) _catalogShelves(true),
      ],
    );
  }

  Widget _emptyLibrary() => Container(
    alignment: Alignment.centerLeft,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _pill('Create Playlist', Icons.add, _createList),
        TextButton.icon(
          onPressed: () => _import(folder: true),
          icon: const Icon(Icons.folder_open),
          label: const Text('Import Folder'),
        ),
      ],
    ),
  );

  List<Widget Function(double)> _playlistCards() => [
    for (final p in _cachedPlaylists)
      (w) => _coverCard(
        w,
        p.name,
        '${p.trackCount} songs',
        () => _openList(p),
        path: p.coverPath,
        play: p.trackCount == 0
            ? null
            : () => playback.playTracks(
                library.playlistTracks(p.id),
                0,
                playlistId: 'local:${p.id}',
              ),
      ),
    for (final p in _savedImportedPlaylists())
      (w) => _coverCard(
        w,
        p.name,
        '${p.songs.length} songs',
        () => _showSaavnSongs(
          p.id,
          p.name,
          Future.value(p.songs),
          cover: p.cover,
        ),
        url: p.cover,
        play: () => _playCollection(p.songs, 0, p.id),
      ),
  ];

  Widget _coverGrid(
    List<Widget Function(double)> cards, {
    bool oneRow = false,
  }) => LayoutBuilder(
    builder: (_, box) {
      final cols = box.maxWidth >= 940
          ? 6
          : box.maxWidth >= 680
          ? 4
          : 3;
      final width = (box.maxWidth + 16) / cols - 16;
      return Wrap(
        spacing: 16,
        runSpacing: 18,
        children: [
          for (final build in cards.take(oneRow ? cols : cards.length))
            build(width),
        ],
      );
    },
  );

  Widget _coverCard(
    double width,
    String name,
    String subtitle,
    VoidCallback open, {
    String? path,
    String? url,
    bool round = false,
    VoidCallback? play,
  }) {
    bool hover = false;
    final inset = width < 148 ? 10.0 : 16.0;
    final artSize = width - inset * 2;
    return SizedBox(
      width: width,
      child: StatefulBuilder(
        builder: (_, update) => Material(
          color: hover ? Color.alphaBlend(_rim, _card) : _card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: _rim),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            onHover: (v) => update(() => hover = v),
            child: Padding(
              padding: EdgeInsets.all(inset - 1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      TrackArtwork(
                        size: artSize,
                        path: path,
                        url: url,
                        radius: round ? artSize / 2 : 12,
                      ),
                      if (hover)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: IconButton.filled(
                            tooltip: play == null ? 'Open $name' : 'Play $name',
                            onPressed: play ?? open,
                            style: IconButton.styleFrom(
                              backgroundColor: _green,
                              foregroundColor: _ink,
                            ),
                            icon: Icon(
                              play == null
                                  ? Icons.arrow_forward
                                  : Icons.play_arrow,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _line(name, bold: true),
                  _line(subtitle, small: true),
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(
    String value, {
    bool bold = false,
    bool small = false,
    bool active = false,
  }) => Text(
    value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: small ? 12 : 14,
      height: 1.45,
      color: active
          ? _green
          : small
          ? _muted
          : _colors.onSurface,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
    ),
  );

  Widget _desktopLibrary() {
    final lists = _playlistCards();
    final recent = _sync?.active == true
        ? _sync!.history.length
        : playback.guestRecent.length + _cachedRecent.length;
    final labels = [
      'Playlists (${lists.length})',
      'Songs (${_tracks.length})',
      'Albums (${_cachedAlbums.length})',
      'Artists (${_cachedArtists.length})',
      'Recently Played ($recent)',
    ];
    return CustomScrollView(
      key: PageStorageKey('library-$_libraryTab'),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _desktopTitle('Your Library'),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  _pill('Create Playlist', Icons.add, _createList),
                  _pill(
                    'Folder',
                    Icons.folder_open,
                    () => _import(folder: true),
                  ),
                  TextButton.icon(
                    onPressed: _importPlaylist,
                    icon: const Icon(Icons.file_open_outlined),
                    label: const Text('Import M3U/JSON'),
                  ),
                  if (!widget.preview)
                    TextButton(
                      onPressed: () => showGlassSheet(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: _imports,
                        ),
                      ),
                      child: const Text('Playlist links'),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _chips(labels, _libraryTab, _openLibraryTab),
              const SizedBox(height: 24),
            ],
          ),
        ),
        if (_libraryTab == 1)
          _songTable(_tracks)
        else if (_libraryTab == 4) ...[
          if (_sync?.active == true)
            SliverList.builder(
              itemCount: _sync!.history.length,
              itemBuilder: (_, i) => _historyTile(_sync!.history[i]),
            )
          else ...[
            SliverToBoxAdapter(
              child: Column(
                children: [
                  for (final t in playback.guestRecent) _guestHistoryCard(t),
                ],
              ),
            ),
            if (_cachedRecent.isNotEmpty) _songTable(_cachedRecent),
          ],
          if (recent == 0)
            const SliverToBoxAdapter(
              child: Text('Tracks you play appear here.'),
            ),
        ] else
          SliverToBoxAdapter(
            child: switch (_libraryTab) {
              0 =>
                lists.isEmpty
                    ? const Text('No playlists yet.')
                    : _coverGrid(lists),
              2 => _coverGrid([
                for (final a in _cachedAlbums)
                  (w) => _coverCard(
                    w,
                    a.name,
                    a.artist,
                    () => _openShelf(a.name, a.tracks),
                    path: a.coverPath,
                    play: () => playback.playTracks(a.tracks, 0),
                  ),
              ]),
              _ => _coverGrid([
                for (final a in _cachedArtists)
                  (w) => _coverCard(
                    w,
                    a.name,
                    '${a.tracks.length} songs',
                    () => _openShelf(a.name, a.tracks),
                    path: a.coverPath,
                    round: true,
                    play: () => playback.playTracks(a.tracks, 0),
                  ),
              ]),
            },
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 30)),
      ],
    );
  }

  void _moveSong(String id, int index, int delta) {
    library.movePlaylistTrack(id, index, index + delta);
    _refreshTracks();
  }

  Widget _songTable(
    List<LocalTrack> tracks, {
    int? limit,
    String? playlist,
    String? collection,
  }) {
    if (tracks.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'No songs here yet. Import audio or search online.',
            style: TextStyle(color: _muted),
          ),
        ),
      );
    }
    return SliverLayoutBuilder(
      builder: (_, constraints) {
        final roomy = constraints.crossAxisExtent > 660;
        return SliverList.builder(
          itemCount:
              1 +
              (limit == null ? tracks.length : tracks.length.clamp(0, limit)),
          itemBuilder: (_, n) {
            if (n == 0) {
              return Container(
                height: 36,
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: _rim)),
                ),
                child: DefaultTextStyle(
                  style: TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 36,
                        child: Center(child: Text('#')),
                      ),
                      const Expanded(flex: 3, child: Text('Title')),
                      if (roomy) const Expanded(flex: 2, child: Text('Album')),
                      SizedBox(
                        width: roomy ? (playlist == null ? 132 : 196) : 68,
                      ),
                      SizedBox(
                        width: 56,
                        child: Icon(Icons.schedule, size: 16, color: _muted),
                      ),
                    ],
                  ),
                ),
              );
            }
            final i = n - 1;
            final t = tracks[i];
            void menu() => _openTrackMenu(
              context,
              t,
              tracks,
              i,
              playlistId: playlist,
              collectionId: collection,
            );
            return ListenableBuilder(
              listenable: playback,
              builder: (_, _) {
                final current = playback.activeId == t.id;
                final liked = _isTrackLiked(t);
                return Material(
                  color: current
                      ? _green.withValues(alpha: .09)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _selectTrack(
                      context,
                      tracks,
                      i,
                      collectionId: collection,
                    ),
                    onSecondaryTap: menu,
                    child: SizedBox(
                      height: 60,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 36,
                            child: Center(
                              child: current && playback.playing
                                  ? Icon(
                                      Icons.graphic_eq,
                                      color: _green,
                                      size: 18,
                                    )
                                  : _line('$n', small: true),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Row(
                              children: [
                                TrackArtwork(
                                  size: 40,
                                  path: t.coverPath,
                                  radius: 7,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _line(
                                        t.title,
                                        bold: true,
                                        active: current,
                                      ),
                                      _line(t.artist, small: true),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (roomy)
                            Expanded(
                              flex: 2,
                              child: _line(t.album, small: true),
                            ),
                          _icon(
                            liked ? 'Remove from Liked Songs' : 'Like song',
                            liked ? Icons.favorite : Icons.favorite_border,
                            () => _toggleTrackLike(t),
                            active: liked,
                            size: 17,
                          ),
                          if (roomy) ...[
                            _icon(
                              'Add to queue',
                              Icons.queue_music,
                              () => playback.addToQueue(t),
                            ),
                            _icon(
                              'Add to playlist',
                              Icons.playlist_add,
                              () => showAddToPlaylistSheet(
                                context,
                                library: library,
                                track: t,
                                onChanged: _refreshTracks,
                                onNotice: _notice,
                              ),
                            ),
                          ],
                          if (playlist != null && roomy) ...[
                            _icon(
                              'Move up',
                              Icons.keyboard_arrow_up,
                              i == 0 ? null : () => _moveSong(playlist, i, -1),
                            ),
                            _icon(
                              'Move down',
                              Icons.keyboard_arrow_down,
                              i == tracks.length - 1
                                  ? null
                                  : () => _moveSong(playlist, i, 1),
                            ),
                          ],
                          _icon('More options', Icons.more_horiz, menu),
                          SizedBox(
                            width: 56,
                            child: Center(
                              child: _line(
                                t.duration == null
                                    ? '—'
                                    : formatPosition(t.duration!),
                                small: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _desktopLikes() {
    final local = _tracks.where(_isTrackLiked).toList();
    final keys = local.map((t) => t.id).toSet();
    final remote = (_sync?.active == true ? _sync!.favorites : _guestFavorites)
        .where((t) => !keys.contains(t.key))
        .toList();
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _hero(
            'Liked Songs',
            'Playlist',
            local,
            extra: remote.length,
            liked: true,
          ),
        ),
        if (local.isNotEmpty) _songTable(local),
        SliverList.builder(
          itemCount: remote.length,
          itemBuilder: (_, i) {
            final t = remote[i];
            return ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: _line(t.title, bold: true),
              subtitle: _line(t.artist, small: true),
              onTap: () =>
                  t.key.contains(':') ? _openCatalogLike(t) : _import(),
              trailing: _icon(
                'Remove from Liked Songs',
                Icons.favorite,
                () => _setCatalogLike(t, false),
                active: true,
              ),
            );
          },
        ),
        if (remote.isEmpty && local.isEmpty)
          const SliverToBoxAdapter(child: Text('Tracks you like appear here.')),
      ],
    );
  }

  Widget _collectionPage(_DesktopShelf shelf) {
    final id = shelf.id;
    final list = _cachedPlaylists.where((p) => p.id == id).firstOrNull;
    if (id != null && list == null) {
      return Center(
        child: TextButton(
          onPressed: () => _openLibraryTab(0),
          child: const Text('Return to playlists'),
        ),
      );
    }
    final tracks = id == null ? shelf.tracks : library.playlistTracks(id);
    final name = list?.name ?? shelf.name;
    final type = id != null
        ? 'Playlist'
        : _libraryTab == 3
        ? 'Artist'
        : 'Album';
    final key = 'local:${id ?? name}';
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _hero(name, type, tracks, list: list, collection: key),
        ),
        _songTable(tracks, playlist: id, collection: key),
      ],
    );
  }

  Widget _hero(
    String name,
    String type,
    List<LocalTrack> tracks, {
    LocalPlaylist? list,
    bool liked = false,
    int extra = 0,
    String? collection,
  }) {
    final key = collection ?? 'liked';
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _black
              ? [
                  liked ? const Color(0xff19663a) : const Color(0xff10251c),
                  const Color(0xff101518),
                ]
              : const [Color(0xffdfece0), Color(0xfff3ecda)],
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: liked
                ? _heartArt(132)
                : TrackArtwork(
                    size: 132,
                    path: list?.coverPath ?? tracks.firstOrNull?.coverPath,
                    radius: type == 'Artist' ? 66 : 14,
                  ),
          ),
          const SizedBox(width: 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _line(type.toUpperCase(), small: true),
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 34,
                    letterSpacing: -1,
                  ),
                ),
                _line('${tracks.length + extra} songs', small: true),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ListenableBuilder(
                      listenable: playback,
                      builder: (_, _) {
                        final playing =
                            playback.activePlaylistId == key &&
                            playback.playing;
                        return _pill(
                          playing ? 'Pause' : 'Play',
                          playing ? Icons.pause : Icons.play_arrow,
                          tracks.isEmpty
                              ? null
                              : () => playing
                                    ? playback.toggle()
                                    : playback.playTracks(
                                        tracks,
                                        0,
                                        playlistId: key,
                                      ),
                        );
                      },
                    ),
                    if (list != null) ...[
                      _icon(
                        'Rename playlist',
                        Icons.edit_outlined,
                        () => _editList(list),
                      ),
                      _icon(
                        'Export M3U8',
                        Icons.file_download_outlined,
                        () => _exportList(list, tracks),
                      ),
                      _icon(
                        'Delete playlist',
                        Icons.delete_outline,
                        () => _editList(list, delete: true),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editList(LocalPlaylist list, {bool delete = false}) async {
    var name = list.name;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(delete ? 'Delete playlist?' : 'Rename playlist'),
        content: delete
            ? Text(
                'Remove "${list.name}" from your library? Your songs will stay on this device.',
              )
            : TextFormField(
                initialValue: name,
                autofocus: true,
                onChanged: (v) => name = v,
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(delete ? 'Delete' : 'Save'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true) return;
    if (delete) {
      library.deletePlaylist(list.id);
      _openLibraryTab(0);
      _back.removeWhere((e) => e.shelf?.id == list.id);
    } else {
      library.renamePlaylist(list.id, name);
    }
    _refreshTracks();
  }

  Future<void> _exportList(LocalPlaylist list, List<LocalTrack> tracks) async {
    final target = await getSaveLocation(
      suggestedName:
          '${list.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')}.m3u8',
    );
    if (target == null) return;
    try {
      await File(target.path).writeAsString(
        [
          '#EXTM3U',
          '#PLAYLIST:${list.name}',
          for (final t in tracks) t.path,
          '',
        ].join('\n'),
      );
      if (mounted) _notice('Playlist exported.');
    } on FileSystemException {
      if (mounted) _notice('Could not save playlist.');
    }
  }

  Future<void> _importPlaylist() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Playlists', extensions: ['m3u', 'm3u8', 'json']),
      ],
    );
    if (file == null || !mounted) return;
    try {
      final raw = await file.readAsString();
      if (!mounted) return;
      final parsed = parseDesktopPlaylist(file.name, raw, _tracks);
      if (parsed.tracks.isEmpty) {
        _notice('Import the matching audio files first.');
        return;
      }
      final list = library.createPlaylist(parsed.name);
      for (final t in parsed.tracks) {
        library.addTrackToPlaylist(list.id, t.id);
      }
      _refreshTracks();
      _openList(list);
      _notice(
        'Imported ${parsed.tracks.length} songs. ${parsed.skipped} unmatched or duplicate entries.',
      );
    } on Object {
      if (mounted) {
        _notice('Could not import this playlist. Check the file format.');
      }
    }
  }

  Future<void> _equalizer() => showDialog<void>(
    context: context,
    builder: (_) => WindowsEqualizer(library: library),
  );

  Future<void> _backup() async {
    final file = await getSaveLocation(suggestedName: 'REVOLVIX-library.json');
    if (file == null || !mounted) return;
    final data = {
      'name': 'REVOLVIX Library',
      'tracks': [
        for (final t in _tracks)
          {
            'id': t.id,
            'title': t.title,
            'artist': t.artist,
            'album': t.album,
            'liked': _isTrackLiked(t),
          },
      ],
      'playlists': [
        for (final p in _cachedPlaylists)
          {
            'name': p.name,
            'trackIds': library.playlistTracks(p.id).map((t) => t.id).toList(),
          },
      ],
    };
    try {
      await File(file.path)
          .writeAsString(const JsonEncoder.withIndent('  ').convert(data));
      if (mounted) _notice('Saved library metadata and playlist references.');
    } on FileSystemException {
      if (mounted) _notice('Could not save the library file.');
    }
  }

  Widget _desktopPreferences() => Container(
    padding: const EdgeInsets.all(18),
    margin: const EdgeInsets.only(bottom: 16),
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Keyboard Shortcuts', style: MusicTheme.title),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final label in const [
              'Space   Play / Pause',
              'Ctrl+K   Search',
              'Ctrl+O   Import',
              '← / →   Seek 5s',
              '↑ / ↓   Volume',
              'M   Mute',
              'L   Like',
              'F   Now Playing',
              'Esc   Close',
            ])
              Chip(
                label: Text(label, style: const TextStyle(fontSize: 12)),
                side: BorderSide(color: _rim),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            _pill('Open Equalizer & DSP', Icons.equalizer, _equalizer),
            _pill(
              'Audio controls',
              Icons.tune,
              () => _togglePanel(_DesktopPanel.audio),
            ),
            TextButton.icon(
              onPressed: _backup,
              icon: const Icon(Icons.download),
              label: const Text('Export JSON Backup'),
            ),
            TextButton.icon(
              onPressed: _importPlaylist,
              icon: const Icon(Icons.file_open),
              label: const Text('Import M3U / JSON'),
            ),
            TextButton.icon(
              onPressed: () => _openLibraryTab(0),
              icon: const Icon(Icons.library_music_outlined),
              label: const Text('Library & Local Data'),
            ),
          ],
        ),
      ],
    ),
  );

  void _togglePanel(_DesktopPanel panel) =>
      _updateDesktop(() => _panel = _panel == panel ? null : panel);

  Widget _drawer() {
    final isQueueOrLyrics =
        _panel == _DesktopPanel.queue || _panel == _DesktopPanel.lyrics;
    final showLive =
        playback.hasTrack && library.setting('live-background') != 'off';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _black ? const Color(0xff0d0f14) : const Color(0xfffff9ee),
        border: Border(left: BorderSide(color: _rim)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListenableBuilder(
          listenable: playback,
          builder: (_, _) => Stack(
            fit: StackFit.expand,
            children: [
              if (showLive)
                AmbientArtworkBackground(
                  program: widget.program,
                  artworkPath: playback.activeCoverPath,
                  artworkUrl: playback.activeCoverUrl,
                  effects: true,
                  reduceMotion: _reduced,
                ),
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
                    child: Row(
                      children: [
                        if (isQueueOrLyrics)
                          Expanded(
                            child: PanelSegmentTabs(
                              selected: _panel == _DesktopPanel.lyrics ? 1 : 0,
                              onChanged: (i) => _updateDesktop(
                                () => _panel = i == 1
                                    ? _DesktopPanel.lyrics
                                    : _DesktopPanel.queue,
                              ),
                            ),
                          )
                        else ...[
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Text(
                              'Audio Controls',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Spacer(),
                        ],
                        const SizedBox(width: 6),
                        _icon(
                          'Close panel',
                          Icons.close,
                          () => _updateDesktop(() => _panel = null),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: switch (_panel) {
                      _DesktopPanel.audio => SingleChildScrollView(
                        child: AudioControlsSheet(playback: playback),
                      ),
                      _DesktopPanel.queue => QueueSheet(
                        playback: playback,
                        embedded: true,
                      ),
                      _DesktopPanel.lyrics =>
                        playback.hasTrack
                            ? LyricsPanel(
                                key: ValueKey(playback.activeId),
                                library: library,
                                playback: playback,
                                embedded: true,
                                effects: _effects,
                                reduced: _reduced,
                                preview: widget.preview,
                              )
                            : const Center(
                                child: Text('Play a song to see lyrics.'),
                              ),
                      null => const SizedBox.shrink(),
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _mute() {
    final volume = playback.player.volume;
    if (volume > 0) _previousVolume = volume;
    playback.volume(volume == 0 ? _previousVolume : 0);
  }

  bool _handleWindowsKey(KeyEvent event) {
    if (!_desktop || ModalRoute.of(context)?.isCurrent != true) return false;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      return false;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && _panel != null) {
      _updateDesktop(() => _panel = null);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      playback.volume(
        (playback.player.volume +
                (key == LogicalKeyboardKey.arrowUp ? .05 : -.05))
            .clamp(0, 1),
      );
    } else if (key == LogicalKeyboardKey.keyM) {
      if (event is KeyDownEvent) _mute();
    } else if (!playback.hasTrack) {
      return false;
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final ms =
          playback.player.position.inMilliseconds +
          (key == LogicalKeyboardKey.arrowLeft ? -5000 : 5000);
      playback.seek(
        Duration(
          milliseconds: ms.clamp(
            0,
            playback.duration?.inMilliseconds ?? 2147483647,
          ),
        ),
      );
    } else if (key == LogicalKeyboardKey.keyL) {
      if (event is KeyDownEvent) _togglePlaybackLike();
    } else if (key == LogicalKeyboardKey.keyF) {
      if (event is KeyDownEvent) _openPlayer(_reduced);
    } else {
      return false;
    }
    return true;
  }

  Widget _transport(double width) {
    final loaded = playback.hasTrack;
    final audio = playback.player;
    final loop = audio.loopMode;
    final liked = loaded && _isPlaybackLiked(playback);
    final full = width >= 1040;
    final duration = playback.duration ?? Duration.zero;
    return Container(
      decoration: BoxDecoration(
        color: _black ? const Color(0xff14161a) : const Color(0xfffff9ea),
        border: Border(top: BorderSide(color: _rim)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playback.error case final error?)
            Text(
              error,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: _colors.error),
            ),
          SizedBox(
            height: 90,
            child: Row(
              children: [
                SizedBox(
                  width: full ? 272 : 184,
                  child: loaded
                      ? Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => _openPlayer(_reduced),
                                child: Row(
                                  children: [
                                    TrackArtwork(
                                      size: full ? 56 : 42,
                                      path: playback.activeCoverPath,
                                      url: playback.activeCoverUrl,
                                      radius: 10,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          _line(
                                            playback.activeTitle ?? '',
                                            bold: true,
                                          ),
                                          _line(
                                            playback.activeArtist ?? '',
                                            small: true,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            _icon(
                              liked ? 'Unlike song' : 'Like song',
                              liked ? Icons.favorite : Icons.favorite_border,
                              _togglePlaybackLike,
                              active: liked,
                            ),
                          ],
                        )
                      : Text(
                          'Pick a song to start listening',
                          style: TextStyle(color: _muted, fontSize: 12),
                        ),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 672),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: full ? 14 : 6,
                            children: [
                              _icon(
                                'Shuffle',
                                Icons.shuffle,
                                loaded ? playback.shuffle : null,
                                active: audio.shuffleModeEnabled,
                              ),
                              _icon(
                                'Previous track',
                                Icons.skip_previous_rounded,
                                loaded ? playback.previous : null,
                                size: 24,
                              ),
                              IconButton.filled(
                                tooltip: playback.playing ? 'Pause' : 'Play',
                                onPressed: loaded ? playback.toggle : null,
                                style: IconButton.styleFrom(
                                  backgroundColor: _green,
                                  foregroundColor: _ink,
                                ),
                                icon: Icon(
                                  playback.playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 26,
                                ),
                              ),
                              _icon(
                                'Next track',
                                Icons.skip_next_rounded,
                                loaded ? playback.next : null,
                                size: 24,
                              ),
                              _icon(
                                'Repeat: ${loop.name}',
                                loop == LoopMode.one
                                    ? Icons.repeat_one
                                    : Icons.repeat,
                                loaded ? playback.repeat : null,
                                active: loop != LoopMode.off,
                              ),
                            ],
                          ),
                          StreamBuilder<Duration>(
                            stream: audio.positionStream,
                            initialData: audio.position,
                            builder: (_, snapshot) {
                              final position = loaded
                                  ? snapshot.data ?? Duration.zero
                                  : Duration.zero;
                              final max = loaded ? duration.inMilliseconds : 0;
                              return Row(
                                children: [
                                  _line(formatPosition(position), small: true),
                                  Expanded(
                                    child: SizedBox(
                                      height: 26,
                                      child: Slider(
                                        semanticFormatterCallback: (v) =>
                                            formatPosition(
                                              Duration(milliseconds: v.round()),
                                            ),
                                        value: position.inMilliseconds
                                            .clamp(0, max)
                                            .toDouble(),
                                        max: max > 0 ? max.toDouble() : 1,
                                        onChanged: max <= 0
                                            ? null
                                            : (v) => playback.seek(
                                                Duration(
                                                  milliseconds: v.round(),
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                  _line(
                                    formatPosition(
                                      loaded ? duration : Duration.zero,
                                    ),
                                    small: true,
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _icon(
                  'Start Song Radio',
                  Icons.radio_outlined,
                  loaded && !playback.radioLoading
                      ? () async {
                          final ok = await playback.startRadio();
                          if (!ok && mounted) {
                            _notice('No related songs available.');
                          }
                        }
                      : null,
                ),
                _icon(
                  'Lyrics',
                  Icons.mic_none,
                  () => _togglePanel(_DesktopPanel.lyrics),
                  active: _panel == _DesktopPanel.lyrics,
                ),
                _icon(
                  'Playback queue',
                  Icons.queue_music,
                  () => _togglePanel(_DesktopPanel.queue),
                  active: _panel == _DesktopPanel.queue,
                ),
                _icon(
                  'Audio controls',
                  Icons.tune,
                  () => _togglePanel(_DesktopPanel.audio),
                  active: _panel == _DesktopPanel.audio,
                ),
                StreamBuilder<double>(
                  stream: audio.volumeStream,
                  initialData: audio.volume,
                  builder: (_, snapshot) {
                    final v = snapshot.data ?? 1;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _icon(
                          v == 0 ? 'Unmute' : 'Mute',
                          v == 0
                              ? Icons.volume_off_outlined
                              : Icons.volume_up_outlined,
                          _mute,
                        ),
                        if (full)
                          SizedBox(
                            width: 108,
                            child: Slider(
                              value: v.clamp(0, 1),
                              onChanged: playback.volume,
                            ),
                          ),
                      ],
                    );
                  },
                ),
                _icon(
                  'Expand Now Playing',
                  Icons.open_in_full,
                  loaded ? () => _openPlayer(_reduced) : null,
                  size: 16,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
