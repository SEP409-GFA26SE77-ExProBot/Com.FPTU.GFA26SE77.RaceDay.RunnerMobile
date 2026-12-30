import 'package:flutter/material.dart';
import '../../../../core/errors/app_exceptions.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../runner_exports.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../../authentication/presentation/screens/login_screen.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../../domain/photo_search.dart';
import '../../domain/runner_repository.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';

class PhotosScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final RunnerRepository repository;
  final Registration? initial;
  final String? initialEventId, initialBib;
  final SharePlus? sharing;
  const PhotosScreen({
    super.key,
    required this.api,
    required this.repository,
    this.initial,
    this.initialEventId,
    this.initialBib,
    this.sharing,
  });
  @override
  State<PhotosScreen> createState() => _PhotosScreenState();
}

class _PhotosScreenState extends State<PhotosScreen> {
  final bib = TextEditingController();
  final selected = <String>{};
  String? selectedEvent, searchedEvent, searchedBib, searchError;
  bool initialized = false, busy = false;
  int page = 1, revision = 0, done = 0, total = 0;

  @override
  void dispose() {
    bib.dispose();
    super.dispose();
  }

  Future<
    ({List<Json> events, List<Registration> registrations, String? warning})
  >
  load() async {
    final registrations =
        (widget.api.token.isEmpty
                ? <Registration>[]
                : await widget.repository.registrations())
            .where((r) => r.bib?.isNotEmpty ?? false)
            .toList();
    final options = <String, Json>{
      for (final r in registrations)
        r.eventId: {'id': r.eventId, 'name': r.eventName},
    };
    String? warning;
    try {
      final (catalog, published) = await (
        widget.api.events(),
        widget.api.photoEventIds(),
      ).wait;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final candidates =
          catalog.where((event) {
            if ('${event['status']}'.toLowerCase().contains('cancel')) {
              return false;
            }
            final date = DateTime.tryParse(event['date'] as String? ?? '');
            return published.contains(event['id']) ||
                event['status'] == 'completed' ||
                (date != null && !date.isAfter(today));
          }).toList()..sort((a, b) {
            final priority = (published.contains(b['id']) ? 1 : 0).compareTo(
              published.contains(a['id']) ? 1 : 0,
            );
            return priority != 0
                ? priority
                : '${b['date'] ?? ''}'.compareTo('${a['date'] ?? ''}');
          });
      for (final event in candidates) {
        options.putIfAbsent(event['id'] as String, () => event);
      }
    } on AuthException {
      rethrow;
    } catch (_) {
      warning =
          'Chưa tải được danh sách giải có ảnh công khai. Bạn vẫn có thể tìm ảnh trong các giải đã đăng ký.';
    }
    if (!mounted) {
      return (events: <Json>[], registrations: registrations, warning: warning);
    }
    final requestedEvent = widget.initialEventId;
    if (requestedEvent != null && !options.containsKey(requestedEvent)) {
      final event = await widget.repository.event(requestedEvent);
      options[requestedEvent] = {'id': event.id, 'name': event.name};
    }
    if (!mounted) {
      return (events: <Json>[], registrations: registrations, warning: warning);
    }
    final initial =
        registrations.where((r) => r.id == widget.initial?.id).firstOrNull ??
        registrations.firstOrNull;
    if (selectedEvent == null || !options.containsKey(selectedEvent)) {
      selectedEvent =
          requestedEvent ?? initial?.eventId ?? options.keys.firstOrNull;
    }
    if (!initialized) {
      bib.text =
          widget.initialBib ??
          registrations
              .where((r) => r.eventId == selectedEvent)
              .firstOrNull
              ?.bib ??
          '';
      if (selectedEvent != null && bib.text.isNotEmpty) {
        searchedEvent = selectedEvent;
        searchedBib = bib.text;
      }
      initialized = true;
    }
    return (
      events: options.values.toList(),
      registrations: registrations,
      warning: warning,
    );
  }

  void clearResults() {
    selected.clear();
    searchedEvent = null;
    searchedBib = null;
    searchError = null;
    page = 1;
  }

  void search() {
    if (busy) return;
    final bibs = photoSearchBibs(bib.text);
    if (selectedEvent == null || bibs.isEmpty) {
      setState(() => searchError = 'Chọn giải và nhập số BIB.');
      return;
    }
    if (bibs.length > 25) {
      setState(() => searchError = 'Tìm tối đa 25 số BIB mỗi lần.');
      return;
    }
    setState(() {
      selected.clear();
      searchedEvent = selectedEvent;
      searchedBib = bibs.join(', ');
      page = 1;
      revision++;
      searchError = null;
    });
    FocusScope.of(context).unfocus();
  }

  Future<void> batch(bool share, BuildContext origin) async {
    if (busy || selected.isEmpty) return;
    final ids = selected.toList();
    final box = origin.findRenderObject() as RenderBox;
    final position = box.localToGlobal(Offset.zero) & box.size;
    setState(() {
      busy = true;
      done = 0;
      total = ids.length;
    });
    try {
      if (share) {
        final files = <XFile>[];
        final names = <String>[];
        var failed = 0;
        for (final (index, id) in ids.indexed) {
          try {
            final bytes = await widget.api.downloadPhoto(id);
            final extension = imageExtension(bytes);
            files.add(
              XFile.fromData(
                bytes,
                mimeType: 'image/${extension == 'jpg' ? 'jpeg' : extension}',
              ),
            );
            names.add('raceday-${index + 1}.$extension');
          } on AuthException {
            rethrow;
          } catch (_) {
            failed++;
          }
          if (mounted) setState(() => done = index + 1);
        }
        if (files.isEmpty) {
          throw Exception('Không tải được ảnh đã chọn. Vui lòng thử lại.');
        }
        await (widget.sharing ?? SharePlus.instance).share(
          ShareParams(
            files: files,
            fileNameOverrides: names,
            title: 'Ảnh RaceDay',
            sharePositionOrigin: position,
          ),
        );
        if (failed > 0 && mounted) {
          activityMessage(context, '$failed ảnh không tải được.');
        }
      } else {
        final archive = await photoArchive(widget.api, ids, (value, count) {
          if (mounted) {
            setState(() {
              done = value;
              total = count;
            });
          }
        });
        final saved = await saveRunnerFile(
          archive.bytes,
          'raceday-photos.zip',
          'application/zip',
        );
        if (saved && mounted) {
          activityMessage(
            context,
            'Đã lưu ZIP: ${archive.downloaded} ảnh${archive.failed > 0 ? ', lỗi ${archive.failed} ảnh' : ''}.',
          );
        }
      }
    } catch (e) {
      if (mounted) activityMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        title: const Text('Ảnh sự kiện'),
        actions: [
          if (widget.api.token.isNotEmpty)
            IconButton(
              tooltip: 'Khiếu nại ảnh của tôi',
              icon: const Icon(Icons.report_outlined),
              onPressed: busy
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PhotoDisputesScreen(api: widget.api),
                      ),
                    ),
            ),
        ],
      ),
      body:
          ActivityResource<
            ({
              List<Json> events,
              List<Registration> registrations,
              String? warning,
            })
          >(
            load: load,
            builder: (options, reload) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (options.warning != null)
                  RunnerNotice(options.warning!, onRetry: busy ? null : reload),
                RunnerPanel(
                  title: 'Tìm ảnh theo BIB',
                  children: [
                    if (options.events.isEmpty)
                      const Text('Chưa có giải để tìm ảnh.'),
                    DropdownButtonFormField<String>(
                      key: ValueKey(selectedEvent),
                      initialValue: selectedEvent,
                      isExpanded: true,
                      decoration: AppTheme.formField('Giải chạy'),
                      items: options.events
                          .map(
                            (e) => DropdownMenuItem(
                              value: e['id'] as String,
                              child: Text(
                                '${e['name']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: busy
                          ? null
                          : (id) => setState(() {
                              selectedEvent = id;
                              bib.text =
                                  options.registrations
                                      .where((r) => r.eventId == id)
                                      .firstOrNull
                                      ?.bib ??
                                  '';
                              clearResults();
                            }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: bib,
                      enabled: !busy,
                      decoration: AppTheme.formField(
                        'Số BIB',
                        helperText:
                            'Nhập nhiều BIB cách nhau bằng dấu phẩy hoặc chấm phẩy (tối đa 25).',
                      ),
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => search(),
                      onChanged: (_) => setState(clearResults),
                    ),
                    if (options.registrations
                            .where((r) => r.eventId == selectedEvent)
                            .map((r) => r.bib!.trim().toUpperCase())
                            .toSet()
                            .length >
                        1)
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () {
                                bib.text = options.registrations
                                    .where((r) => r.eventId == selectedEvent)
                                    .map((r) => r.bib!.trim().toUpperCase())
                                    .toSet()
                                    .take(25)
                                    .join(', ');
                                search();
                              },
                        icon: const Icon(Icons.groups_outlined),
                        label: const Text('Tìm ảnh cả nhóm / đăng ký hộ'),
                      ),
                    if (searchError != null)
                      Text(
                        searchError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: busy ? null : search,
                      icon: const Icon(Icons.search),
                      label: const Text('Tìm ảnh'),
                    ),
                  ],
                ),
                if (searchedEvent != null && searchedBib != null)
                  ActivityResource<ActivityPage>(
                    key: ValueKey(
                      '$searchedEvent:$searchedBib:$page:$revision',
                    ),
                    load: () => widget.api.photos(
                      searchedEvent!,
                      searchedBib!,
                      page: page,
                    ),
                    builder: (data, reloadPhotos) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${data.total} ảnh · BIB $searchedBib',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        TextButton.icon(
                          onPressed: busy
                              ? null
                              : () {
                                  selected.clear();
                                  reloadPhotos();
                                },
                          icon: const Icon(Icons.refresh),
                          label: const Text('Tải lại ảnh'),
                        ),
                        if (data.items.isEmpty)
                          const RunnerNotice(
                            'Chưa có ảnh cho BIB này. Ảnh đang xử lý hoặc chưa được xuất bản sẽ xuất hiện sau.',
                          ),
                        if (data.items.isNotEmpty)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Chọn tất cả trên trang (${selected.length})',
                            ),
                            value: data.items.every(
                              (p) => selected.contains(p['id']),
                            ),
                            onChanged: busy
                                ? null
                                : (value) => setState(() {
                                    selected.clear();
                                    if (value == true) {
                                      selected.addAll(
                                        data.items.map(
                                          (p) => p['id'] as String,
                                        ),
                                      );
                                    }
                                  }),
                          ),
                        if (selected.isNotEmpty)
                          Builder(
                            builder: (origin) => Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () => batch(false, origin),
                                  icon: const Icon(Icons.folder_zip_outlined),
                                  label: Text('Tải ${selected.length} ảnh ZIP'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () => batch(true, origin),
                                  icon: const Icon(Icons.share_outlined),
                                  label: const Text('Chia sẻ ảnh đã chọn'),
                                ),
                              ],
                            ),
                          ),
                        if (busy) ...[
                          const LinearProgressIndicator(),
                          Text('Đang chuẩn bị ảnh $done/$total…'),
                        ],
                        for (final photo in data.items)
                          Card(
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                InkWell(
                                  onTap: busy
                                      ? null
                                      : () async {
                                          await Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => PhotoDetailScreen(
                                                api: widget.api,
                                                photoId: photo['id'] as String,
                                                sharing: widget.sharing,
                                              ),
                                            ),
                                          );
                                          if (mounted) {
                                            setState(() {
                                              selected.clear();
                                              revision++;
                                            });
                                          }
                                        },
                                  child: SizedBox(
                                    height: 220,
                                    width: double.infinity,
                                    child: ActivityImage(
                                      photo['url'] as String?,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                CheckboxListTile(
                                  value: selected.contains(photo['id']),
                                  onChanged: busy
                                      ? null
                                      : (value) => setState(() {
                                          value == true
                                              ? selected.add(
                                                  photo['id'] as String,
                                                )
                                              : selected.remove(photo['id']);
                                        }),
                                  title: Text(
                                    'BIB ${jsonRows(photo['tags']).map((t) => t['bib']).join(', ')}',
                                  ),
                                  subtitle: Text(
                                    photo['zone']?.toString() ?? 'Ảnh sự kiện',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (!busy)
                          ActivityPager(
                            data: data,
                            onPage: (value) => setState(() {
                              selected.clear();
                              page = value;
                            }),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
    ),
  );
}

class PhotoDetailScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final String photoId;
  final SharePlus? sharing;
  const PhotoDetailScreen({
    super.key,
    required this.api,
    required this.photoId,
    this.sharing,
  });
  @override
  State<PhotoDetailScreen> createState() => _PhotoDetailScreenState();
}

class _PhotoDetailScreenState extends State<PhotoDetailScreen> {
  bool busy = false;
  Future<void> download() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await widget.api.downloadPhoto(widget.photoId);
      if (mounted) await saveImage(context, bytes, 'raceday-${widget.photoId}');
    } catch (e) {
      if (mounted) activityMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> share(BuildContext origin) async {
    if (busy) return;
    final box = origin.findRenderObject() as RenderBox;
    final position = box.localToGlobal(Offset.zero) & box.size;
    setState(() => busy = true);
    try {
      final bytes = await widget.api.downloadPhoto(widget.photoId);
      final extension = imageExtension(bytes);
      await (widget.sharing ?? SharePlus.instance).share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              mimeType: 'image/${extension == 'jpg' ? 'jpeg' : extension}',
            ),
          ],
          fileNameOverrides: ['raceday-photo.$extension'],
          sharePositionOrigin: position,
          title: 'Ảnh RaceDay',
        ),
      );
    } catch (e) {
      if (mounted) activityMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> copyLink() async {
    try {
      await Clipboard.setData(
        ClipboardData(
          text:
              'https://raceday.site/photos?photoId=${Uri.encodeComponent(widget.photoId)}',
        ),
      );
      if (mounted) activityMessage(context, 'Đã sao chép link ảnh.');
    } catch (_) {
      if (mounted) {
        activityMessage(
          context,
          'Không sao chép được link ảnh. Vui lòng thử lại.',
        );
      }
    }
  }

  Future<void> report() async {
    var api = widget.api;
    if (api.token.isEmpty) {
      final user = await Navigator.push<UserEntity>(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen(returnUser: true)),
      );
      if (!mounted || user == null) return;
      api = RunnerActivityApi(token: user.token);
    }
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PhotoDisputeDialog(api: api, photoId: widget.photoId),
    );
    if (sent == true && mounted) {
      activityMessage(
        context,
        'Đã gửi khiếu nại ảnh. Photographer sẽ kiểm tra; BTC nhận bản sao.',
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Chi tiết ảnh')),
    body: ActivityResource<Json>(
      load: () => widget.api.photo(widget.photoId),
      builder: (photo, reload) => Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(child: ActivityImage(photo['url'] as String?)),
            ),
          ),
          RunnerActionBar(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'BIB ${jsonRows(photo['tags']).map((t) => t['bib']).join(', ')}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      style: AppTheme.primaryAction,
                      onPressed: busy ? null : download,
                      icon: const Icon(Icons.download),
                      label: Text(busy ? 'Đang xử lý…' : 'Lưu ảnh'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : report,
                      icon: const Icon(Icons.report_outlined),
                      label: const Text('Báo sai'),
                    ),
                    Builder(
                      builder: (origin) => OutlinedButton.icon(
                        onPressed: busy ? null : () => share(origin),
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('Chia sẻ ảnh'),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: busy ? null : copyLink,
                      icon: const Icon(Icons.link),
                      label: const Text('Sao chép link ảnh'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class PhotoDisputesScreen extends StatelessWidget {
  final RunnerActivityApi api;
  const PhotoDisputesScreen({super.key, required this.api});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Khiếu nại ảnh của tôi')),
    body: ActivityResource<List<Json>>(
      load: api.photoDisputes,
      builder: (rows, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextButton.icon(
            onPressed: reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Tải lại'),
          ),
          if (rows.isEmpty) const RunnerNotice('Bạn chưa gửi khiếu nại ảnh.'),
          ...rows.map(
            (r) => RunnerPanel(
              title: switch (r['status']) {
                'approved' => 'Đã chấp nhận',
                'rejected' => 'Đã từ chối',
                _ => 'Chờ xử lý',
              },
              children: [
                StatusPill(
                  r['kind'] == 'removal'
                      ? 'Yêu cầu gỡ ảnh'
                      : 'Sai BIB / nhầm ảnh',
                ),
                Text(r['reason'] as String),
                infoLine('Phản hồi', r['reviewNote'] as String?),
                infoLine(
                  'Ngày gửi',
                  localTime(DateTime.tryParse('${r['createdAtUtc'] ?? ''}')),
                ),
                if (r['reviewedAtUtc'] != null)
                  infoLine(
                    'Ngày xử lý',
                    localTime(DateTime.tryParse('${r['reviewedAtUtc']}')),
                  ),
                if (!(r['kind'] == 'removal' && r['status'] != 'rejected'))
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PhotoDetailScreen(
                          api: api,
                          photoId: r['photoId'] as String,
                        ),
                      ),
                    ),
                    child: const Text('Xem ảnh'),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _PhotoDisputeDialog extends StatefulWidget {
  final RunnerActivityApi api;
  final String photoId;
  const _PhotoDisputeDialog({required this.api, required this.photoId});

  @override
  State<_PhotoDisputeDialog> createState() => _PhotoDisputeDialogState();
}

class _PhotoDisputeDialogState extends State<_PhotoDisputeDialog> {
  static const presets = {
    'wrong_bib': 'BIB trên ảnh không phải của tôi',
    'not_me': 'Không phải tôi trong ảnh',
    'privacy': 'Yêu cầu gỡ ảnh (lý do riêng tư)',
    'other': 'Lý do khác',
  };
  final note = TextEditingController();
  final form = GlobalKey<FormState>();
  String preset = 'wrong_bib';
  String? error;
  bool busy = false;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    final extra = note.text.trim();
    final reason = preset == 'other'
        ? extra
        : '${presets[preset]}${extra.isEmpty ? '' : '. $extra'}';
    try {
      await widget.api.reportPhoto(
        widget.photoId,
        reason,
        kind: preset == 'privacy' ? 'removal' : 'wrong-tag',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Báo cáo vấn đề với ảnh'),
      content: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: preset,
                isExpanded: true,
                decoration: AppTheme.formField('Lý do'),
                items: presets.entries
                    .map(
                      (entry) => DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          entry.value,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: busy
                    ? null
                    : (value) => setState(() => preset = value!),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: note,
                enabled: !busy,
                maxLength: 1000,
                maxLines: 3,
                decoration: AppTheme.formField(
                  preset == 'other'
                      ? 'Mô tả chi tiết'
                      : 'Ghi chú thêm (tuỳ chọn)',
                ),
                validator: (value) =>
                    preset == 'other' && (value?.trim().length ?? 0) < 8
                    ? 'Nhập lý do chi tiết (ít nhất 8 ký tự).'
                    : null,
              ),
              Text(
                preset == 'privacy'
                    ? 'Ảnh được tạm ẩn trong lúc chờ. Photographer duyệt thì ảnh bị gỡ khỏi thư viện công khai; từ chối thì ảnh hiển thị lại. BTC cũng nhận được khiếu nại này.'
                    : 'Photographer sẽ kiểm tra BIB và xử lý khiếu nại. BTC cũng nhận được khiếu nại này.',
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        FilledButton(
          onPressed: busy ? null : send,
          child: Text(
            busy
                ? 'Đang gửi…'
                : preset == 'privacy'
                ? 'Gửi yêu cầu gỡ ảnh'
                : 'Gửi khiếu nại',
          ),
        ),
      ],
    ),
  );
}
