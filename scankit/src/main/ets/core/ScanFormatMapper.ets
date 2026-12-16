import { scanCore } from '@kit.ScanKit';
import { ScanFormat } from '../api/types';

export function toSystemScanTypes(formats: ScanFormat[]): scanCore.ScanType[] {
  const types: scanCore.ScanType[] = [];
  for (const format of formats) {
    const scanType = toSystemScanType(format);
    if (!types.includes(scanType)) {
      types.push(scanType);
    }
  }
  return types.length > 0 ? types : [scanCore.ScanType.ALL];
}

export function scanFormatLabel(format: ScanFormat): string {
  switch (format) {
    case ScanFormat.QR_CODE:
      return '二维码';
    case ScanFormat.CODE_128:
      return 'Code 128';
    case ScanFormat.CODE_39:
      return 'Code 39';
    case ScanFormat.CODE_93:
      return 'Code 93';
    case ScanFormat.CODABAR:
      return 'Codabar';
    case ScanFormat.EAN_8:
      return 'EAN-8';
    case ScanFormat.EAN_13:
      return 'EAN-13';
    case ScanFormat.UPC_A:
      return 'UPC-A';
    case ScanFormat.UPC_E:
      return 'UPC-E';
    case ScanFormat.ITF_14:
      return 'ITF-14';
    case ScanFormat.DATA_MATRIX:
      return 'Data Matrix';
    case ScanFormat.PDF_417:
      return 'PDF417';
    case ScanFormat.AZTEC:
      return 'Aztec';
    case ScanFormat.MULTIFUNCTIONAL:
      return '多功能码';
    default:
      return '条码';
  }
}

export function fromSystemScanType(scanType: scanCore.ScanType): ScanFormat {
  switch (scanType) {
    case scanCore.ScanType.QR_CODE:
      return ScanFormat.QR_CODE;
    case scanCore.ScanType.AZTEC_CODE:
      return ScanFormat.AZTEC;
    case scanCore.ScanType.CODABAR_CODE:
      return ScanFormat.CODABAR;
    case scanCore.ScanType.CODE39_CODE:
      return ScanFormat.CODE_39;
    case scanCore.ScanType.CODE93_CODE:
      return ScanFormat.CODE_93;
    case scanCore.ScanType.CODE128_CODE:
      return ScanFormat.CODE_128;
    case scanCore.ScanType.DATAMATRIX_CODE:
      return ScanFormat.DATA_MATRIX;
    case scanCore.ScanType.EAN8_CODE:
      return ScanFormat.EAN_8;
    case scanCore.ScanType.EAN13_CODE:
      return ScanFormat.EAN_13;
    case scanCore.ScanType.ITF14_CODE:
      return ScanFormat.ITF_14;
    case scanCore.ScanType.PDF417_CODE:
      return ScanFormat.PDF_417;
    case scanCore.ScanType.UPC_A_CODE:
      return ScanFormat.UPC_A;
    case scanCore.ScanType.UPC_E_CODE:
      return ScanFormat.UPC_E;
    case scanCore.ScanType.MULTIFUNCTIONAL_CODE:
      return ScanFormat.MULTIFUNCTIONAL;
    case scanCore.ScanType.ONE_D_CODE:
      return ScanFormat.ONE_D;
    case scanCore.ScanType.TWO_D_CODE:
      return ScanFormat.TWO_D;
    default:
      return ScanFormat.UNKNOWN;
  }
}

function toSystemScanType(format: ScanFormat): scanCore.ScanType {
  switch (format) {
    case ScanFormat.QR_CODE:
      return scanCore.ScanType.QR_CODE;
    case ScanFormat.AZTEC:
      return scanCore.ScanType.AZTEC_CODE;
    case ScanFormat.CODABAR:
      return scanCore.ScanType.CODABAR_CODE;
    case ScanFormat.CODE_39:
      return scanCore.ScanType.CODE39_CODE;
    case ScanFormat.CODE_93:
      return scanCore.ScanType.CODE93_CODE;
    case ScanFormat.CODE_128:
      return scanCore.ScanType.CODE128_CODE;
    case ScanFormat.DATA_MATRIX:
      return scanCore.ScanType.DATAMATRIX_CODE;
    case ScanFormat.EAN_8:
      return scanCore.ScanType.EAN8_CODE;
    case ScanFormat.EAN_13:
      return scanCore.ScanType.EAN13_CODE;
    case ScanFormat.ITF_14:
      return scanCore.ScanType.ITF14_CODE;
    case ScanFormat.PDF_417:
      return scanCore.ScanType.PDF417_CODE;
    case ScanFormat.UPC_A:
      return scanCore.ScanType.UPC_A_CODE;
    case ScanFormat.UPC_E:
      return scanCore.ScanType.UPC_E_CODE;
    case ScanFormat.MULTIFUNCTIONAL:
      return scanCore.ScanType.MULTIFUNCTIONAL_CODE;
    case ScanFormat.ONE_D:
      return scanCore.ScanType.ONE_D_CODE;
    case ScanFormat.TWO_D:
      return scanCore.ScanType.TWO_D_CODE;
    default:
      return scanCore.ScanType.ALL;
  }
}
