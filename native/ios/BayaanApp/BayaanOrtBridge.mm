#import "BayaanOrtBridge.h"

#include <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <unordered_set>
#include <vector>
#import <os/log.h>

#if __has_include(<onnxruntime/onnxruntime_c_api.h>)
#define BAYAAN_HAS_ORT 1
#include <onnxruntime/onnxruntime_c_api.h>
#if __has_include(<onnxruntime/coreml_provider_factory.h>)
#include <onnxruntime/coreml_provider_factory.h>
#define BAYAAN_HAS_COREML_EP 1
#else
#define BAYAAN_HAS_COREML_EP 0
#endif
#else
#define BAYAAN_HAS_ORT 0
#define BAYAAN_HAS_COREML_EP 0
#endif

static const NSTimeInterval kDefaultIdleUnloadSeconds = 300.0; // 5 minutes (`IDLE_UNLOAD_MS`)

@implementation BayaanOrtTilawaResult
- (instancetype)initWithLogProbsData:(NSData *)logProbsData frames:(NSInteger)frames {
    self = [super init];
    if (self) {
        _logProbsData = logProbsData;
        _frames = frames;
    }
    return self;
}
@end

@implementation BayaanOrtJudgeResult
- (instancetype)initWithLogProbsData:(NSData *)logProbsData frames:(NSInteger)frames {
    self = [super init];
    if (self) {
        _logProbsData = logProbsData;
        _frames = frames;
    }
    return self;
}
@end

@implementation BayaanOrtTensor
- (instancetype)initWithName:(NSString *)name
                 elementType:(NSString *)elementType
                        dims:(NSArray<NSNumber *> *)dims
                        data:(NSData *)data {
    self = [super init];
    if (self) {
        _name = [name copy];
        _elementType = [elementType copy];
        _dims = [dims copy];
        _data = [data copy];
    }
    return self;
}
@end

#if BAYAAN_HAS_ORT

namespace {

constexpr int64_t kTilawaWindowFrames = 45;
constexpr int64_t kFbankMels = 80;
constexpr size_t kTilawaWindowFloats = static_cast<size_t>(kTilawaWindowFrames * kFbankMels);
constexpr size_t kTilawaVocabSize = 38;
constexpr size_t kJudgeVocabSize = 31;

struct TilawaStateSpec {
    std::string name;
    std::string outputName;
    std::vector<int64_t> shape;
    bool isInt64 = false;
    size_t byteLen = 0;
};

const OrtApi *sharedApi() {
    static const OrtApi *api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
    return api;
}

os_log_t sharedOrtLog() {
    static os_log_t log = os_log_create("com.bayaan.ort", "inference");
    return log;
}

void logAndReleaseStatus(const OrtApi *api, const char *context, OrtStatus *st) {
    if (!st) return;
    const char *msg = api ? api->GetErrorMessage(st) : "unknown ORT error";
    const char *safeMsg = msg ? msg : "unknown ORT error";
    os_log_error(sharedOrtLog(), "%{public}s failed: %{public}s", context, safeMsg);
    NSLog(@"[BayaanORT] %s failed: %s", context, safeMsg);
    if (api) {
        api->ReleaseStatus(st);
    }
}

OrtEnv *sharedEnv() {
    static OrtEnv *env = nullptr;
    static std::once_flag once;
    std::call_once(once, [] {
        const OrtApi *api = sharedApi();
        if (!api) return;
        OrtStatus *st = api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "bayaan", &env);
        if (st) {
            logAndReleaseStatus(api, "CreateEnv", st);
            env = nullptr;
        }
    });
    return env;
}

bool checkStatus(const OrtApi *api, OrtStatus *st, const char *context = "OrtApi") {
    if (!st) return true;
    logAndReleaseStatus(api, context, st);
    return false;
}

/// Creates a Tilawa streaming session (`c16-l128`): runs on CPU EP (`intraOpThreads = 1..2`,
/// `interOpThreads = 1`, `ORT_ENABLE_ALL`) by default when `useCoreML == false` to avoid the
/// 565-subgraph CoreML EP fragmentation hang on dynamic-int8 Zipformer, while still supporting
/// explicit CoreML EP opt-in with automatic CPU EP fallback.
OrtSession *createTilawaSession(
    const OrtApi *api,
    OrtEnv *env,
    const char *modelPath,
    int threads,
    bool useCoreML
) {
    if (!api || !env || !modelPath) return nullptr;
    OrtSessionOptions *opts = nullptr;
    if (!checkStatus(api, api->CreateSessionOptions(&opts), "Tilawa.CreateSessionOptions") || !opts) {
        return nullptr;
    }
    const int clampedThreads = std::max(1, std::min(threads, 2));
    checkStatus(api, api->SetIntraOpNumThreads(opts, clampedThreads), "Tilawa.SetIntraOpNumThreads");
    checkStatus(api, api->SetInterOpNumThreads(opts, 1), "Tilawa.SetInterOpNumThreads");
    checkStatus(api, api->SetSessionGraphOptimizationLevel(opts, ORT_ENABLE_ALL), "Tilawa.SetSessionGraphOptimizationLevel");
    checkStatus(api, api->DisableCpuMemArena(opts), "Tilawa.DisableCpuMemArena");
    checkStatus(api, api->DisableMemPattern(opts), "Tilawa.DisableMemPattern");

#if BAYAAN_HAS_COREML_EP
    if (useCoreML) {
        OrtStatus *coremlSt = OrtSessionOptionsAppendExecutionProvider_CoreML(
            opts,
            COREML_FLAG_ENABLE_ON_SUBGRAPH
        );
        if (coremlSt) {
            logAndReleaseStatus(api, "Tilawa.AppendCoreMLEP", coremlSt);
        }
    }
#endif

    OrtSession *session = nullptr;
    OrtStatus *createSt = api->CreateSession(env, modelPath, opts, &session);
    api->ReleaseSessionOptions(opts);
    if (createSt) {
        logAndReleaseStatus(api, useCoreML ? "Tilawa.CreateSession(CoreML)" : "Tilawa.CreateSession(CPU)", createSt);
        if (useCoreML) {
            NSLog(@"[BayaanORT] Retrying Tilawa session on CPU EP after CoreML failure.");
            return createTilawaSession(api, env, modelPath, clampedThreads, false);
        }
        return nullptr;
    }
    return session;
}

/// Creates a `quran-asr-small.int8.onnx` second-look judge session pinned strictly to:
/// - CPU Execution Provider ONLY (no CoreML EP)
/// - `SetIntraOpNumThreads(1)`
/// - `SetInterOpNumThreads(1)`
/// - `DisableCpuMemArena()`
/// - `DisableMemPattern()`
/// Exact parity with `develop-ref/services/recitation/secondLook/model.ts:23-29`.
OrtSession *createJudgeCpuSession(
    const OrtApi *api,
    OrtEnv *env,
    const char *modelPath
) {
    if (!api || !env || !modelPath) return nullptr;
    OrtSessionOptions *opts = nullptr;
    if (!checkStatus(api, api->CreateSessionOptions(&opts), "Judge.CreateSessionOptions") || !opts) {
        return nullptr;
    }
    checkStatus(api, api->SetIntraOpNumThreads(opts, 1), "Judge.SetIntraOpNumThreads");
    checkStatus(api, api->SetInterOpNumThreads(opts, 1), "Judge.SetInterOpNumThreads");
    checkStatus(api, api->SetSessionGraphOptimizationLevel(opts, ORT_ENABLE_ALL), "Judge.SetSessionGraphOptimizationLevel");
    checkStatus(api, api->DisableCpuMemArena(opts), "Judge.DisableCpuMemArena");
    checkStatus(api, api->DisableMemPattern(opts), "Judge.DisableMemPattern");

    OrtSession *session = nullptr;
    OrtStatus *createSt = api->CreateSession(env, modelPath, opts, &session);
    api->ReleaseSessionOptions(opts);
    if (createSt) {
        logAndReleaseStatus(api, "Judge.CreateSession(CPU)", createSt);
        return nullptr;
    }
    return session;
}

} // namespace

@implementation BayaanOrtSessionManager {
    // Strictly isolated mutexes (`ADR-005` / `FFI_SPEC.md` §1.2):
    // Loading or executing the 36 MB judge model MUST NEVER block streaming Tilawa inference.
    std::mutex _tilawaMutex;
    std::mutex _judgeMutex;
    // Protects `_idleTimer` independently so `-dealloc` never blocks synchronously on `_lifecycleQueue`
    // (eliminating re-entrant serial-queue deadlocks if a `_lifecycleQueue` block releases the last ref).
    std::mutex _timerMutex;

    OrtSession *_tilawaSession;
    OrtMemoryInfo *_tilawaMemoryInfo;
    std::vector<TilawaStateSpec> _stateSpecs;
    NSMutableArray<NSMutableData *> *_stateBuffers;

    OrtSession *_judgeSession;
    OrtMemoryInfo *_judgeMemoryInfo;

    dispatch_queue_t _lifecycleQueue;
    dispatch_source_t _idleTimer;
    uint64_t _timerGeneration;
    std::atomic<double> _idleUnloadSeconds;
    id<NSObject> _memoryWarningObserver;
}

+ (BOOL)isAvailable {
    return sharedApi() != nullptr && sharedEnv() != nullptr;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _tilawaSession = nullptr;
        _tilawaMemoryInfo = nullptr;
        _judgeSession = nullptr;
        _judgeMemoryInfo = nullptr;
        _stateBuffers = [[NSMutableArray alloc] init];
        _lifecycleQueue = dispatch_queue_create("com.bayaan.ort.lifecycle", DISPATCH_QUEUE_SERIAL);
        _idleTimer = nil;
        _timerGeneration = 0;
        _idleUnloadSeconds.store(kDefaultIdleUnloadSeconds, std::memory_order_relaxed);
        _memoryWarningObserver = nil;

        const OrtApi *api = sharedApi();
        if (api) {
            OrtMemoryInfo *tilawaInfo = nullptr;
            if (checkStatus(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &tilawaInfo))) {
                _tilawaMemoryInfo = tilawaInfo;
            }
            OrtMemoryInfo *judgeInfo = nullptr;
            if (checkStatus(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &judgeInfo))) {
                _judgeMemoryInfo = judgeInfo;
            }
        }

#if TARGET_OS_IPHONE
        __weak typeof(self) weakSelf = self;
        _memoryWarningObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *note) {
                        __strong typeof(weakSelf) strongSelf = weakSelf;
                        if (strongSelf) {
                            [strongSelf handleMemoryWarning];
                        }
                    }];
#endif
    }
    return self;
}

- (void)dealloc {
    if (_memoryWarningObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_memoryWarningObserver];
        _memoryWarningObserver = nil;
    }
    [self cancelIdleTimer];
    [self unloadTilawa];
    [self unloadJudge];
    const OrtApi *api = sharedApi();
    if (api) {
        if (_tilawaMemoryInfo) {
            api->ReleaseMemoryInfo(_tilawaMemoryInfo);
            _tilawaMemoryInfo = nullptr;
        }
        if (_judgeMemoryInfo) {
            api->ReleaseMemoryInfo(_judgeMemoryInfo);
            _judgeMemoryInfo = nullptr;
        }
    }
}

- (NSTimeInterval)idleUnloadSeconds {
    return _idleUnloadSeconds.load(std::memory_order_relaxed);
}

- (void)setIdleUnloadSeconds:(NSTimeInterval)idleUnloadSeconds {
    const double clamped = std::max(0.0, idleUnloadSeconds);
    _idleUnloadSeconds.store(clamped, std::memory_order_relaxed);
}

- (void)cancelIdleTimer {
    dispatch_source_t oldTimer = nil;
    {
        std::lock_guard<std::mutex> lock(_timerMutex);
        ++_timerGeneration;
        oldTimer = _idleTimer;
        _idleTimer = nil;
    }
    if (oldTimer) {
        dispatch_source_cancel(oldTimer);
    }
}

- (BOOL)claimIdleTimerFireForGeneration:(uint64_t)generation {
    dispatch_source_t oldTimer = nil;
    BOOL matched = NO;
    {
        std::lock_guard<std::mutex> lock(_timerMutex);
        if (_timerGeneration == generation) {
            matched = YES;
            oldTimer = _idleTimer;
            _idleTimer = nil;
        }
    }
    if (oldTimer) {
        dispatch_source_cancel(oldTimer);
    }
    return matched;
}

- (void)scheduleIdleUnloadAfterSeconds:(NSTimeInterval)seconds {
    const double clamped = std::max(0.0, seconds);
    if (clamped <= 0.0 || !_lifecycleQueue) {
        [self cancelIdleTimer];
        return;
    }

    dispatch_source_t timer = dispatch_source_create(
        DISPATCH_SOURCE_TYPE_TIMER,
        0,
        0,
        _lifecycleQueue
    );
    if (!timer) return;

    const uint64_t delayNs = static_cast<uint64_t>(clamped * static_cast<double>(NSEC_PER_SEC));
    const uint64_t leewayNs = std::min<uint64_t>(delayNs / 10, NSEC_PER_SEC);
    dispatch_source_set_timer(
        timer,
        dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(delayNs)),
        DISPATCH_TIME_FOREVER,
        leewayNs
    );

    dispatch_source_t previousTimer = nil;
    {
        std::lock_guard<std::mutex> lock(_timerMutex);
        const uint64_t generation = ++_timerGeneration;
        __weak typeof(self) weakSelf = self;
        dispatch_source_set_event_handler(timer, ^{
            __strong typeof(weakSelf) inner = weakSelf;
            if (!inner) return;
            if (![inner claimIdleTimerFireForGeneration:generation]) return;
            [inner unloadTilawa];
            [inner unloadJudge];
        });
        previousTimer = _idleTimer;
        _idleTimer = timer;
        dispatch_resume(timer);
    }

    if (previousTimer) {
        dispatch_source_cancel(previousTimer);
    }
}

- (void)touchIdleTimer {
    const double seconds = _idleUnloadSeconds.load(std::memory_order_relaxed);
    [self scheduleIdleUnloadAfterSeconds:seconds];
}

- (BOOL)isTilawaLoaded {
    std::lock_guard<std::mutex> lock(_tilawaMutex);
    return _tilawaSession != nullptr;
}

- (BOOL)isJudgeLoaded {
    std::lock_guard<std::mutex> lock(_judgeMutex);
    return _judgeSession != nullptr;
}

- (void)closeTilawaLocked {
    const OrtApi *api = sharedApi();
    if (api && _tilawaSession) {
        api->ReleaseSession(_tilawaSession);
        _tilawaSession = nullptr;
    }
    _stateSpecs.clear();
    [_stateBuffers removeAllObjects];
}

- (void)resetTilawaStatesLocked {
    [_stateBuffers removeAllObjects];
    for (const auto &spec : _stateSpecs) {
        const size_t allocLen = std::max<size_t>(1, spec.byteLen);
        NSMutableData *buf = [NSMutableData dataWithLength:allocLen];
        if (buf.mutableBytes && allocLen > 0) {
            std::memset(buf.mutableBytes, 0, allocLen);
        }
        [_stateBuffers addObject:buf];
    }
}

- (BOOL)loadTilawaAtPath:(NSString *)modelPath
          intraOpThreads:(int)threads
               useCoreML:(BOOL)useCoreML {
    if (modelPath.length == 0) {
        NSLog(@"[BayaanORT] loadTilawaAtPath called with empty modelPath.");
        return NO;
    }
    std::lock_guard<std::mutex> lock(_tilawaMutex);
    const OrtApi *api = sharedApi();
    OrtEnv *env = sharedEnv();
    if (!api || !env || !_tilawaMemoryInfo) {
        NSLog(@"[BayaanORT] loadTilawaAtPath unavailable (api=%p env=%p memInfo=%p).", api, env, _tilawaMemoryInfo);
        return NO;
    }

    [self closeTilawaLocked];
    const int clampedThreads = std::max(1, std::min(threads, 2));
    OrtSession *session = createTilawaSession(api, env, modelPath.UTF8String, clampedThreads, useCoreML);
    if (!session) return NO;

    OrtAllocator *allocator = nullptr;
    if (!checkStatus(api, api->GetAllocatorWithDefaultOptions(&allocator), "Tilawa.GetAllocator") || !allocator) {
        api->ReleaseSession(session);
        return NO;
    }

    size_t outputCount = 0;
    if (!checkStatus(api, api->SessionGetOutputCount(session, &outputCount), "Tilawa.SessionGetOutputCount")) {
        api->ReleaseSession(session);
        return NO;
    }

    std::unordered_set<std::string> outputNameSet;
    outputNameSet.reserve(outputCount);
    for (size_t i = 0; i < outputCount; ++i) {
        char *outNamePtr = nullptr;
        if (checkStatus(api, api->SessionGetOutputName(session, i, allocator, &outNamePtr), "Tilawa.SessionGetOutputName") && outNamePtr) {
            outputNameSet.emplace(outNamePtr);
            allocator->Free(allocator, outNamePtr);
        }
    }

    if (outputNameSet.find("log_probs") == outputNameSet.end()) {
        os_log_error(sharedOrtLog(), "Tilawa model missing required 'log_probs' output (outputs=%zu)", outputCount);
        NSLog(@"[BayaanORT] Tilawa model %@ missing required 'log_probs' output (outputs=%zu).", modelPath.lastPathComponent, outputCount);
        api->ReleaseSession(session);
        return NO;
    }

    size_t inputCount = 0;
    if (!checkStatus(api, api->SessionGetInputCount(session, &inputCount), "Tilawa.SessionGetInputCount")) {
        api->ReleaseSession(session);
        return NO;
    }

    std::vector<TilawaStateSpec> discovered;
    discovered.reserve(inputCount);
    bool hasXInput = false;

    for (size_t i = 0; i < inputCount; ++i) {
        char *namePtr = nullptr;
        if (!checkStatus(api, api->SessionGetInputName(session, i, allocator, &namePtr), "Tilawa.SessionGetInputName") || !namePtr) {
            continue;
        }
        std::string name(namePtr);
        allocator->Free(allocator, namePtr);
        if (name == "x") {
            hasXInput = true;
            continue;
        }

        OrtTypeInfo *typeInfo = nullptr;
        if (!checkStatus(api, api->SessionGetInputTypeInfo(session, i, &typeInfo), "Tilawa.SessionGetInputTypeInfo") || !typeInfo) {
            continue;
        }
        const OrtTensorTypeAndShapeInfo *tensorInfo = nullptr;
        if (!checkStatus(api, api->CastTypeInfoToTensorInfo(typeInfo, &tensorInfo), "Tilawa.CastTypeInfoToTensorInfo") || !tensorInfo) {
            api->ReleaseTypeInfo(typeInfo);
            continue;
        }

        ONNXTensorElementDataType elemType = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED;
        checkStatus(api, api->GetTensorElementType(tensorInfo, &elemType), "Tilawa.GetTensorElementType");

        size_t dimsCount = 0;
        checkStatus(api, api->GetDimensionsCount(tensorInfo, &dimsCount), "Tilawa.GetDimensionsCount");
        std::vector<int64_t> dims(dimsCount, 1);
        if (dimsCount > 0) {
            checkStatus(api, api->GetDimensions(tensorInfo, dims.data(), dimsCount), "Tilawa.GetDimensions");
        }
        api->ReleaseTypeInfo(typeInfo);

        size_t elemCount = 1;
        for (auto &d : dims) {
            if (d <= 0) d = 1;
            elemCount *= static_cast<size_t>(d);
        }

        TilawaStateSpec spec;
        spec.name = std::move(name);
        spec.outputName = "new_" + spec.name;
        if (outputNameSet.find(spec.outputName) == outputNameSet.end()) {
            os_log_error(sharedOrtLog(), "Tilawa model missing state output '%{public}s'", spec.outputName.c_str());
            NSLog(@"[BayaanORT] Tilawa model %@ missing expected state output '%s'.", modelPath.lastPathComponent, spec.outputName.c_str());
            api->ReleaseSession(session);
            return NO;
        }
        spec.shape = std::move(dims);
        spec.isInt64 = (elemType == ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64);
        spec.byteLen = elemCount * (spec.isInt64 ? sizeof(int64_t) : sizeof(float));
        discovered.push_back(std::move(spec));
    }

    if (!hasXInput) {
        os_log_error(sharedOrtLog(), "Tilawa model missing required 'x' input");
        NSLog(@"[BayaanORT] Tilawa model %@ missing required 'x' input.", modelPath.lastPathComponent);
        api->ReleaseSession(session);
        return NO;
    }

    _tilawaSession = session;
    _stateSpecs = std::move(discovered);
    [self resetTilawaStatesLocked];
    [self touchIdleTimer];
    os_log_info(
        sharedOrtLog(),
        "Loaded Tilawa model %{public}@ (ep=%{public}s, intraOpThreads=%d, states=%zu)",
        modelPath.lastPathComponent,
        useCoreML ? "coreml" : "cpu",
        clampedThreads,
        _stateSpecs.size()
    );
    return YES;
}

- (void)resetTilawaStates {
    std::lock_guard<std::mutex> lock(_tilawaMutex);
    [self resetTilawaStatesLocked];
}

- (nullable BayaanOrtTilawaResult *)runTilawaWindowsData:(NSData *)fbankWindowsData
                                             windowCount:(NSInteger)windowCount {
    if (!fbankWindowsData || windowCount <= 0) return nil;
    const size_t xByteLen = kTilawaWindowFloats * sizeof(float);
    const size_t requiredBytes = static_cast<size_t>(windowCount) * xByteLen;
    if (fbankWindowsData.length < requiredBytes) return nil;

    const float *fbankWindows = static_cast<const float *>(fbankWindowsData.bytes);
    if (!fbankWindows) return nil;

    std::lock_guard<std::mutex> lock(_tilawaMutex);
    const OrtApi *api = sharedApi();
    if (!api || !_tilawaSession || !_tilawaMemoryInfo) return nil;
    if (_stateBuffers.count != _stateSpecs.size()) {
        [self resetTilawaStatesLocked];
    }

    std::vector<const char *> inputNames;
    inputNames.reserve(1 + _stateSpecs.size());
    inputNames.push_back("x");

    std::vector<const char *> outputNames;
    outputNames.reserve(1 + _stateSpecs.size());
    outputNames.push_back("log_probs");

    for (const auto &spec : _stateSpecs) {
        inputNames.push_back(spec.name.c_str());
        outputNames.push_back(spec.outputName.c_str());
    }

    const int64_t xShape[3] = {1, kTilawaWindowFrames, kFbankMels};
    NSMutableData *allLogProbs = [[NSMutableData alloc] initWithCapacity:static_cast<NSUInteger>(windowCount) * 8 * kTilawaVocabSize * sizeof(float)];
    NSInteger totalFrames = 0;

    for (NSInteger w = 0; w < windowCount; ++w) {
        std::vector<OrtValue *> inputValues;
        inputValues.reserve(inputNames.size());

        OrtValue *xVal = nullptr;
        void *xPtr = const_cast<float *>(fbankWindows + (static_cast<size_t>(w) * kTilawaWindowFloats));
        if (!checkStatus(api, api->CreateTensorWithDataAsOrtValue(
                _tilawaMemoryInfo,
                xPtr,
                xByteLen,
                xShape,
                3,
                ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
                &xVal)) || !xVal) {
            return nil;
        }
        inputValues.push_back(xVal);

        bool stateBuildOk = true;
        for (size_t k = 0; k < _stateSpecs.size(); ++k) {
            const auto &spec = _stateSpecs[k];
            NSMutableData *buf = _stateBuffers[k];
            OrtValue *stateVal = nullptr;
            if (!checkStatus(api, api->CreateTensorWithDataAsOrtValue(
                    _tilawaMemoryInfo,
                    buf.mutableBytes,
                    spec.byteLen,
                    spec.shape.data(),
                    spec.shape.size(),
                    spec.isInt64 ? ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64 : ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
                    &stateVal)) || !stateVal) {
                stateBuildOk = false;
                break;
            }
            inputValues.push_back(stateVal);
        }

        if (!stateBuildOk) {
            for (OrtValue *v : inputValues) {
                if (v) api->ReleaseValue(v);
            }
            return nil;
        }

        std::vector<OrtValue *> outputValues(outputNames.size(), nullptr);
        OrtStatus *runSt = api->Run(
            _tilawaSession,
            nullptr,
            inputNames.data(),
            inputValues.data(),
            inputValues.size(),
            outputNames.data(),
            outputNames.size(),
            outputValues.data()
        );

        for (OrtValue *v : inputValues) {
            if (v) api->ReleaseValue(v);
        }

        if (runSt) {
            logAndReleaseStatus(api, "Tilawa.Run", runSt);
            for (OrtValue *v : outputValues) {
                if (v) api->ReleaseValue(v);
            }
            return nil;
        }

        // Extract log_probs [1, 8, 38] directly into packed LE NSData (zero [Float] copy)
        OrtValue *lpVal = outputValues[0];
        if (lpVal) {
            OrtTensorTypeAndShapeInfo *lpInfo = nullptr;
            if (checkStatus(api, api->GetTensorTypeAndShape(lpVal, &lpInfo)) && lpInfo) {
                size_t lpElems = 0;
                checkStatus(api, api->GetTensorShapeElementCount(lpInfo, &lpElems));
                api->ReleaseTensorTypeAndShapeInfo(lpInfo);

                void *lpPtr = nullptr;
                if (lpElems > 0 && checkStatus(api, api->GetTensorMutableData(lpVal, &lpPtr)) && lpPtr) {
                    [allLogProbs appendBytes:lpPtr length:lpElems * sizeof(float)];
                    totalFrames += static_cast<NSInteger>(lpElems / kTilawaVocabSize);
                }
            }
        }

        // Copy new_<state> back into owned state buffers
        for (size_t k = 0; k < _stateSpecs.size(); ++k) {
            OrtValue *outState = outputValues[1 + k];
            if (!outState) continue;
            const auto &spec = _stateSpecs[k];
            OrtTensorTypeAndShapeInfo *outInfo = nullptr;
            if (!checkStatus(api, api->GetTensorTypeAndShape(outState, &outInfo)) || !outInfo) {
                continue;
            }
            size_t outElems = 0;
            checkStatus(api, api->GetTensorShapeElementCount(outInfo, &outElems));
            api->ReleaseTensorTypeAndShapeInfo(outInfo);

            const size_t outBytes = outElems * (spec.isInt64 ? sizeof(int64_t) : sizeof(float));
            void *outPtr = nullptr;
            if (outBytes > 0 && checkStatus(api, api->GetTensorMutableData(outState, &outPtr)) && outPtr) {
                NSMutableData *buf = _stateBuffers[k];
                if (buf.length != outBytes) {
                    [buf setLength:outBytes];
                }
                std::memcpy(buf.mutableBytes, outPtr, outBytes);
            }
        }

        for (OrtValue *v : outputValues) {
            if (v) api->ReleaseValue(v);
        }
    }

    [self touchIdleTimer];
    if (allLogProbs.length == 0 || totalFrames <= 0) return nil;
    return [[BayaanOrtTilawaResult alloc] initWithLogProbsData:allLogProbs frames:totalFrames];
}

- (BOOL)loadJudgeAtPath:(NSString *)modelPath {
    if (modelPath.length == 0) return NO;
    std::lock_guard<std::mutex> lock(_judgeMutex);
    const OrtApi *api = sharedApi();
    OrtEnv *env = sharedEnv();
    if (!api || !env || !_judgeMemoryInfo) return NO;

    if (_judgeSession) {
        api->ReleaseSession(_judgeSession);
        _judgeSession = nullptr;
    }
    _judgeSession = createJudgeCpuSession(api, env, modelPath.UTF8String);
    if (_judgeSession) {
        [self touchIdleTimer];
        return YES;
    }
    return NO;
}

- (nullable BayaanOrtJudgeResult *)runJudgeFeaturesData:(NSData *)fbankFeaturesData
                                                 frames:(NSInteger)frames {
    if (!fbankFeaturesData || frames <= 0) return nil;
    const size_t xByteLen = static_cast<size_t>(frames) * static_cast<size_t>(kFbankMels) * sizeof(float);
    if (fbankFeaturesData.length < xByteLen) return nil;

    const float *fbankFeatures = static_cast<const float *>(fbankFeaturesData.bytes);
    if (!fbankFeatures) return nil;

    std::lock_guard<std::mutex> lock(_judgeMutex);
    const OrtApi *api = sharedApi();
    if (!api || !_judgeSession || !_judgeMemoryInfo) return nil;

    const int64_t xShape[3] = {1, static_cast<int64_t>(frames), kFbankMels};

    OrtValue *xVal = nullptr;
    if (!checkStatus(api, api->CreateTensorWithDataAsOrtValue(
            _judgeMemoryInfo,
            const_cast<float *>(fbankFeatures),
            xByteLen,
            xShape,
            3,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
            &xVal)) || !xVal) {
        return nil;
    }

    int64_t lensData[1] = {static_cast<int64_t>(frames)};
    const int64_t lensShape[1] = {1};
    OrtValue *lensVal = nullptr;
    if (!checkStatus(api, api->CreateTensorWithDataAsOrtValue(
            _judgeMemoryInfo,
            lensData,
            sizeof(lensData),
            lensShape,
            1,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64,
            &lensVal)) || !lensVal) {
        api->ReleaseValue(xVal);
        return nil;
    }

    const char *inputNames[2] = {"x", "x_lens"};
    const OrtValue *inputValues[2] = {xVal, lensVal};
    const char *outputNames[2] = {"log_probs", "log_probs_len"};
    OrtValue *outputValues[2] = {nullptr, nullptr};

    OrtStatus *runSt = api->Run(
        _judgeSession,
        nullptr,
        inputNames,
        inputValues,
        2,
        outputNames,
        2,
        outputValues
    );

    api->ReleaseValue(xVal);
    api->ReleaseValue(lensVal);

    if (runSt) {
        logAndReleaseStatus(api, "Judge.Run", runSt);
        if (outputValues[0]) api->ReleaseValue(outputValues[0]);
        if (outputValues[1]) api->ReleaseValue(outputValues[1]);
        return nil;
    }

    BayaanOrtJudgeResult *result = nil;
    if (outputValues[0]) {
        OrtTensorTypeAndShapeInfo *lpInfo = nullptr;
        size_t lpElems = 0;
        if (checkStatus(api, api->GetTensorTypeAndShape(outputValues[0], &lpInfo)) && lpInfo) {
            checkStatus(api, api->GetTensorShapeElementCount(lpInfo, &lpElems));
            api->ReleaseTensorTypeAndShapeInfo(lpInfo);
        }

        size_t outFrames = lpElems / kJudgeVocabSize;
        if (outputValues[1]) {
            void *lenPtr = nullptr;
            if (checkStatus(api, api->GetTensorMutableData(outputValues[1], &lenPtr)) && lenPtr) {
                int64_t reported = *static_cast<const int64_t *>(lenPtr);
                if (reported > 0) {
                    outFrames = static_cast<size_t>(reported);
                }
            }
        }

        const size_t neededElems = outFrames * kJudgeVocabSize;
        void *lpPtr = nullptr;
        if (neededElems > 0 && lpElems >= neededElems &&
            checkStatus(api, api->GetTensorMutableData(outputValues[0], &lpPtr)) && lpPtr) {
            NSData *resultData = [NSData dataWithBytes:lpPtr length:neededElems * sizeof(float)];
            result = [[BayaanOrtJudgeResult alloc]
                initWithLogProbsData:resultData
                              frames:static_cast<NSInteger>(outFrames)];
        }
    }

    if (outputValues[0]) api->ReleaseValue(outputValues[0]);
    if (outputValues[1]) api->ReleaseValue(outputValues[1]);

    [self touchIdleTimer];
    return result;
}

- (void)unloadTilawa {
    std::lock_guard<std::mutex> lock(_tilawaMutex);
    [self closeTilawaLocked];
}

- (void)unloadJudge {
    std::lock_guard<std::mutex> lock(_judgeMutex);
    const OrtApi *api = sharedApi();
    if (api && _judgeSession) {
        api->ReleaseSession(_judgeSession);
        _judgeSession = nullptr;
    }
}

- (void)handleMemoryWarning {
    [self cancelIdleTimer];
    if (_lifecycleQueue) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(_lifecycleQueue, ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf unloadTilawa];
            [strongSelf unloadJudge];
        });
    } else {
        [self unloadTilawa];
        [self unloadJudge];
    }
}

- (void)close {
    [self cancelIdleTimer];
    [self unloadTilawa];
    [self unloadJudge];
}

@end

// MARK: - Generic Multi-Tensor ORT Session for Tilawa v5 (`tilawa-embedded.js`)

namespace {

NSError *makeOrtError(NSString *message) {
    return [NSError errorWithDomain:@"com.bayaan.ort"
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"ONNX Runtime error"}];
}

ONNXTensorElementDataType parseOrtElementType(NSString *typeStr) {
    if ([typeStr isEqualToString:@"float32"]) return ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT;
    if ([typeStr isEqualToString:@"int64"]) return ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64;
    if ([typeStr isEqualToString:@"int32"]) return ONNX_TENSOR_ELEMENT_DATA_TYPE_INT32;
    if ([typeStr isEqualToString:@"uint8"]) return ONNX_TENSOR_ELEMENT_DATA_TYPE_UINT8;
    if ([typeStr isEqualToString:@"bool"]) return ONNX_TENSOR_ELEMENT_DATA_TYPE_BOOL;
    return ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED;
}

NSString *formatOrtElementType(ONNXTensorElementDataType elemType, size_t *outElemSize) {
    switch (elemType) {
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT:
            if (outElemSize) *outElemSize = sizeof(float);
            return @"float32";
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64:
            if (outElemSize) *outElemSize = sizeof(int64_t);
            return @"int64";
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT32:
            if (outElemSize) *outElemSize = sizeof(int32_t);
            return @"int32";
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_UINT8:
            if (outElemSize) *outElemSize = sizeof(uint8_t);
            return @"uint8";
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_BOOL:
            if (outElemSize) *outElemSize = sizeof(uint8_t);
            return @"bool";
        default:
            if (outElemSize) *outElemSize = 1;
            return @"uint8";
    }
}

} // namespace

@implementation BayaanOrtRawSession {
    std::mutex _mutex;
    OrtSession *_session;
    OrtMemoryInfo *_memoryInfo;
    std::vector<std::string> _outputNames;
}

+ (nullable instancetype)sessionWithModelPath:(NSString *)modelPath
                               intraOpThreads:(int)threads
                                        error:(NSError * _Nullable * _Nullable)error {
    if (modelPath.length == 0) {
        if (error) *error = makeOrtError(@"Empty ONNX model path.");
        return nil;
    }
    const OrtApi *api = sharedApi();
    OrtEnv *env = sharedEnv();
    if (!api || !env) {
        if (error) *error = makeOrtError(@"ONNX Runtime C API unavailable.");
        return nil;
    }

    const int clampedThreads = std::max(1, std::min(threads, 2));
    OrtSession *session = createTilawaSession(api, env, modelPath.UTF8String, clampedThreads, false);
    if (!session) {
        if (error) {
            *error = makeOrtError([NSString stringWithFormat:@"Failed to load ONNX session for %@", modelPath.lastPathComponent]);
        }
        return nil;
    }

    OrtMemoryInfo *memInfo = nullptr;
    if (!checkStatus(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memInfo), "Raw.CreateCpuMemoryInfo") || !memInfo) {
        api->ReleaseSession(session);
        if (error) *error = makeOrtError(@"Failed to create ORT CPU memory info.");
        return nil;
    }

    OrtAllocator *allocator = nullptr;
    if (!checkStatus(api, api->GetAllocatorWithDefaultOptions(&allocator), "Raw.GetAllocator") || !allocator) {
        api->ReleaseMemoryInfo(memInfo);
        api->ReleaseSession(session);
        if (error) *error = makeOrtError(@"Failed to obtain ORT default allocator.");
        return nil;
    }

    size_t outputCount = 0;
    if (!checkStatus(api, api->SessionGetOutputCount(session, &outputCount), "Raw.SessionGetOutputCount")) {
        api->ReleaseMemoryInfo(memInfo);
        api->ReleaseSession(session);
        if (error) *error = makeOrtError(@"Failed to inspect ONNX outputs.");
        return nil;
    }

    std::vector<std::string> outNames;
    outNames.reserve(outputCount);
    for (size_t i = 0; i < outputCount; ++i) {
        char *namePtr = nullptr;
        if (checkStatus(api, api->SessionGetOutputName(session, i, allocator, &namePtr), "Raw.SessionGetOutputName") && namePtr) {
            outNames.emplace_back(namePtr);
            allocator->Free(allocator, namePtr);
        }
    }

    BayaanOrtRawSession *obj = [[BayaanOrtRawSession alloc] init];
    obj->_session = session;
    obj->_memoryInfo = memInfo;
    obj->_outputNames = std::move(outNames);
    os_log_info(
        sharedOrtLog(),
        "Loaded Tilawa v5 raw ORT session %{public}@ (threads=%d, outputs=%zu)",
        modelPath.lastPathComponent,
        clampedThreads,
        obj->_outputNames.size()
    );
    return obj;
}

- (void)dealloc {
    [self close];
}

- (void)close {
    std::lock_guard<std::mutex> lock(_mutex);
    const OrtApi *api = sharedApi();
    if (api) {
        if (_session) {
            api->ReleaseSession(_session);
            _session = nullptr;
        }
        if (_memoryInfo) {
            api->ReleaseMemoryInfo(_memoryInfo);
            _memoryInfo = nullptr;
        }
    }
    _outputNames.clear();
}

- (nullable NSArray<BayaanOrtTensor *> *)runWithFeeds:(NSArray<BayaanOrtTensor *> *)feeds
                                                error:(NSError * _Nullable * _Nullable)error {
    std::lock_guard<std::mutex> lock(_mutex);
    const OrtApi *api = sharedApi();
    if (!api || !_session || !_memoryInfo) {
        if (error) *error = makeOrtError(@"ONNX session is closed.");
        return nil;
    }

    static uint8_t kEmptyBacking[8] = {0};

    const size_t feedCount = feeds.count;
    std::vector<std::string> inputNameStorage;
    std::vector<const char *> inputNames;
    std::vector<OrtValue *> inputValues;
    inputNameStorage.reserve(feedCount);
    inputNames.reserve(feedCount);
    inputValues.reserve(feedCount);

    for (BayaanOrtTensor *feed in feeds) {
        ONNXTensorElementDataType elemType = parseOrtElementType(feed.elementType);
        if (elemType == ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED) {
            for (OrtValue *v : inputValues) {
                if (v) api->ReleaseValue(v);
            }
            if (error) *error = makeOrtError([NSString stringWithFormat:@"Unsupported ORT tensor type: %@", feed.elementType]);
            return nil;
        }

        std::vector<int64_t> dims;
        dims.reserve(feed.dims.count);
        for (NSNumber *d in feed.dims) {
            dims.push_back(d.longLongValue);
        }

        const size_t byteLen = feed.data.length;
        void *dataPtr = (byteLen > 0 && feed.data.bytes != nullptr)
            ? const_cast<void *>(feed.data.bytes)
            : static_cast<void *>(kEmptyBacking);

        OrtValue *val = nullptr;
        OrtStatus *st = api->CreateTensorWithDataAsOrtValue(
            _memoryInfo,
            dataPtr,
            byteLen,
            dims.data(),
            dims.size(),
            elemType,
            &val
        );
        if (st || !val) {
            NSString *msg = st ? [NSString stringWithUTF8String:api->GetErrorMessage(st) ?: "CreateTensor failed"] : @"CreateTensor returned null";
            if (st) api->ReleaseStatus(st);
            for (OrtValue *v : inputValues) {
                if (v) api->ReleaseValue(v);
            }
            if (error) *error = makeOrtError(msg);
            return nil;
        }

        inputNameStorage.emplace_back(feed.name.UTF8String ?: "");
        inputNames.push_back(inputNameStorage.back().c_str());
        inputValues.push_back(val);
    }

    std::vector<const char *> outputNames;
    outputNames.reserve(_outputNames.size());
    for (const auto &n : _outputNames) {
        outputNames.push_back(n.c_str());
    }
    std::vector<OrtValue *> outputValues(outputNames.size(), nullptr);

    OrtStatus *runSt = api->Run(
        _session,
        nullptr,
        inputNames.data(),
        inputValues.data(),
        inputValues.size(),
        outputNames.data(),
        outputNames.size(),
        outputValues.data()
    );

    for (OrtValue *v : inputValues) {
        if (v) api->ReleaseValue(v);
    }

    if (runSt) {
        NSString *msg = [NSString stringWithUTF8String:api->GetErrorMessage(runSt) ?: "ORT Run failed"];
        logAndReleaseStatus(api, "Raw.Run", runSt);
        for (OrtValue *v : outputValues) {
            if (v) api->ReleaseValue(v);
        }
        if (error) *error = makeOrtError(msg);
        return nil;
    }

    NSMutableArray<BayaanOrtTensor *> *results = [NSMutableArray arrayWithCapacity:outputValues.size()];
    for (size_t i = 0; i < outputValues.size(); ++i) {
        OrtValue *outVal = outputValues[i];
        if (!outVal) continue;

        OrtTensorTypeAndShapeInfo *info = nullptr;
        if (!checkStatus(api, api->GetTensorTypeAndShape(outVal, &info), "Raw.GetTensorTypeAndShape") || !info) {
            continue;
        }

        ONNXTensorElementDataType elemType = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED;
        checkStatus(api, api->GetTensorElementType(info, &elemType), "Raw.GetTensorElementType");

        size_t dimsCount = 0;
        checkStatus(api, api->GetDimensionsCount(info, &dimsCount), "Raw.GetDimensionsCount");
        std::vector<int64_t> dims(dimsCount, 0);
        if (dimsCount > 0) {
            checkStatus(api, api->GetDimensions(info, dims.data(), dimsCount), "Raw.GetDimensions");
        }

        size_t elemCount = 0;
        checkStatus(api, api->GetTensorShapeElementCount(info, &elemCount), "Raw.GetTensorShapeElementCount");
        api->ReleaseTensorTypeAndShapeInfo(info);

        size_t elemSize = 1;
        NSString *typeStr = formatOrtElementType(elemType, &elemSize);
        const size_t byteCount = elemCount * elemSize;

        NSData *outData = [NSData data];
        if (byteCount > 0) {
            void *rawPtr = nullptr;
            if (checkStatus(api, api->GetTensorMutableData(outVal, &rawPtr), "Raw.GetTensorMutableData") && rawPtr) {
                outData = [NSData dataWithBytes:rawPtr length:byteCount];
            }
        }

        NSMutableArray<NSNumber *> *nsDims = [NSMutableArray arrayWithCapacity:dimsCount];
        for (int64_t d : dims) {
            [nsDims addObject:@(d)];
        }
        NSString *outName = [NSString stringWithUTF8String:_outputNames[i].c_str()] ?: @"";
        [results addObject:[[BayaanOrtTensor alloc] initWithName:outName
                                                     elementType:typeStr
                                                            dims:nsDims
                                                            data:outData]];
    }

    for (OrtValue *v : outputValues) {
        if (v) api->ReleaseValue(v);
    }

    return results;
}

@end

#else

@implementation BayaanOrtRawSession
+ (nullable instancetype)sessionWithModelPath:(NSString *)modelPath
                               intraOpThreads:(int)threads
                                        error:(NSError * _Nullable * _Nullable)error {
    (void)modelPath;
    (void)threads;
    if (error) {
        *error = [NSError errorWithDomain:@"com.bayaan.ort"
                                     code:2
                                 userInfo:@{NSLocalizedDescriptionKey: @"ONNX Runtime unavailable."}];
    }
    return nil;
}
- (nullable NSArray<BayaanOrtTensor *> *)runWithFeeds:(NSArray<BayaanOrtTensor *> *)feeds
                                                error:(NSError * _Nullable * _Nullable)error {
    (void)feeds;
    if (error) {
        *error = [NSError errorWithDomain:@"com.bayaan.ort"
                                     code:2
                                 userInfo:@{NSLocalizedDescriptionKey: @"ONNX Runtime unavailable."}];
    }
    return nil;
}
- (void)close {}
@end

@implementation BayaanOrtSessionManager {
    NSTimeInterval _idleUnloadSeconds;
}
- (instancetype)init {
    self = [super init];
    if (self) {
        _idleUnloadSeconds = kDefaultIdleUnloadSeconds;
    }
    return self;
}
- (NSTimeInterval)idleUnloadSeconds { return _idleUnloadSeconds; }
- (void)setIdleUnloadSeconds:(NSTimeInterval)idleUnloadSeconds { _idleUnloadSeconds = idleUnloadSeconds; }
- (void)scheduleIdleUnloadAfterSeconds:(NSTimeInterval)seconds { (void)seconds; }
+ (BOOL)isAvailable { return NO; }
- (BOOL)isTilawaLoaded { return NO; }
- (BOOL)isJudgeLoaded { return NO; }
- (BOOL)loadTilawaAtPath:(NSString *)modelPath intraOpThreads:(int)threads useCoreML:(BOOL)useCoreML { return NO; }
- (void)resetTilawaStates {}
- (nullable BayaanOrtTilawaResult *)runTilawaWindowsData:(NSData *)fbankWindowsData windowCount:(NSInteger)windowCount { return nil; }
- (BOOL)loadJudgeAtPath:(NSString *)modelPath { return NO; }
- (nullable BayaanOrtJudgeResult *)runJudgeFeaturesData:(NSData *)fbankFeaturesData frames:(NSInteger)frames { return nil; }
- (void)unloadTilawa {}
- (void)unloadJudge {}
- (void)handleMemoryWarning {}
- (void)close {}
@end

#endif
