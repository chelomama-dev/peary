part of 'demo_store.dart';

/// The attachments half of the demo store, with the rules of `docs/api.md`.
///
/// The seeded files are made up: a one-page PDF and a drawn picture.
mixin _DemoAttachments {
  DateTime get _now;
  String _nextId(String prefix);
  TaskItem getTask(String groupId, String taskId);
  Map<String, List<TaskItem>> get _tasksByGroup;

  /// Oldest first, by task ID.
  final Map<String, List<({Attachment attachment, Uint8List? bytes})>>
      _attachmentsByTask = {};

  static const String _dentistTaskId = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';
  static const String _pdfAttachmentId = '8c9d0e1f-2a3b-4c5d-8e6f-7a8b9c0d1e2f';
  static const String _photoAttachmentId =
      '9d0e1f2a-3b4c-4d5e-9f70-8a9b0c1d2e3f';

  @visibleForTesting
  int get debugAttachmentCount =>
      _attachmentsByTask.values.fold(0, (sum, list) => sum + list.length);

  void _seedAttachments() {
    const roberto = TaskUserRef(
      userId: DemoStore.currentUserId,
      name: DemoStore.currentUserName,
    );
    // Their bytes are made when somebody asks for them.
    _attachmentsByTask[_dentistTaskId] = [
      (
        attachment: Attachment(
          attachmentId: _pdfAttachmentId,
          fileName: 'volante-dentista.pdf',
          contentType: 'application/pdf',
          sizeBytes: 245760,
          uploadedBy: roberto,
          uploadedAt: DateTime.utc(2026, 12, 1, 18, 10),
        ),
        bytes: null,
      ),
      (
        attachment: Attachment(
          attachmentId: _photoAttachmentId,
          fileName: 'foto-justificante.jpg',
          contentType: 'image/jpeg',
          sizeBytes: 184320,
          uploadedBy: roberto,
          uploadedAt: DateTime.utc(2026, 12, 1, 18, 12),
        ),
        bytes: null,
      ),
    ];
    _syncAttachmentCount(_dentistTaskId);
  }

  List<Attachment> listAttachments(String groupId, String taskId) {
    getTask(groupId, taskId);
    return [
      for (final entry in _attachmentsByTask[taskId] ?? const [])
        entry.attachment,
    ];
  }

  Attachment addAttachment(
    String groupId,
    String taskId,
    String fileName,
    Uint8List bytes,
  ) {
    getTask(groupId, taskId);
    if (bytes.length > kAttachmentMaxBytes) {
      throw const ApiException(
        statusCode: 413,
        message: 'El archivo supera los 10 MB.',
      );
    }
    final type = _detectType(bytes);
    if (type == null) {
      throw const ApiException(
        statusCode: 400,
        message: 'El archivo no es válido.',
        validationErrors: {
          'file': ['El archivo no es válido.'],
        },
      );
    }
    final entries = _attachmentsByTask.putIfAbsent(taskId, () => []);
    if (entries.length >= kAttachmentMaxPerTask) {
      const detail = 'La tarea ya tiene 10 adjuntos.';
      throw const ApiException(
        statusCode: 409,
        detail: detail,
        message: detail,
      );
    }
    final attachment = Attachment(
      attachmentId: _nextId('00004000'),
      fileName: _cleanFileName(fileName, type),
      contentType: type,
      sizeBytes: bytes.length,
      uploadedBy: const TaskUserRef(
        userId: DemoStore.currentUserId,
        name: DemoStore.currentUserName,
      ),
      uploadedAt: _now.toUtc(),
    );
    entries.add((attachment: attachment, bytes: bytes));
    _syncAttachmentCount(taskId);
    return attachment;
  }

  Uint8List attachmentContent(
    String groupId,
    String taskId,
    String attachmentId,
  ) {
    final entry = _requireAttachment(groupId, taskId, attachmentId);
    return entry.bytes ??
        (entry.attachment.isImage ? _demoPhoto() : _demoPdf());
  }

  void deleteAttachment(String groupId, String taskId, String attachmentId) {
    final entry = _requireAttachment(groupId, taskId, attachmentId);
    _attachmentsByTask[taskId]!.remove(entry);
    _syncAttachmentCount(taskId);
  }

  void _removeAttachmentsOf(String taskId) => _attachmentsByTask.remove(taskId);

  @visibleForTesting
  List<Attachment> debugPeekAttachments(String taskId) => [
        for (final entry in _attachmentsByTask[taskId] ?? const [])
          entry.attachment,
      ];

  /// The current user deleted their account: their files stay, without them.
  void _anonymiseUploads() {
    for (final entries in _attachmentsByTask.values) {
      for (var i = 0; i < entries.length; i++) {
        final (:attachment, :bytes) = entries[i];
        if (attachment.uploadedBy?.userId != DemoStore.currentUserId) continue;
        entries[i] = (
          attachment: Attachment(
            attachmentId: attachment.attachmentId,
            fileName: attachment.fileName,
            contentType: attachment.contentType,
            sizeBytes: attachment.sizeBytes,
            uploadedBy: null,
            uploadedAt: attachment.uploadedAt,
          ),
          bytes: bytes,
        );
      }
    }
  }

  ({Attachment attachment, Uint8List? bytes}) _requireAttachment(
    String groupId,
    String taskId,
    String attachmentId,
  ) {
    getTask(groupId, taskId);
    for (final entry in _attachmentsByTask[taskId] ?? const []) {
      if (entry.attachment.attachmentId == attachmentId) return entry;
    }
    throw const ApiException(
      statusCode: 404,
      message: 'No se ha encontrado el adjunto.',
    );
  }

  void _syncAttachmentCount(String taskId) {
    final count = _attachmentsByTask[taskId]?.length ?? 0;
    for (final tasks in _tasksByGroup.values) {
      final index = tasks.indexWhere((t) => t.taskId == taskId);
      if (index == -1) continue;
      tasks[index] = TaskItem.fromJson({
        ..._plainJson(tasks[index]),
        'attachmentCount': count,
      });
    }
  }

  /// `toJson` keeps the nested objects as they are.
  Map<String, dynamic> _plainJson(TaskItem task) =>
      jsonDecode(jsonEncode(task)) as Map<String, dynamic>;

  /// The type by the file's content, as the API decides it.
  String? _detectType(Uint8List bytes) {
    bool startsWith(List<int> magic, [int at = 0]) {
      if (bytes.length < at + magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (bytes[at + i] != magic[i]) return false;
      }
      return true;
    }

    if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (startsWith(const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
    if (startsWith(ascii.encode('RIFF')) &&
        startsWith(ascii.encode('WEBP'), 8)) {
      return 'image/webp';
    }
    if (startsWith(ascii.encode('%PDF-'))) return 'application/pdf';
    return null;
  }

  String _cleanFileName(String raw, String type) {
    var name = raw
        .split(RegExp(r'[/\\]'))
        .last
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .trim();
    if (name.isEmpty) {
      final extension = switch (type) {
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
        _ => 'pdf',
      };
      return 'adjunto.$extension';
    }
    if (name.length > 200) {
      final dot = name.lastIndexOf('.');
      final extension =
          dot > 0 && name.length - dot <= 10 ? name.substring(dot) : '';
      name = name.substring(0, 200 - extension.length) + extension;
    }
    return name;
  }

  Uint8List _demoPhoto() {
    final picture = img.Image(width: 640, height: 480);
    for (final pixel in picture) {
      pixel.setRgb(
        120 + pixel.x * 100 ~/ picture.width,
        170 + pixel.y * 60 ~/ picture.height,
        110,
      );
    }
    img.fillCircle(
      picture,
      x: 320,
      y: 240,
      radius: 110,
      color: img.ColorRgb8(248, 250, 240),
    );
    return img.encodeJpg(picture, quality: 85);
  }

  Uint8List _demoPdf() {
    const text = 'BT /F1 24 Tf 72 760 Td (Documento de ejemplo de Peary) Tj ET';
    final objects = [
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
          '/Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
      '<< /Length ${text.length} >>\nstream\n$text\nendstream',
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    ];
    // Plain ASCII: a character is a byte, so lengths are offsets.
    final pdf = StringBuffer('%PDF-1.4\n');
    final offsets = <int>[];
    for (var i = 0; i < objects.length; i++) {
      offsets.add(pdf.length);
      pdf.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
    }
    final xref = pdf.length;
    pdf.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
    for (final offset in offsets) {
      pdf.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }
    pdf.write(
      'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
      'startxref\n$xref\n%%EOF\n',
    );
    return ascii.encode(pdf.toString());
  }
}
