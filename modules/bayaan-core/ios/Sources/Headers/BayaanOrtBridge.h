#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BayaanOrtTilawaResult : NSObject
@property (nonatomic, readonly) NSData *logProbsData;
@property (nonatomic, readonly) NSInteger frames;
- (instancetype)initWithLogProbsData:(NSData *)logProbsData frames:(NSInteger)frames;
@end

/// Native ONNX Runtime C API session manager supporting Tilawa v2.1 streaming
/// Zipformer state tensors (auto-discovered at load time) and `quran-asr-small`
/// second-look judge, preferring CoreML EP with automatic CPU 2-thread fallback.
@interface BayaanOrtSessionManager : NSObject

@property (class, nonatomic, readonly) BOOL isAvailable;
@property (nonatomic, readonly) BOOL isTilawaLoaded;
@property (nonatomic, readonly) BOOL isJudgeLoaded;

- (BOOL)loadTilawaAtPath:(NSString *)modelPath
          intraOpThreads:(int)threads
               useCoreML:(BOOL)useCoreML;

- (void)resetTilawaStates;

- (nullable BayaanOrtTilawaResult *)runTilawaWindows:(const float *)fbankWindows
                                        windowCount:(NSInteger)windowCount;

- (BOOL)loadJudgeAtPath:(NSString *)modelPath
         intraOpThreads:(int)threads
              useCoreML:(BOOL)useCoreML;

- (nullable NSData *)runJudgeFeatures:(const float *)fbankFeatures
                               frames:(NSInteger)frames;

- (void)close;

@end

NS_ASSUME_NONNULL_END
