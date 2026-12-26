#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <IOSurface/IOSurface.h>
#include <sys/time.h>
#include <dlfcn.h>
#include <execinfo.h>
static FILE *gLog;
static const char *gTry;
static double gLastKey, gFlushMs, gSet, gWait;
static int gSets, gCommits;
static int gFlushes;
static double Now(void) { struct timeval t; gettimeofday(&t, NULL); return t.tv_sec * 1000.0 + t.tv_usec / 1000.0; }
static double Wall(double host) { return Now() - (CACurrentMediaTime() - host) * 1000.0; }
static void Log(NSString *text) { fprintf(gLog, "%s\n", text.UTF8String); fflush(gLog); }
static void (*gSend)(NSApplication *, SEL, NSEvent *);
static void Send(NSApplication *self, SEL sel, NSEvent *event) {
  BOOL key = event.type == NSEventTypeKeyDown;
  double start = Now();
  if (key) gLastKey = start;
  if (key) Log([NSString stringWithFormat:@"KEY %.1f made=%.1f code=%d", start, Wall(event.timestamp), event.keyCode]);
  gSend(self, sel, event);
  if (key) Log([NSString stringWithFormat:@"KEYDONE %.1f took=%.1f", Now(), Now() - start]);
}
static void (*gPresent)(id, SEL);
static void Present(id<CAMetalDrawable> self, SEL sel) {
  double at = Now(); NSUInteger number = self.drawableID; CGSize size = self.layer.drawableSize;
  Log([NSString stringWithFormat:@"PRESENT %.1f id=%lu size=%.0fx%.0f transaction=%d", at, (unsigned long)number, size.width, size.height, self.layer.presentsWithTransaction]);
  [self addPresentedHandler:^(id<MTLDrawable> done) { Log([NSString stringWithFormat:@"PRESENTED %.1f id=%lu glass=%.1f sent=%.1f", Now(), (unsigned long)number, done.presentedTime > 0 ? Wall(done.presentedTime) : 0, at]); }];
  gPresent(self, sel);
}
static void Shown(id<CAMetalDrawable> drawable, const char *route) {
  if (!drawable) return;
  NSUInteger number = drawable.drawableID; IOSurfaceRef surface = drawable.texture.iosurface;
  Log([NSString stringWithFormat:@"DRAWABLE %.1f id=%lu surface=%u route=%s", Now(), (unsigned long)number, surface ? IOSurfaceGetID(surface) : 0, route]);
  [drawable addPresentedHandler:^(id<MTLDrawable> done) { Log([NSString stringWithFormat:@"SHOWN %.1f id=%lu glass=%.1f", Now(), (unsigned long)number, done.presentedTime > 0 ? Wall(done.presentedTime) : 0]); }];
}
static id (*gNext)(CAMetalLayer *, SEL);
static id Next(CAMetalLayer *self, SEL sel) {
  double at = Now(); id<CAMetalDrawable> drawable = gNext(self, sel);
  Shown(drawable, "direct");
  Log([NSString stringWithFormat:@"NEXT %.1f waited=%.1f got=%d", at, Now() - at, drawable != nil]);
  return drawable;
}
static id (*gUpdate)(id, SEL);
static id Update(CAMetalDisplayLinkUpdate *self, SEL sel) {
  id<CAMetalDrawable> drawable = gUpdate(self, sel);
  static NSUInteger last;
  NSUInteger number = drawable.drawableID;
  if (number != last) { last = number; Shown(drawable, "link"); Log([NSString stringWithFormat:@"LINK %.1f id=%lu target=%.1f shown=%.1f", Now(), (unsigned long)number, Wall(self.targetTimestamp), Wall(self.targetPresentationTimestamp)]); }
  return drawable;
}
static void (*gTransaction)(CAMetalLayer *, SEL, BOOL);
static void Transaction(CAMetalLayer *self, SEL sel, BOOL on) { Log([NSString stringWithFormat:@"MODE %.1f transaction=%d", Now(), on]); gTransaction(self, sel, on); }
static dispatch_queue_t gLook;
static NSMutableData *gOld;
static void Look(IOSurfaceRef surface, double at) {
  CFRetain(surface); IOSurfaceIncrementUseCount(surface);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 9 * NSEC_PER_MSEC), gLook, ^{
    size_t w = IOSurfaceGetWidth(surface), h = IOSurfaceGetHeight(surface), stride = IOSurfaceGetBytesPerRow(surface);
    if (IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL) == 0) {
      const uint8_t *now = IOSurfaceGetBaseAddress(surface); NSMutableString *rows = [NSMutableString string];
      if (gOld.length == h * stride && now) {
        const uint8_t *old = gOld.bytes;
        for (size_t band = 0; band * 6 + 6 <= h; band++) {
          int count = 0;
          for (size_t y = band * 6; y < band * 6 + 6; y++) if (memcmp(old + y * stride, now + y * stride, stride)) for (size_t x = 0; x < w * 4; x++) count += abs(old[y * stride + x] - now[y * stride + x]) > 24;
          if (count) [rows appendFormat:@"%zu:%d,", band, count];
        }
      }
      if (now) gOld = [NSMutableData dataWithBytes:now length:h * stride];
      uint32_t format = IOSurfaceGetPixelFormat(surface);
      IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
      if (rows.length) Log([NSString stringWithFormat:@"PICTURE %.1f size=%zux%zu surface=%u format=%08x looked=%.1f rows=%@", at, w, h, IOSurfaceGetID(surface), format, Now() - at, rows]);
    }
    IOSurfaceDecrementUseCount(surface); CFRelease(surface);
  });
}
static void (*gContents)(CALayer *, SEL, id);
static void Contents(CALayer *self, SEL sel, id contents) {
  if (contents && NSThread.isMainThread && self.bounds.size.width > 200) Log([NSString stringWithFormat:@"CONTENTS %.1f %s %.0fx%.0f %s", Now(), object_getClassName(self), self.bounds.size.width, self.bounds.size.height, object_getClassName(contents)]);
  if (contents && gLook && NSThread.isMainThread && [self isKindOfClass:CAMetalLayer.class] && self.bounds.size.width > 900 && self.bounds.size.height > 500 && CFGetTypeID((__bridge CFTypeRef)contents) == IOSurfaceGetTypeID()) Look((__bridge IOSurfaceRef)contents, Now());
  gContents(self, sel, contents);
  if (!contents || !gTry || !NSThread.isMainThread || ![self isKindOfClass:CAMetalLayer.class] || self.bounds.size.width < 900 || self.bounds.size.height < 500) return;
  CAMetalLayer *metal = (CAMetalLayer *)self;
  if (!strcmp(gTry, "nosync") && metal.displaySyncEnabled) metal.displaySyncEnabled = NO;
  if (!strcmp(gTry, "two") && metal.maximumDrawableCount != 2) metal.maximumDrawableCount = 2;
  BOOL typed = Now() - gLastKey < 150;
  if (!strncmp(gTry, "flush", 5) || (typed && !strncmp(gTry, "typed", 5))) dispatch_async(dispatch_get_main_queue(), ^{ double at = Now(); [CATransaction flush]; gFlushes++; gFlushMs += Now() - at; });
  if (!strcmp(gTry, "wake")) { gFlushes++; CFRunLoopWakeUp(CFRunLoopGetMain()); }
  gSet = Now(); gSets++;
  static int stacks;
  if (typed && stacks < 3) {
    stacks++; void *frames[24]; int n = backtrace(frames, 24); NSMutableString *text = [NSMutableString stringWithFormat:@"WHO %.1f mode=%@", Now(), NSRunLoop.currentRunLoop.currentMode];
    for (int i = 1; i < n; i++) { Dl_info info; if (dladdr(frames[i], &info)) [text appendFormat:@" | %s %s", strrchr(info.dli_fname, '/') ? strrchr(info.dli_fname, '/') + 1 : info.dli_fname, info.dli_sname ?: "?"]; }
    Log(text);
  }
  if (!strcmp(gTry, "mirror")) {
    static CALayer *copy;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (!copy) { copy = [CALayer layer]; copy.contentsGravity = kCAGravityResize; copy.zPosition = 1000; }
    if (copy.superlayer != self) [self addSublayer:copy];
    copy.frame = self.bounds; copy.contentsScale = self.contentsScale; copy.contents = contents;
    [CATransaction commit];
  }
  static int told; if (told++ == 600) Log([NSString stringWithFormat:@"TRY %.1f %s flushes=%d ms=%.2f slept=%.1f of=%d sync=%d count=%lu", Now(), gTry, gFlushes, gFlushes ? gFlushMs / gFlushes : 0, gCommits ? gWait / gCommits : 0, gCommits, metal.displaySyncEnabled, (unsigned long)metal.maximumDrawableCount]);
}
static void (*gCommit)(id, SEL);
static void Commit(id<MTLCommandBuffer> self, SEL sel) {
  double at = Now();
  [self addCompletedHandler:^(id<MTLCommandBuffer> done) { Log([NSString stringWithFormat:@"GPU %.1f sent=%.1f wait=%.1f gpu=%.1f total=%.1f", Now(), at, (Wall(done.GPUStartTime) - at), (done.GPUEndTime - done.GPUStartTime) * 1000, Now() - at]); }];
  gCommit(self, sel);
}
static void WatchCommits(void) {
  id<MTLDevice> device = MTLCreateSystemDefaultDevice(); id<MTLCommandBuffer> buffer = [[device newCommandQueue] commandBuffer];
  Method commit = NULL; for (Class c = object_getClass(buffer); c && !commit; c = class_getSuperclass(c)) { unsigned n = 0; Method *all = class_copyMethodList(c, &n); for (unsigned i = 0; i < n; i++) if (method_getName(all[i]) == @selector(commit)) commit = all[i]; free(all); }
  Log([NSString stringWithFormat:@"DEVICE %.1f name=%@ class=%s commit=%d", Now(), [device.name stringByReplacingOccurrencesOfString:@" " withString:@"_"], object_getClassName(buffer), commit != NULL]);
  if (commit) gCommit = (void *)method_setImplementation(commit, (IMP)Commit);
}
static void WatchPasses(void) {
  CFRunLoopObserverRef early = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopAfterWaiting, YES, LONG_MIN, ^(CFRunLoopObserverRef o, CFRunLoopActivity a) { if (gSet) { gWait += Now() - gSet; gCommits++; gSet = 0; } });
  CFRunLoopAddObserver(CFRunLoopGetMain(), early, kCFRunLoopCommonModes);
}
__attribute__((constructor)) static void Start(void) {
  const char *path = getenv("LAYER_LOG");
  if (!path || !(gLog = fopen(path, "a"))) return;
  Log([NSString stringWithFormat:@"START %.1f pid %d", Now(), getpid()]);
  if ([NSProcessInfo.processInfo.arguments.firstObject hasSuffix:@"/MacOS/Ardia"]) { WatchCommits(); WatchPasses(); gTry = getenv("LAYER_TRY"); if (getenv("LAYER_LOOK")) gLook = dispatch_queue_create("look", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); }
  gSend = (void *)method_setImplementation(class_getInstanceMethod(NSApplication.class, @selector(sendEvent:)), (IMP)Send);
  gNext = (void *)method_setImplementation(class_getInstanceMethod(CAMetalLayer.class, @selector(nextDrawable)), (IMP)Next);
  gTransaction = (void *)method_setImplementation(class_getInstanceMethod(CAMetalLayer.class, @selector(setPresentsWithTransaction:)), (IMP)Transaction);
  gContents = (void *)method_setImplementation(class_getInstanceMethod(CALayer.class, @selector(setContents:)), (IMP)Contents);
  Method update = class_getInstanceMethod(NSClassFromString(@"CAMetalDisplayLinkUpdate"), @selector(drawable));
  if (update) gUpdate = (void *)method_setImplementation(update, (IMP)Update);
  Class drawable = NSClassFromString(@"CAMetalDrawable");
  Method present = drawable ? class_getInstanceMethod(drawable, @selector(present)) : NULL;
  Log([NSString stringWithFormat:@"DRAWABLE class=%d present=%d", drawable != nil, present != NULL]);
  if (present) gPresent = (void *)method_setImplementation(present, (IMP)Present);
}
