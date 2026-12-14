#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>

NS_ASSUME_NONNULL_BEGIN

@interface SimBridge : NSObject
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)bootedAppleTVs;
- (nullable instancetype)initWithUDID:(NSString *)udid;
@property (readonly) NSString *udid;
@property (readonly) NSString *name;
@property (readonly) BOOL isBooted;
/// `handler` runs on a private queue.
- (BOOL)startFrames:(void (^)(IOSurfaceRef surface))handler;
- (void)stopFrames;
- (void)button:(uint32_t)code down:(BOOL)down;
/// Phase 0 down, 1 moved, 2 up. x and y are 0–1.
- (void)touch:(int)phase x:(double)x y:(double)y;
@end

NS_ASSUME_NONNULL_END
