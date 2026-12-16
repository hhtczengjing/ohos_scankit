import { BusinessError } from '@kit.BasicServicesKit';

export enum ScanErrorCode {
  CANCELED = 'CANCELED',
  INVALID_CONTEXT = 'INVALID_CONTEXT',
  INVALID_ARGUMENT = 'INVALID_ARGUMENT',
  PERMISSION_DENIED = 'PERMISSION_DENIED',
  CAMERA_UNAVAILABLE = 'CAMERA_UNAVAILABLE',
  ALREADY_OPEN = 'ALREADY_OPEN',
  GALLERY_UNAVAILABLE = 'GALLERY_UNAVAILABLE',
  INTERNAL = 'INTERNAL',
}

export class ScanKitError extends Error {
  code: ScanErrorCode;

  constructor(code: ScanErrorCode, message: string) {
    super(message);
    this.name = 'ScanKitError';
    this.code = code;
  }
}

export function toScanKitError(error: Object, fallbackCode: ScanErrorCode,
                               fallbackMessage: string): ScanKitError {
  if (error instanceof ScanKitError) {
    return error;
  }
  const businessError = error as BusinessError;
  const message = typeof businessError.message === 'string' && businessError.message.length > 0
    ? businessError.message
    : fallbackMessage;
  return new ScanKitError(fallbackCode, message);
}
