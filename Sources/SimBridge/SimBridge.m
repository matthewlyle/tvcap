#import <malloc/malloc.h>
#import "SimBridge.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

static void *simulatorKit;
static void *(*buttonMessage)(uint32_t, uint32_t, uint32_t);
static void *(*touchMessage)(double, double, uint32_t);

static NSString *developerDir(void) {
  NSString *link = [NSFileManager.defaultManager destinationOfSymbolicLinkAtPath:@"/var/db/xcode_select_link" error:nil];
  return link.length ? link : @"/Applications/Xcode.app/Contents/Developer";
}

static BOOL loadFrameworks(void) {
  static BOOL loaded;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSString *kit = [[developerDir() stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"SharedFrameworks/SimulatorKit.framework/SimulatorKit"];
    if (!dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_NOW)) return;
    simulatorKit = dlopen(kit.fileSystemRepresentation, RTLD_NOW);
    if (!simulatorKit) return;
    buttonMessage = dlsym(simulatorKit, "IndigoHIDMessageForButton");
    touchMessage = dlsym(simulatorKit, "IndigoHIDMessageForTrackpadMoveEvent");
    loaded = objc_getClass("SimServiceContext") != nil;
  });
  return loaded;
}

static id send0(id target, const char *selector) {
  SEL sel = sel_registerName(selector);
  return [target respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(target, sel) : nil;
}

static NSArray *allDevices(void) {
  if (!loadFrameworks()) return @[];
  @try {
    NSError *error = nil;
    SEL shared = sel_registerName("sharedServiceContextForDeveloperDir:error:");
    Class contextClass = objc_getClass("SimServiceContext");
    if (![contextClass respondsToSelector:shared]) return @[];
    id context = ((id (*)(id, SEL, id, NSError **))objc_msgSend)(contextClass, shared, developerDir(), &error);
    SEL defaultSet = sel_registerName("defaultDeviceSetWithError:");
    if (![context respondsToSelector:defaultSet]) return @[];
    id set = ((id (*)(id, SEL, NSError **))objc_msgSend)(context, defaultSet, &error);
    id devices = send0(set, "devices");
    return [devices isKindOfClass:NSArray.class] ? devices : @[];
  } @catch (NSException *exception) {
    return @[];
  }
}

static NSString *udidOf(id device) {
  id udid = send0(device, "UDID");
  return [udid isKindOfClass:NSUUID.class] ? [udid UUIDString] : @"";
}

static BOOL isBootedAppleTV(id device) {
  id runtime = send0(device, "runtime");
  id runtimeName = send0(runtime, "name");
  id state = send0(device, "stateString");
  return [runtimeName isKindOfClass:NSString.class] && [runtimeName hasPrefix:@"tvOS"]
    && [state isKindOfClass:NSString.class] && [state isEqualToString:@"Booted"];
}

@implementation SimBridge {
  id _device;
  id _display;
  id _hid;
  NSUUID *_callbackID;
  dispatch_queue_t _queue;
}

+ (NSArray<NSDictionary<NSString *, NSString *> *> *)bootedAppleTVs {
  NSMutableArray *found = [NSMutableArray array];
  @try {
    for (id device in allDevices()) {
      if (!isBootedAppleTV(device)) continue;
      id name = send0(device, "name");
      [found addObject:@{@"udid": udidOf(device), @"name": [name isKindOfClass:NSString.class] ? name : @"Apple TV"}];
    }
  } @catch (NSException *exception) {}
  return found;
}

- (nullable instancetype)initWithUDID:(NSString *)udid {
  if (!(self = [super init])) return nil;
  for (id device in allDevices()) {
    if ([udidOf(device) caseInsensitiveCompare:udid] == NSOrderedSame) _device = device;
  }
  if (!_device) return nil;
  _udid = udidOf(_device);
  id name = send0(_device, "name");
  _name = [name isKindOfClass:NSString.class] ? name : @"Apple TV";
  _queue = dispatch_queue_create("tvcap.simbridge", DISPATCH_QUEUE_SERIAL);
  return self;
}

- (BOOL)isBooted {
  @try { return isBootedAppleTV(_device); } @catch (NSException *exception) { return NO; }
}

- (BOOL)startFrames:(void (^)(IOSurfaceRef))handler {
  @try {
    id io = send0(_device, "io");
    id ports = send0(io, "ioPorts");
    SEL surfaceSel = sel_registerName("framebufferSurface");
    SEL damageSel = sel_registerName("registerCallbackWithUUID:damageRectanglesCallback:");
    for (id port in (NSArray *)ports) {
      id descriptor = send0(port, "descriptor");
      if (![descriptor respondsToSelector:surfaceSel] || ![descriptor respondsToSelector:damageSel]) continue;
      _display = descriptor;
      break;
    }
    if (!_display) return NO;
    _callbackID = [NSUUID UUID];
    id display = _display;
    void (^emit)(void) = ^{
      @try {
        id surface = ((id (*)(id, SEL))objc_msgSend)(display, surfaceSel);
        if (surface) handler((__bridge IOSurfaceRef)surface);
      } @catch (NSException *exception) {}
    };
    dispatch_queue_t queue = _queue;
    __block CFAbsoluteTime lastEmit = 0;
    __block BOOL scheduled = NO;
    void (^changed)(void) = ^{
      if (scheduled) return;
      CFAbsoluteTime wait = lastEmit + 1.0 / 60 - CFAbsoluteTimeGetCurrent();
      scheduled = YES;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(wait, 0) * NSEC_PER_SEC)), queue, ^{
        scheduled = NO;
        lastEmit = CFAbsoluteTimeGetCurrent();
        emit();
      });
    };
    ((void (*)(id, SEL, id, id))objc_msgSend)(_display, damageSel, _callbackID, ^(id rects) { dispatch_async(queue, changed); });
    SEL changeSel = sel_registerName("registerCallbackWithUUID:ioSurfacesChangeCallback:");
    if ([_display respondsToSelector:changeSel]) {
      ((void (*)(id, SEL, id, id))objc_msgSend)(_display, changeSel, _callbackID, ^(id unmasked, id masked) { dispatch_async(queue, changed); });
    }
    dispatch_async(queue, emit);
    return YES;
  } @catch (NSException *exception) {
    return NO;
  }
}

- (void)stopFrames {
  @try {
    if (!_display || !_callbackID) return;
    for (NSString *name in @[@"unregisterDamageRectanglesCallbackWithUUID:", @"unregisterIOSurfacesChangeCallbackWithUUID:"]) {
      SEL sel = NSSelectorFromString(name);
      if ([_display respondsToSelector:sel]) ((void (*)(id, SEL, id))objc_msgSend)(_display, sel, _callbackID);
    }
  } @catch (NSException *exception) {}
  _display = nil;
}

- (void)sendMessage:(void *)message {
  if (!message) return;
  @try {
    if (!_hid) {
      Class client = objc_getClass("_TtC12SimulatorKit24SimDeviceLegacyHIDClient");
      SEL make = sel_registerName("initWithDevice:error:");
      if (!client || ![client instancesRespondToSelector:make]) { free(message); return; }
      NSError *error = nil;
      _hid = ((id (*)(id, SEL, id, NSError **))objc_msgSend)([client alloc], make, _device, &error);
    }
    SEL send = sel_registerName("sendWithMessage:freeWhenDone:completionQueue:completion:");
    if (!_hid || ![_hid respondsToSelector:send]) { free(message); return; }
    ((void (*)(id, SEL, void *, BOOL, id, id))objc_msgSend)(_hid, send, message, YES, _queue, ^(NSError *error) {});
  } @catch (NSException *exception) {}
}

- (void)button:(uint32_t)code down:(BOOL)down {
  // 0x15 is the Siri Remote's target, as Simulator's on-screen remote sends.
  if (buttonMessage) [self sendMessage:buttonMessage(code, down ? 1 : 0, 0x15)];
}

- (void)touch:(int)phase x:(double)x y:(double)y {
  if (!touchMessage || phase < 0 || phase > 2) return;
  uint8_t *message = touchMessage(x, y, 0x16);
  if (!message) return;
  // The offsets below need 0x10c bytes. A shorter message means Xcode changed the layout.
  if (malloc_size(message) < 0x10c) { free(message); return; }
  // SimulatorKit builds a "moved" message of two digitizer events. Simulator patches these
  // fields in both to start and end a touch.
  static const uint32_t values[3][6] = {{0x23, 1, 1, 3, 1, 1}, {4, 1, 1, 4, 1, 1}, {0x21, 0, 0, 1, 0, 0}};
  static const int offsets[6] = {0x38, 0x64, 0x68, 0xd8, 0x104, 0x108};
  for (int i = 0; i < 6; i++) memcpy(message + offsets[i], &values[phase][i], sizeof(uint32_t));
  [self sendMessage:message];
}

@end
