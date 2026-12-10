import { errors } from '../../shared/errors.js';
import { TASK_REPORT_MAX_PHOTO_BYTES, type TaskReportPhoto } from './report-model.js';

export const ATTACHMENT_URL_TTL_SECONDS = 300;

export type AllowedPhotoMimeType = TaskReportPhoto['mimeType'];

export interface SignedHttpTransfer {
  readonly method: 'PUT' | 'GET';
  readonly url: string;
  readonly headers: Readonly<Record<string, string>>;
  readonly expiresAt: string;
}

export interface StoredAttachmentInspection {
  readonly exists: true;
  readonly sizeBytes: number;
  readonly contentType: string | null;
  /** Premiers octets (au moins 16) de l'objet pour vérifier la signature binaire réelle. */
  readonly headerBytes: Uint8Array;
}

export interface CreateUploadGrantInput {
  readonly storageKey: string;
  readonly contentType: AllowedPhotoMimeType;
  readonly sizeBytes: number;
  readonly now: Date;
  readonly expiresInSeconds: number;
}

export interface CreateDownloadGrantInput {
  readonly storageKey: string;
  readonly fileName: string;
  readonly contentType: AllowedPhotoMimeType;
  readonly now: Date;
  readonly expiresInSeconds: number;
}

/**
 * Port minimal de stockage privé des pièces jointes photo, compatible avec S3 privé
 * (URL présignées PUT/GET + inspection Head/Range) et avec un stockage local isolé.
 */
export interface AttachmentStorage {
  createUploadGrant(input: CreateUploadGrantInput): Promise<SignedHttpTransfer>;
  createDownloadGrant(input: CreateDownloadGrantInput): Promise<SignedHttpTransfer>;
  inspectObject(storageKey: string): Promise<StoredAttachmentInspection | null>;
}

const PNG_MAGIC = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a] as const;

/** Identifie le type d'image réel à partir de la signature binaire (magic bytes), jamais du nom de fichier. */
export function detectImageMimeType(bytes: Uint8Array): AllowedPhotoMimeType | null {
  if (bytes.length >= PNG_MAGIC.length && PNG_MAGIC.every((expected, index) => bytes[index] === expected)) {
    return 'image/png';
  }
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return 'image/jpeg';
  }
  return null;
}

/**
 * Vérifie que l'objet réellement présent dans le stockage privé correspond exactement aux
 * métadonnées déclarées dans le compte rendu (existence, taille, Content-Type et signature binaire).
 */
export function assertStoredAttachmentMatchesMetadata(
  photo: TaskReportPhoto,
  inspection: StoredAttachmentInspection | null,
): void {
  if (!inspection) {
    throw errors.businessRule('Le fichier photo n’a pas encore été transféré dans le stockage privé.');
  }
  if (
    inspection.sizeBytes < 1 ||
    inspection.sizeBytes > TASK_REPORT_MAX_PHOTO_BYTES ||
    inspection.sizeBytes !== photo.sizeBytes
  ) {
    throw errors.businessRule(
      'La taille réelle du fichier transféré ne correspond pas aux métadonnées déclarées.',
    );
  }
  const normalizedContentType = inspection.contentType?.split(';')[0]?.trim().toLowerCase() ?? null;
  if (normalizedContentType !== null && normalizedContentType !== photo.mimeType) {
    throw errors.businessRule(
      'Le type MIME enregistré pour le fichier ne correspond pas aux métadonnées déclarées.',
    );
  }
  const detectedMime = detectImageMimeType(inspection.headerBytes);
  if (detectedMime !== photo.mimeType) {
    throw errors.businessRule(
      'Le contenu binaire réel du fichier ne correspond pas au format JPEG ou PNG déclaré.',
    );
  }
}

const UNAVAILABLE_MESSAGE = 'Stockage privé S3 des pièces jointes pas encore raccordé à cet environnement.';

function unavailable(): never {
  throw errors.notImplemented(UNAVAILABLE_MESSAGE);
}

export const unavailableAttachmentStorage: AttachmentStorage = {
  createUploadGrant: async () => unavailable(),
  createDownloadGrant: async () => unavailable(),
  inspectObject: async () => unavailable(),
};
