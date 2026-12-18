#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Contiguous packed Little-Endian `float32` CTC log-probabilities output from Tilawa (`[frames, 38]`).
@interface BayaanOrtTilawaResult : NSObject
@property (nonatomic, readonly) NSData *logProbsData;
@property (nonatomic, readonly) NSInteger frames;
- (instancetype)initWithLogProbsData:(NSData *)logProbsData frames:(NSInteger)frames;
@end

/// Contiguous packed Little-Endian `float32` CTC log-probabilities output from `quran-asr-small` (`[frames, 31]`).
@interface BayaanOrtJudgeResult : NSObject
@property (nonatomic, readonly) NSData *logProbsData;
@property (nonatomic, readonly) NSInteger frames;
- (instancetype)initWithLogProbsData:(NSData *)logProbsData frames:(NSInteger)frames;
@end

/// Native ONNX Runtime C API session manager with strict dual-mutex isolation
/// (`_tilawaMutex` vs `_judgeMutex`), direct packed Little-Endian `NSData` transfer,
/// 5-minute idle unload timer, and automatic `UIApplicationDidReceiveMemoryWarningNotification`
/// session eviction (`ADR-005`, `FFI_SPEC.md` §1.2).
///
/// - **Tilawa (`tilawa-v2-full-c16-l128-int8-1.onnx`):** CoreML EP (`COREML_FLAG_ENABLE_ON_SUBGRAPH`)
///   with automatic 2-thread CPU EP fallback.
/// - **Judge (`quran-asr-small.int8.onnx`):** Pinned strictly to CPU EP (`useCoreML = NO`),
///   `SetIntraOpNumThreads(1)`, `SetInterOpNumThreads(1)`, `DisableCpuMemArena`, `DisableMemPattern`
///   matching `develop-ref/services/recitation/secondLook/model.ts:23-29`.
@interface BayaanOrtSessionManager : NSObject

@property (class, nonatomic, readonly) BOOL isAvailable;
@property (nonatomic, readonly) BOOL isTilawaLoaded;
@property (nonatomic, readonly) BOOL isJudgeLoaded;

/// Idle duration in seconds before loaded ORT sessions are automatically unloaded (default `300.0` = 5 min).
@property (nonatomic) NSTimeInterval idleUnloadSeconds;

/// Schedules (or cancels if `seconds <= 0`) a one-shot idle unload timer on `_lifecycleQueue`
/// (e.g. `60.0` seconds on leaving Mushaf per `LEAVE_MUSHAF_UNLOAD_MS`, or `300.0` default).
- (void)scheduleIdleUnloadAfterSeconds:(NSTimeInterval)seconds;

- (BOOL)loadTilawaAtPath:(NSString *)modelPath
          intraOpThreads:(int)threads
               useCoreML:(BOOL)useCoreML;

- (void)resetTilawaStates;

/// Direct zero-copy packed LE `float32` (`[windowCount, 45, 80]`) Tilawa streaming inference.
- (nullable BayaanOrtTilawaResult *)runTilawaWindowsData:(NSData *)fbankWindowsData
                                             windowCount:(NSInteger)windowCount;

/// Loads `quran-asr-small.int8.onnx` strictly on CPU EP (1 intra/inter thread, no CPU arena, no mem pattern).
- (BOOL)loadJudgeAtPath:(NSString *)modelPath;

/// Direct zero-copy packed LE `float32` (`[frames, 80]`) second-look judge inference.
- (nullable BayaanOrtJudgeResult *)runJudgeFeaturesData:(NSData *)fbankFeaturesData
                                                 frames:(NSInteger)frames;

- (void)unloadTilawa;
- (void)unloadJudge;
- (void)handleMemoryWarning;
- (void)close;

@end

/// Generic multi-tensor value passed to/from ONNX Runtime for Tilawa v5 (`tilawa-embedded.js`).
@interface BayaanOrtTensor : NSObject
@property (nonatomic, readonly) NSString *name;
/// `"float32"`, `"int64"`, `"int32"`, or `"uint8"`.
@property (nonatomic, readonly) NSString *elementType;
@property (nonatomic, readonly) NSArray<NSNumber *> *dims;
/// Packed Little-Endian tensor bytes.
@property (nonatomic, readonly) NSData *data;
- (instancetype)initWithName:(NSString *)name
                 elementType:(NSString *)elementType
                        dims:(NSArray<NSNumber *> *)dims
                        data:(NSData *)data;
@end

/// Generic multi-input / multi-output CPU ONNX Runtime session reusing Bayaan's single
/// `onnxruntime.xcframework` for both Tilawa v3 streaming models (10 heads) and the V5 word verifier.
@interface BayaanOrtRawSession : NSObject
+ (nullable instancetype)sessionWithModelPath:(NSString *)modelPath
                               intraOpThreads:(int)threads
                                        error:(NSError * _Nullable * _Nullable)error;
- (nullable NSArray<BayaanOrtTensor *> *)runWithFeeds:(NSArray<BayaanOrtTensor *> *)feeds
                                                error:(NSError * _Nullable * _Nullable)error;
- (void)close;
@end

NS_ASSUME_NONNULL_END
