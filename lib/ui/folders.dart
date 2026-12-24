part of '../main.dart';

const _folderColors = [
  0xff1d4ed8,
  0xffd9632b,
  0xffb8386a,
  0xff2f7d5b,
  0xff8a6d00,
  0xff6a45b0,
];

extension _Folders on _FetchyAppState {
  Color folderColor(Map<String, dynamic> folder) {
    final from = folder['platform'] == null
        ? null
        : services[serviceOf(folder['platform']).id];
    return from?.color ??
        Color((folder['color'] as num?)?.toInt() ?? _folderColors.first);
  }

  Set<String> folderDescendants(String id) {
    final result = {id};
    var count = 0;
    while (count != result.length) {
      count = result.length;
      result.addAll(
        folders
            .where((f) => result.contains(f['parentId']))
            .map((f) => '${f['id']}'),
      );
    }
    return result;
  }

  String folderPath(Map<String, dynamic> folder) {
    final parts = ['${folder['name']}'];
    var parent = folder['parentId'];
    final visited = {'${folder['id']}'};
    while (parent != null && '$parent'.isNotEmpty && visited.add('$parent')) {
      final item = folders.where((f) => f['id'] == parent).firstOrNull;
      if (item == null) break;
      parts.insert(0, '${item['name']}');
      parent = item['parentId'];
    }
    return parts.join(' / ');
  }

  void leaveFolder() {
    browseFolder =
        folders
            .where((f) => f['id'] == browseFolder)
            .firstOrNull?['parentId']
            ?.toString() ??
        '';
  }

  Widget folderPage(BuildContext context) {
    final folder = folders.firstWhere((f) => f['id'] == browseFolder);
    final inside =
        files.where((f) => '${f['folderId'] ?? ''}' == browseFolder).toList()
          ..sort((a, b) => savedAt(b).compareTo(savedAt(a)));
    final children = folders.any((f) => f['parentId'] == browseFolder);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 8, 6),
          child: Row(
            children: [
              IconButton(
                tooltip: '뒤로',
                onPressed: () => redraw(leaveFolder),
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 21),
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    folderPath(folder),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.3,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '안에 폴더 만들기',
                onPressed: () => createFolder(parentId: browseFolder),
                icon: const Icon(Icons.add_rounded),
              ),
              IconButton(
                tooltip: '폴더 관리',
                onPressed: () => folderMenu(folder),
                icon: const Icon(Icons.more_vert_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: CustomScrollView(
            key: PageStorageKey('folder:$browseFolder'),
            slivers: [
              if (children) ...folderCards(context, browseFolder),
              if (inside.isNotEmpty)
                grid(files: inside, within: inside, lead: inside.length > 2),
              if (inside.isEmpty && !children)
                const SliverToBoxAdapter(
                  child: Nothing(
                    '빈 폴더예요',
                    '파일을 받을 때 이 폴더를 고르거나,\n받은 파일을 옮겨 넣어 보세요.',
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> folderCards(BuildContext context, String parent) {
    final list =
        folders
            .where(
              (f) =>
                  (f['parentId']?.toString() ?? '') == parent &&
                  (parent.isNotEmpty || matches(f)),
            )
            .toList()
          ..sort((a, b) {
            final star = (b['favorite'] == true ? 1 : 0).compareTo(
              a['favorite'] == true ? 1 : 0,
            );
            return star != 0
                ? star
                : '${a['name']}'.toLowerCase().compareTo(
                    '${b['name']}'.toLowerCase(),
                  );
          });
    // Files not in any folder must stay findable from here.
    final loose = parent.isEmpty && query.isEmpty
        ? files.where((f) => '${f['folderId'] ?? ''}'.isEmpty).length
        : 0;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        sliver: SliverLayoutBuilder(
          builder: (context, box) {
            final columns = (box.crossAxisExtent / 170).floor().clamp(2, 5);
            final width = (box.crossAxisExtent - 12 * (columns - 1)) / columns;
            final text = MediaQuery.textScalerOf(context).scale(44);
            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
                mainAxisExtent: width / 1.22 + 18 + text,
              ),
              itemCount: list.length,
              itemBuilder: (context, i) => folderCard(context, list[i]),
            );
          },
        ),
      ),
      if (parent.isEmpty) ...[
        if (loose > 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                '폴더에 넣지 않은 파일 $loose개는 보관함에서 볼 수 있어요.',
                style: TextStyle(fontSize: 13, color: Tone.of(context).muted),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Btn('새 폴더', () => createFolder(), icon: Icons.add_rounded),
          ),
        ),
      ],
    ];
  }

  Widget folderCard(BuildContext context, Map<String, dynamic> folder) {
    final tone = Tone.of(context);
    final all = folderDescendants('${folder['id']}');
    final inside = files.where((f) => all.contains(f['folderId'])).toList()
      ..sort((a, b) => savedAt(b).compareTo(savedAt(a)));
    Widget cell(int i) {
      if (i < inside.length) wantDetails(inside[i]);
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: i < inside.length
            ? MediaCover(
                source: coverOf(detailFor(inside[i])),
                icon: fileIcon(inside[i]['mime']),
              )
            : const ColoredBox(
                color: Color(0x40ffffff),
                child: SizedBox.expand(),
              ),
      );
    }

    return Semantics(
      container: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onLongPress: () => folderMenu(folder),
        onTap: () => redraw(() => browseFolder = '${folder['id']}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomPaint(
                painter: _FolderPainter(folderColor(folder)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 20, 10, 10),
                  child: Row(
                    spacing: 4,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 8, child: cell(0)),
                      Expanded(
                        flex: 5,
                        child: Column(
                          spacing: 4,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: cell(1)),
                            Expanded(child: cell(2)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${folder['favorite'] == true ? '★ ' : ''}${folder['name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${inside.length}개',
                        style: TextStyle(fontSize: 13, color: tone.muted),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: IconButton(
                    tooltip: '${folder['name']} 폴더 관리',
                    padding: EdgeInsets.zero,
                    onPressed: () => folderMenu(folder),
                    icon: const Icon(Icons.more_vert_rounded),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> folderMenu(Map<String, dynamic> folder) async {
    final id = '${folder['id']}';
    final action = await menuSheet(folderPath(folder), [
      (
        'favorite',
        folder['favorite'] == true ? '즐겨찾기 빼기' : '즐겨찾기',
        Icons.star_outline_rounded,
        null,
      ),
      ('rename', '이름 바꾸기', Icons.edit_outlined, null),
      ('child', '안에 폴더 만들기', Icons.create_new_folder_outlined, null),
      ('move', '다른 폴더로 옮기기', Icons.drive_file_move_outlined, null),
      ('open', '파일 앱에서 열기', Icons.open_in_new_rounded, null),
      ('delete', '폴더 지우기', Icons.delete_outline_rounded, '파일은 위 폴더로 옮겨 둬요'),
    ]);
    switch (action) {
      case 'favorite':
        await mutate('favorite', {
          'kind': 'folders',
          'id': id,
          'value': folder['favorite'] != true,
        });
      case 'rename':
        final name = await askText(
          '이름 바꾸기',
          '이름',
          initial: '${folder['name']}',
        );
        if (name != null) {
          await mutate('folderRename', {'id': id, 'name': name});
        }
      case 'child':
        await createFolder(parentId: id);
      case 'move':
        final parent = await chooseFolder(
          title: '어디로 옮길까요?',
          first: '맨 위',
          current: folder['parentId']?.toString() ?? '',
          exclude: id,
        );
        if (parent != null) {
          await mutate('folderMove', {
            'id': id,
            if (parent.isNotEmpty) 'parentId': parent,
          });
        }
      case 'open':
        await invoke('folderOpen', {'id': id});
      case 'delete':
        if (await confirm(
          '이 폴더를 지울까요?',
          '안에 있는 파일과 폴더는 위 폴더로 옮겨 두고, 이 폴더만 지워요.',
        )) {
          await mutate('folderDelete', {'id': id});
        }
    }
  }

  /// Empty string means the first row; null means nothing was chosen.
  Future<String?> chooseFolder({
    required String title,
    required String first,
    String current = '',
    String? exclude,
  }) {
    final hidden = exclude == null ? <String>{} : folderDescendants(exclude);
    return openSheet<String>((context) {
      final list = folders.where((f) => !hidden.contains('${f['id']}')).toList()
        ..sort(
          (a, b) =>
              folderPath(a)
                  .toLowerCase()
                  .compareTo(folderPath(b).toLowerCase()),
        );
      return SheetFrame(
        title: title,
        footer: [
          Btn('새 폴더', () async {
            final created = await createFolder();
            if (created != null && context.mounted) {
              Navigator.pop(context, created);
            }
          }, icon: Icons.add_rounded),
        ],
        children: [
          Rows([
            RowTile(
              first,
              icon: Icons.folder_outlined,
              picked: current.isEmpty,
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final folder in list)
              RowTile(
                folderPath(folder),
                leading: Icon(Icons.folder_rounded, color: folderColor(folder)),
                picked: '${folder['id']}' == current,
                onTap: () => Navigator.pop(context, '${folder['id']}'),
              ),
          ]),
        ],
      );
    });
  }

  Future<String?> createFolder({String? parentId}) async {
    if ((settings['rootUri']?.toString() ?? '').isEmpty) {
      if (!await mutate('ensureRoot')) return null;
      if ((settings['rootUri']?.toString() ?? '').isEmpty) return null;
    }
    if (!mounted) return null;
    final parent = folders.where((f) => f['id'] == parentId).firstOrNull;
    return openSheet<String>(
      (_) => _FolderSheet(
        note: parent == null ? null : '${parent['name']} 안에 만들어요',
        create: (name, color) async {
          final result = await invoke('folderCreate', {
            'name': name,
            'parentId': ?(parent == null ? null : parentId),
            'color': color,
          });
          await refresh();
          return result is Map ? asMap(result)['id']?.toString() : null;
        },
      ),
    );
  }
}

class _FolderPainter extends CustomPainter {
  const _FolderPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        0,
        0,
        size.width * .44,
        24,
        topLeft: const Radius.circular(9),
        topRight: const Radius.circular(9),
      ),
      paint,
    );
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        0,
        10,
        size.width,
        size.height,
        topRight: const Radius.circular(16),
        bottomLeft: const Radius.circular(16),
        bottomRight: const Radius.circular(16),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_FolderPainter old) => old.color != color;
}

class _FolderSheet extends StatefulWidget {
  const _FolderSheet({required this.create, this.note});
  final Future<String?> Function(String name, int color) create;
  final String? note;
  @override
  State<_FolderSheet> createState() => _FolderSheetState();
}

class _FolderSheetState extends State<_FolderSheet> {
  final name = TextEditingController();
  int color = _folderColors.first;
  bool saving = false;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> done() async {
    if (saving || name.text.trim().isEmpty) return;
    setState(() => saving = true);
    final result = await widget.create(name.text.trim(), color);
    if (!mounted) return;
    if (result != null) {
      Navigator.pop(context, result);
    } else {
      setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    title: '새 폴더',
    sub: widget.note,
    footer: [
      Btn(
        saving ? '만드는 중' : '만들기',
        saving || name.text.trim().isEmpty ? null : done,
        look: Look.blue,
      ),
    ],
    children: [
      Field(
        '이름',
        child: TextField(
          controller: name,
          autofocus: true,
          maxLength: 60,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => done(),
          decoration: const InputDecoration(hintText: '예: 여행', counterText: ''),
        ),
      ),
      Field(
        '색',
        child: Wrap(
          spacing: 4,
          children: [
            for (final (i, c) in _folderColors.indexed)
              Semantics(
                button: true,
                selected: c == color,
                label: '색 ${i + 1}',
                child: InkResponse(
                  onTap: () => setState(() => color = c),
                  radius: 24,
                  child: Container(
                    width: 44,
                    height: 44,
                    padding: const EdgeInsets.all(5),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                      ),
                      child: c == color
                          ? const Icon(
                              Icons.check_rounded,
                              color: Colors.white,
                              size: 20,
                            )
                          : null,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
