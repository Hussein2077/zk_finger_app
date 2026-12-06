// ignore_for_file: camel_case_types, library_private_types_in_public_api
import 'dart:ffi';

// ---- C signatures ----
typedef _IntVoidC = Int32 Function();
typedef _IntVoidD = int Function();

typedef _OpenDeviceC = Pointer<Void> Function(Int32 index);
typedef _OpenDeviceD = Pointer<Void> Function(int index);

typedef _HandleIntC = Int32 Function(Pointer<Void> handle);
typedef _HandleIntD = int Function(Pointer<Void> handle);

typedef _HandleVoidC = Pointer<Void> Function();
typedef _HandleVoidD = Pointer<Void> Function();

typedef _GetParamC =
    Int32 Function(
      Pointer<Void> h,
      Int32 code,
      Pointer<Uint8> value,
      Pointer<Uint32> size,
    );
typedef _GetParamD =
    int Function(
      Pointer<Void> h,
      int code,
      Pointer<Uint8> value,
      Pointer<Uint32> size,
    );

typedef _AcquireC =
    Int32 Function(
      Pointer<Void> h,
      Pointer<Uint8> image,
      Uint32 imageSize,
      Pointer<Uint8> tmpl,
      Pointer<Uint32> tmplSize,
    );
typedef _AcquireD =
    int Function(
      Pointer<Void> h,
      Pointer<Uint8> image,
      int imageSize,
      Pointer<Uint8> tmpl,
      Pointer<Uint32> tmplSize,
    );

typedef _DbMergeC =
    Int32 Function(
      Pointer<Void> db,
      Pointer<Uint8> t1,
      Pointer<Uint8> t2,
      Pointer<Uint8> t3,
      Pointer<Uint8> out,
      Pointer<Uint32> outSize,
    );
typedef _DbMergeD =
    int Function(
      Pointer<Void> db,
      Pointer<Uint8> t1,
      Pointer<Uint8> t2,
      Pointer<Uint8> t3,
      Pointer<Uint8> out,
      Pointer<Uint32> outSize,
    );

typedef _DbMatchC =
    Int32 Function(
      Pointer<Void> db,
      Pointer<Uint8> t1,
      Uint32 len1,
      Pointer<Uint8> t2,
      Uint32 len2,
    );
typedef _DbMatchD =
    int Function(
      Pointer<Void> db,
      Pointer<Uint8> t1,
      int len1,
      Pointer<Uint8> t2,
      int len2,
    );

class ZkfpBindings {
  ZkfpBindings._(DynamicLibrary lib)
    : init = lib.lookupFunction<_IntVoidC, _IntVoidD>('ZKFPM_Init'),
      terminate = lib.lookupFunction<_IntVoidC, _IntVoidD>('ZKFPM_Terminate'),
      getDeviceCount = lib.lookupFunction<_IntVoidC, _IntVoidD>(
        'ZKFPM_GetDeviceCount',
      ),
      openDevice = lib.lookupFunction<_OpenDeviceC, _OpenDeviceD>(
        'ZKFPM_OpenDevice',
      ),
      closeDevice = lib.lookupFunction<_HandleIntC, _HandleIntD>(
        'ZKFPM_CloseDevice',
      ),
      getParameters = lib.lookupFunction<_GetParamC, _GetParamD>(
        'ZKFPM_GetParameters',
      ),
      acquireFingerprint = lib.lookupFunction<_AcquireC, _AcquireD>(
        'ZKFPM_AcquireFingerprint',
      ),
      dbInit = lib.lookupFunction<_HandleVoidC, _HandleVoidD>('ZKFPM_DBInit'),
      dbFree = lib.lookupFunction<_HandleIntC, _HandleIntD>('ZKFPM_DBFree'),
      dbMerge = lib.lookupFunction<_DbMergeC, _DbMergeD>('ZKFPM_DBMerge'),
      dbMatch = lib.lookupFunction<_DbMatchC, _DbMatchD>('ZKFPM_DBMatch');

  factory ZkfpBindings.load() =>
      ZkfpBindings._(DynamicLibrary.open('libzkfp.dll'));

  final _IntVoidD init;
  final _IntVoidD terminate;
  final _IntVoidD getDeviceCount;
  final _OpenDeviceD openDevice;
  final _HandleIntD closeDevice;
  final _GetParamD getParameters;
  final _AcquireD acquireFingerprint;
  final _HandleVoidD dbInit;
  final _HandleIntD dbFree;
  final _DbMergeD dbMerge;
  final _DbMatchD dbMatch;
}

/// ZKFinger SDK error codes (libzkfperrdef.h)
const zkfpErrors = <int, String>{
  0: 'OK',
  1: 'Already initialized',
  -1: 'Failed to load algorithm library',
  -2: 'Failed to initialize capture library',
  -3: 'No device connected',
  -4: 'Not supported',
  -5: 'Invalid parameter',
  -6: 'Failed to open device',
  -7: 'Invalid handle',
  -8: 'Capture failed',
  -9: 'Failed to extract template',
  -10: 'Aborted',
  -11: 'Not enough memory',
  -12: 'Device busy',
  -13: 'Failed to add template',
  -14: 'Failed to delete template',
  -17: 'Operation failed',
  -18: 'Cancelled',
  -20: 'Verification failed',
  -22: 'Merge failed',
  -23: 'Device not opened',
  -24: 'Not initialized',
  -25: 'Device already opened',
};

String zkfpErrorText(int code) => zkfpErrors[code] ?? 'Unknown error ($code)';
