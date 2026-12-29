import '../widgets/ios_controls.dart';
import '../widgets/app_activity_indicator.dart';
import 'access_log_screen.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/app_icon.dart';
import '../theme/app_style.dart';
import '../theme/glass_surface.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import '../services/community_bookmark_service.dart';
import '../services/community_draft_service.dart';
import '../utils/community_utils.dart';
import '../services/community_photo.dart';
import 'community_detail_screen.dart';
import '../services/api_service.dart';
import '../services/community_service.dart';

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, this.service, this.bookmarks});
  final CommunityService? service;
  final CommunityBookmarkService? bookmarks;
  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  late final service = widget.service ?? CommunityService();
  late final bookmarks = widget.bookmarks ?? CommunityBookmarkService();
  List<Map<String, dynamic>> posts = [];
  Map<String, String> _searchIndex = {};
  Set<String> bookmarkedIds = {};
  int? bookmarkUser;
  String? error, cursor, me;
  bool loading = true, deleting = false, onlyMine = false, isAdmin = false;
  String query = '';
  CommunitySort sort = CommunitySort.newest;
  bool onlyNotices = false,
      onlyPhotos = false,
      onlyBookmarked = false,
      compactPosts = false;
  final search = TextEditingController();
  int loadGeneration = 0;

  static Map<String, String> _buildSearchIndex(
      List<Map<String, dynamic>> rows) {
    final map = <String, String>{};
    for (final p in rows) {
      final id = '${p['id'] ?? ''}';
      if (id.isNotEmpty) {
        map[id] =
            '${p['title'] ?? ''} ${p['body'] ?? ''} ${p['author'] ?? ''}'
                .toLowerCase();
      }
    }
    return map;
  }

  List<Map<String, dynamic>> get visiblePosts {
    final needle = query.trim().toLowerCase();
    return sortCommunityPosts(
        posts.where((p) {
          if (onlyMine && p['mine'] != true) return false;
          if (onlyNotices && p['pinned'] != true) return false;
          if (onlyPhotos && p['hasImage'] != true) return false;
          final id = '${p['id'] ?? ''}';
          if (onlyBookmarked && !bookmarkedIds.contains(id)) return false;
          if (needle.isEmpty) return true;
          final haystack = _searchIndex[id] ??
              '${p['title'] ?? ''} ${p['body'] ?? ''} ${p['author'] ?? ''}'
                  .toLowerCase();
          return haystack.contains(needle);
        }),
        sort);
  }
  @override
  void initState() {
    super.initState();
    refreshBookmarks();
    load();
  }

  Future<void> refreshBookmarks() async {
    int? user;
    try {
      user = await service.tokens.userId();
    } catch (_) {}
    final saved = await bookmarks.load(user);
    if (mounted) {
      setState(() {
        bookmarkUser = user;
        bookmarkedIds = saved;
      });
    }
  }

  Future<void> toggleBookmark(Map<String, dynamic> post) async {
    final id = post['id'];
    if (id is! String || id.isEmpty) return;
    final next = await bookmarks.toggle(bookmarkUser, id);
    if (mounted) setState(() => bookmarkedIds = next);
  }

  @override
  void dispose() {
    search.dispose();
    if (widget.service == null) service.close();
    super.dispose();
  }

  String message(Object e) =>
      e is ApiFailure ? e.message : '요청을 완료하지 못했습니다. 다시 시도해 주세요.';
  Future<void> load({bool more = false}) async {
    if (more && loading) return;
    final generation = ++loadGeneration;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await service
          .request('list', {if (more && cursor != null) 'cursor': cursor});
      final rows = (result['posts'] as List)
          .whereType<Map>()
          .map((p) => Map<String, dynamic>.from(p))
          .toList();
      if (!mounted || generation != loadGeneration) return;
      setState(() {
        final nextPosts = more
            ? [
                ...posts,
                ...rows.where((r) => !posts.any((p) => p['id'] == r['id']))
              ]
            : rows;
        posts = nextPosts;
        _searchIndex = _buildSearchIndex(nextPosts);
        cursor = result['cursor'] as String?;
        me = result['me'] is Map ? result['me']['name'] as String? : null;
        isAdmin = result['me'] is Map && result['me']['isAdmin'] == true;
      });
    } catch (e) {
      if (mounted && generation == loadGeneration) {
        setState(() => error = message(e));
      }
    } finally {
      if (mounted && generation == loadGeneration) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> openPost(Map<String, dynamic> post) async {
    FocusScope.of(context).unfocus();
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => CommunityDetailScreen(
                service: service,
                bookmarks: bookmarks,
                id: post['id'] as String)));
    if (mounted) {
      await refreshBookmarks();
      load();
    }
  }

  void resetFilters() {
    search.clear();
    setState(() {
      query = '';
      onlyMine = false;
      onlyNotices = false;
      onlyPhotos = false;
      onlyBookmarked = false;
      sort = CommunitySort.newest;
    });
  }

  Future<void> compose() async {
    final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => CommunityComposer(service: service, name: me)));
    if (saved == true && mounted) load();
  }

  Future<void> remove(Map<String, dynamic> post) async {
    if (deleting) return;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AppAlertDialog(
                title: Text('이 글을 삭제할까요?'),
                content: Text('삭제한 글은 복구할 수 없습니다.'),
                actions: [
                  AppButton.plain(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: Text('취소')),
                  AppButton.plain(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: Text('삭제'))
                ]));
    if (confirmed != true || !mounted) return;
    setState(() => deleting = true);
    try {
      await service.request('delete', {'id': post['id']});
      if (mounted) await load();
    } catch (e) {
      if (mounted) {
        AppNotice.of(context).showSnackBar(SnackBar(content: Text(message(e))));
      }
    } finally {
      if (mounted) setState(() => deleting = false);
    }
  }

  String stamp(Object? value) {
    final ms = value is num ? value.toInt() : 0;
    if (ms <= 0) return '';
    final date = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${date.month}.${date.day} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildPostCard(BuildContext context, Map<String, dynamic> post) {
    final isSaved = bookmarkedIds.contains('${post['id']}');
    return GlassCard(
        semanticContainer: false,
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
            padding: EdgeInsets.all(compactPosts ? 16 : 22),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const CircleAvatar(
                    radius: 18,
                    child: AppSymbol(Icons.person_outline, size: 20)),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('${post['author']}',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(stamp(post['createdAt']),
                          style: const TextStyle(fontSize: 12))
                    ])),
                IconButton(
                    tooltip: isSaved ? '저장 취소' : '관심 글 저장',
                    onPressed: () => toggleBookmark(post),
                    icon: AppSymbol(
                        isSaved ? Icons.bookmark : Icons.bookmark_border,
                        color: isSaved ? AppStyle.blueOf(context) : null)),
                if (post['mine'] == true)
                  IconButton(
                      tooltip: '내 글 삭제',
                      onPressed: deleting ? null : () => remove(post),
                      icon: const AppSymbol(Icons.delete_outline))
              ]),
              const SizedBox(height: 18),
              if (post['pinned'] == true) const Chip(label: Text('공지')),
              if (post['hasImage'] == true) const Text('사진 첨부'),
              InkWell(
                  onTap: () => openPost(post),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text('${post['title']}',
                          style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              height: 1.4)))),
              const SizedBox(height: 10),
              Text('${post['body']}',
                  maxLines: compactPosts ? 1 : 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, height: 1.7)),
              const SizedBox(height: 12),
              AppButton.outlinedIcon(
                  onPressed: () => openPost(post),
                  icon: const AppSymbol(Icons.chat_bubble_outline),
                  label: const Text('댓글 · 좋아요')),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    final visible = visiblePosts;
    final hasLoadMore = cursor != null && !loading;
    return Scaffold(
      appBar: AppNavigationBar(title: Text('커뮤니티'), actions: [
        if (isAdmin)
          IconButton(
              tooltip: '접속 기록',
              icon: const AppSymbol(Icons.history),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => const AccessLogScreen()))),
        if (isAdmin)
          IconButton(
              tooltip: '신고 관리',
              icon: AppSymbol(Icons.admin_panel_settings_outlined),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) =>
                          CommunityReportsScreen(service: service)))),
        IconButton(
            tooltip: '새로고침',
            onPressed: loading ? null : load,
            icon: AppSymbol(Icons.refresh))
      ]),
      floatingActionButton: me == null
          ? null
          : AppStyle.isIos(context)
              ? AppButton.filledIcon(
                  onPressed: loading ? null : compose,
                  icon: AppIcon(AppIconKind.compose),
                  label: const Text('글쓰기'))
              : FloatingActionButton.extended(
                  onPressed: loading ? null : compose,
                  icon: AppIcon(AppIconKind.compose),
                  label: Text('글쓰기')),
      body: Center(
          child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 760),
              child: RefreshIndicator.adaptive(
                  onRefresh: load,
                  child: ListView.builder(
                      physics: AlwaysScrollableScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(20, 16, 20, 100),
                      itemCount: 1 + visible.length + (hasLoadMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index > 0) {
                          final postIdx = index - 1;
                          if (postIdx < visible.length) {
                            return _buildPostCard(context, visible[postIdx]);
                          }
                          return AppButton.outlined(
                              onPressed: () => load(more: true),
                              child: Text('이전 글 더 보기'));
                        }
                        return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (AppStyle.isBeta(context))
                                Semantics(
                                    container: true,
                                    explicitChildNodes: true,
                                    child: GlassSurface(
                                        padding: EdgeInsets.all(24),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(children: [
                                                AppSymbol(Icons.spa_outlined,
                                                    color: AppStyle.mintOf(
                                                        context),
                                                    size: 18),
                                                SizedBox(width: 8),
                                                Text('우리의 작은 쉼터',
                                                    style: TextStyle(
                                                        color: AppStyle.mintOf(
                                                            context),
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w700))
                                              ]),
                                              SizedBox(height: 14),
                                              Text('함께 나누는 이야기',
                                                  style: TextStyle(
                                                      fontSize: 26,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: AppStyle.inkOf(
                                                          context))),
                                              SizedBox(height: 10),
                                              Text(
                                                  me == null
                                                      ? '동료들과 일상의 이야기를 나눠보세요.'
                                                      : '$me 님, 오늘의 이야기를 들려주세요.',
                                                  style: TextStyle(
                                                      height: 1.7,
                                                      color: AppStyle.mutedOf(
                                                          context))),
                                            ])))
                              else ...[
                                Text('함께 나누는 이야기',
                                    style: TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.w800)),
                                SizedBox(height: 10),
                                Text(
                                    me == null
                                        ? '동료들과 일상의 이야기를 나눠보세요.'
                                        : '$me 님, 오늘의 이야기를 들려주세요.',
                                    style: TextStyle(height: 1.6)),
                                SizedBox(height: 24),
                              ],
                              if (AppStyle.isBeta(context))
                                SizedBox(height: 24),
                              AppTextField(
                                  controller: search,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (_) =>
                                      FocusScope.of(context).unfocus(),
                                  onTapOutside: (_) =>
                                      FocusScope.of(context).unfocus(),
                                  onChanged: (v) => setState(() => query = v),
                                  decoration: InputDecoration(
                                      suffixIcon: query.isEmpty
                                          ? null
                                          : IconButton(
                                              tooltip: '검색 지우기',
                                              onPressed: () {
                                                search.clear();
                                                setState(() => query = '');
                                              },
                                              icon: AppSymbol(Icons.close)),
                                      labelText: '불러온 글 검색',
                                      hintText: '제목 · 내용 · 작성자',
                                      prefixIcon: AppSymbol(Icons.search))),
                              SizedBox(height: 12),
                              Wrap(spacing: 8, children: [
                                AppChoiceChip(
                                    label: Text('내 글만'),
                                    selected: onlyMine,
                                    onSelected: (v) =>
                                        setState(() => onlyMine = v)),
                                AppChoiceChip(
                                    label: Text('공지'),
                                    selected: onlyNotices,
                                    onSelected: (v) =>
                                        setState(() => onlyNotices = v)),
                                AppChoiceChip(
                                    label: Text('사진 있는 글'),
                                    selected: onlyPhotos,
                                    onSelected: (v) =>
                                        setState(() => onlyPhotos = v)),
                                AppChoiceChip(
                                    label: Text(bookmarkedIds.isEmpty
                                        ? '저장한 글'
                                        : '저장한 글 ${bookmarkedIds.length}'),
                                    selected: onlyBookmarked,
                                    onSelected: (v) =>
                                        setState(() => onlyBookmarked = v)),
                                Chip(label: Text('불러온 글 ${posts.length}개')),
                                if (query.isNotEmpty ||
                                    onlyMine ||
                                    onlyNotices ||
                                    onlyPhotos ||
                                    onlyBookmarked ||
                                    sort != CommunitySort.newest)
                                  AppButton.plain(
                                      onPressed: resetFilters,
                                      child: Text('필터 초기화'))
                              ]),
                              SizedBox(height: 12),
                              Align(
                                  alignment: Alignment.centerRight,
                                  child: AppButton.plainIcon(
                                      onPressed: () => setState(
                                          () => compactPosts = !compactPosts),
                                      icon: AppSymbol(compactPosts
                                          ? Icons.view_agenda_outlined
                                          : Icons.view_list_outlined),
                                      label: Text(
                                          compactPosts ? '자세히 보기' : '간단히 보기'))),
                              Text('정렬 · 불러온 글 기준',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: AppStyle.mutedOf(context))),
                              SizedBox(height: 6),
                              Wrap(spacing: 8, runSpacing: 4, children: [
                                for (final option in [
                                  (CommunitySort.newest, '최신순'),
                                  (CommunitySort.oldest, '오래된순'),
                                  (CommunitySort.notices, '공지 먼저'),
                                ])
                                  AppChoiceChip(
                                      label: Text(option.$2),
                                      selected: sort == option.$1,
                                      onSelected: (selected) {
                                        if (selected) {
                                          setState(() => sort = option.$1);
                                        }
                                      }),
                              ]),
                              SizedBox(height: 12),
                              if (!loading &&
                                  (query.isNotEmpty ||
                                      onlyMine ||
                                      onlyNotices ||
                                      onlyPhotos ||
                                      onlyBookmarked))
                                Padding(
                                    padding: EdgeInsets.only(bottom: 12),
                                    child: Semantics(
                                        container: true,
                                        child: Text(
                                            '검색 결과 ${visible.length}개 · 불러온 글 기준',
                                            style: TextStyle(
                                                color: AppStyle.mutedOf(
                                                    context))))),
                              if (!loading &&
                                  posts.isNotEmpty &&
                                  visible.isEmpty)
                                Text('검색 조건에 맞는 글이 없어요. 이전 글도 불러와 보세요.'),
                              if (error != null)
                                GlassCard(
                                    child: Padding(
                                        padding: EdgeInsets.all(20),
                                        child: Column(children: [
                                          Text(error!),
                                          SizedBox(height: 12),
                                          AppButton.outlined(
                                              onPressed: loading ? null : load,
                                              child: Text('다시 시도'))
                                        ]))),
                              if (loading && posts.isNotEmpty)
                                AppProgressIndicator(),
                              if (loading && posts.isEmpty)
                                Padding(
                                    padding: EdgeInsets.all(24),
                                    child: AppStyle.isBeta(context)
                                        ? const LoadingSkeleton(
                                            label: '동료들의 이야기를 불러오고 있어요.',
                                            scrollable: false)
                                        : Center(
                                            child: AppActivityIndicator())),
                              if (!loading && error == null && posts.isEmpty)
                                Padding(
                                    padding: EdgeInsets.symmetric(vertical: 64),
                                    child: Column(children: [
                                      AppIcon(AppIconKind.community, size: 48),
                                      SizedBox(height: 16),
                                      Text('아직 이야기가 없어요.',
                                          style: TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w800)),
                                      SizedBox(height: 8),
                                      Text('첫 번째 이야기를 남겨보세요.')
                                    ])),
                            ]);
                      })))),
    );
  }
}

class CommunityComposer extends StatefulWidget {
  const CommunityComposer(
      {super.key, required this.service, required this.name, this.post});
  final CommunityService service;
  final String? name;
  final Map<String, dynamic>? post;
  @override
  State<CommunityComposer> createState() => _CommunityComposerState();
}

class _CommunityComposerState extends State<CommunityComposer> {
  final title = TextEditingController(), body = TextEditingController();
  late final String id = newCommunityId();
  final drafts = CommunityDraftService();
  Timer? draftTimer;
  int? draftUser;
  bool draftReady = false, published = false;
  String? draftStatus;
  bool get editing => widget.post != null;
  @override
  void initState() {
    super.initState();
    restoreDraft();
  }

  Future<void> restoreDraft() async {
    try {
      if (editing) {
        title.text = '${widget.post!['title']}';
        body.text = '${widget.post!['body']}';
      } else {
        draftUser = await widget.service.tokens.userId();
        final d = draftUser == null ? null : await drafts.load(draftUser!);
        if (!mounted) return;
        if (d != null) {
          title.text = d['title'] as String;
          body.text = d['body'] as String;
          draftStatus = '임시저장한 글을 불러왔습니다.';
        }
      }
    } catch (_) {
      draftStatus = '임시저장을 확인하지 못했습니다.';
    } finally {
      if (mounted) {
        setState(() => draftReady = true);
        title.addListener(scheduleDraft);
        body.addListener(scheduleDraft);
      }
    }
  }

  void scheduleDraft() {
    if (editing || published) return;
    draftTimer?.cancel();
    draftTimer =
        Timer(Duration(milliseconds: 600), () => unawaited(saveDraft()));
  }

  Future<void> saveDraft() async {
    final user = draftUser;
    if (editing || published || user == null) return;
    final t = title.text, b = body.text;
    try {
      await drafts.save(user, t, b);
      if (mounted) setState(() => draftStatus = '제목·내용 임시저장됨 · 사진은 제외');
    } catch (_) {
      if (mounted) {
        setState(() => draftStatus = '임시저장에 실패했습니다. 내용을 복사해 보관해 주세요.');
      }
    }
  }

  Map<String, dynamic>? image;
  final _photoCache = CommunityPhotoBytesCache();
  bool picking = false;
  Future<void> pickPhoto() async {
    if (picking || saving) return;
    setState(() => picking = true);
    try {
      final result = await pickCommunityPhoto();
      if (mounted && result != null) setState(() => image = result);
    } catch (_) {
      if (mounted) {
        setState(() => error = '사진을 읽지 못했습니다. JPG·PNG 사진을 다시 선택해 주세요.');
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  bool saving = false;
  String? error;
  @override
  void dispose() {
    draftTimer?.cancel();
    _photoCache.clear();
    title.removeListener(scheduleDraft);
    body.removeListener(scheduleDraft);
    if (!editing && !published && draftReady) {
      unawaited(saveDraft());
    }
    title.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    if (title.text.trim().isEmpty || body.text.trim().isEmpty) {
      setState(() => error = '제목과 내용을 입력해 주세요.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      draftTimer?.cancel();
      await widget.service.request(editing ? 'edit' : 'create', {
        'id': editing ? widget.post!['id'] : id,
        if (editing) 'mutationId': id,
        'title': title.text,
        'body': body.text,
        if (image != null) 'image': image
      });
      published = true;
      if (!editing && draftUser != null) {
        try {
          await drafts.clear(draftUser!);
        } catch (_) {
          /* Posting succeeded; never resend because draft cleanup failed. */
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() =>
            error = e is ApiFailure ? e.message : '글을 등록하지 못했습니다. 다시 시도해 주세요.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget submitButton() => AppButton.filled(
      onPressed: saving || picking || !draftReady ? null : save,
      child: Text(saving
          ? '저장 중…'
          : editing
              ? '수정 저장'
              : '글 등록'));

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !saving && !picking,
      child: Scaffold(
        appBar: AppNavigationBar(title: Text(editing ? '이야기 수정' : '이야기 쓰기')),
        bottomNavigationBar: AppStyle.isBeta(context)
            ? Padding(
                padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(context).bottom),
                child: SafeArea(
                    top: false,
                    child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Center(
                            heightFactor: 1,
                            child: ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: 760),
                                child: GlassSurface(
                                    padding: EdgeInsets.all(10),
                                    child: SizedBox(
                                        width: double.infinity,
                                        child: submitButton())))))))
            : null,
        body: Center(
            child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 760),
                child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.all(24),
                    children: [
                      Text('작성자 · ${widget.name ?? '로그인 사용자'}',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      SizedBox(height: 24),
                      AppTextField(
                          controller: title,
                          enabled: !saving && draftReady,
                          maxLength: 80,
                          decoration: InputDecoration(
                              labelText: '제목', hintText: '어떤 이야기를 나누고 싶으세요?')),
                      SizedBox(height: 20),
                      AppTextField(
                          controller: body,
                          enabled: !saving && draftReady,
                          maxLength: 2000,
                          minLines: 8,
                          maxLines: 16,
                          decoration: InputDecoration(
                              labelText: '내용',
                              alignLabelWithHint: true,
                              hintText: '동료들에게 전하고 싶은 이야기를 적어주세요.')),
                      if (editing) Text('수정 시 기존 사진은 유지됩니다.'),
                      if (!editing && communityPhotoAvailable)
                        AppButton.outlinedIcon(
                            onPressed: saving || picking ? null : pickPhoto,
                            icon: AppSymbol(Icons.add_photo_alternate_outlined),
                            label: Text(picking ? '사진 준비 중…' : '사진 첨부')),
                      if (image != null) ...[
                        () {
                          final (bytes, :invalid) = _photoCache.resolve(image);
                          if (invalid || bytes == null) {
                            return const Text('사진을 표시하지 못했습니다.');
                          }
                          return Image.memory(bytes,
                              height: 180,
                              gaplessPlayback: true,
                              semanticLabel: '첨부할 사진',
                              errorBuilder: (_, __, ___) =>
                                  const Text('사진을 표시하지 못했습니다.'));
                        }(),
                        AppButton.plain(
                            onPressed: saving
                                ? null
                                : () => setState(() {
                                      image = null;
                                      _photoCache.clear();
                                    }),
                            child: Text('사진 제거')),
                        Text('사진 1장 · 최대 512KB · 위치 정보 없이 전송'),
                      ],
                      if (!draftReady) AppProgressIndicator(),
                      if (!editing) ...[
                        if (draftStatus != null)
                          Text(draftStatus!, style: TextStyle(fontSize: 12)),
                        AppButton.plain(
                            onPressed: saving || !draftReady ? null : saveDraft,
                            child: Text('제목·내용 임시저장')),
                      ],
                      if (error != null)
                        Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Semantics(
                                liveRegion: true, child: Text(error!))),
                      SizedBox(height: 20),
                      if (!AppStyle.isBeta(context)) submitButton(),
                    ]))),
      ));
}
