import 'dart:typed_data';

import '../domain/task_item.dart';

/// Photo sélectionnée avant validation et stockage local en attente.
class PickedTaskPhoto {
  const PickedTaskPhoto({required this.fileName, required this.mimeType, required this.bytes});

  final String fileName;
  final String mimeType;
  final Uint8List bytes;
}

/// Point d'extension pour joindre une photo à un brouillon de compte rendu.
///
/// En tranche 1 locale, seul [FictitiousTaskPhotoPicker] est branché (données fictives,
/// sans caméra ni fichier réel). Un futur adaptateur caméra/galerie implémentera cette interface.
abstract interface class TaskPhotoPicker {
  Future<PickedTaskPhoto?> pickPhoto({required TaskItem task, required int nextIndex});
}

/// Image PNG 1×1 vert forêt valide (68 octets), décodable par Flutter (`Image.memory`) sur
/// mobile, bureau et web, sans dépendance fichier ni ressource externe.
final Uint8List fictitiousPngBytes = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // signature PNG
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR (13 octets)
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, // 1x1
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, // RGB 8-bit + CRC
  0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, 0x54, // IDAT (12 octets)
  0x78, 0x9C, 0x63, 0xD0, 0xAB, 0x35, 0x02, 0x00, 0x01, 0xBA, 0x00, 0xDE,
  0xC4, 0x8A, 0xBF, 0x88, // CRC IDAT
  0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, // IEND
  0xAE, 0x42, 0x60, 0x82, // CRC IEND
]);

/// Génère une photo fictive hors ligne (PNG valide en mémoire) pour les essais locaux.
class FictitiousTaskPhotoPicker implements TaskPhotoPicker {
  const FictitiousTaskPhotoPicker();

  @override
  Future<PickedTaskPhoto?> pickPhoto({required TaskItem task, required int nextIndex}) async => PickedTaskPhoto(
    fileName: 'photo-fictive-$nextIndex.png',
    mimeType: 'image/png',
    bytes: Uint8List.fromList(fictitiousPngBytes),
  );
}
