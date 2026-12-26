#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <execinfo.h>
#include <sys/time.h>
static FILE *gLog;
static BOOL gDrop;
static double Now(void) { struct timeval t; gettimeofday(&t, NULL); return t.tv_sec * 1000.0 + t.tv_usec / 1000.0; }
static NSString *Who(CALayer *layer) {
  NSMutableArray *names = [NSMutableArray array];
  for (CALayer *at = layer; at && names.count < 7; at = at.superlayer) [names addObject:[NSString stringWithFormat:@"%s/%s", object_getClassName(at), at.delegate ? object_getClassName(at.delegate) : "-"]];
  return [names componentsJoinedByString:@" < "];
}
static BOOL OnPage(CALayer *layer) {
  for (CALayer *at = layer; at; at = at.superlayer) {
    NSString *name = at.delegate ? @(object_getClassName(at.delegate)) : @"";
    if ([name containsString:@"RenderWidgetHostView"] || [name containsString:@"GPUINativeViewContainer"] || [name containsString:@"WebContentsView"]) return YES;
  }
  return NO;
}
static void Stack(void) {
  void *frames[30]; int n = backtrace(frames, 30);
  for (int i = 2; i < n; i++) {
    Dl_info info; if (!dladdr(frames[i], &info)) continue;
    const char *image = strrchr(info.dli_fname, '/');
    fprintf(gLog, "    %s+0x%lx %s\n", image ? image + 1 : info.dli_fname, (unsigned long)((char *)frames[i] - (char *)info.dli_fbase), info.dli_sname ? info.dli_sname : "");
  }
}
static void (*gAdd)(CALayer *, SEL, CAAnimation *, NSString *);
static void Add(CALayer *self, SEL sel, CAAnimation *animation, NSString *key) {
  BOOL page = OnPage(self);
  CGRect f = self.frame;
  NSString *path = [animation isKindOfClass:CAPropertyAnimation.class] ? ((CAPropertyAnimation *)animation).keyPath : [animation isKindOfClass:CATransition.class] ? ((CATransition *)animation).type : @"";
  fprintf(gLog, "ADD %.1f key=%s class=%s path=%s duration=%.3f disabled=%d page=%d size=%.0fx%.0f %s\n", Now(), key.UTF8String ?: "-", object_getClassName(animation), path.UTF8String ?: "-", animation.duration ?: CATransaction.animationDuration, CATransaction.disableActions, page, f.size.width, f.size.height, Who(self).UTF8String);
  if (page) Stack();
  fflush(gLog);
  if (gDrop && page) return;
  gAdd(self, sel, animation, key);
}
static void (*gAlpha)(NSView *, SEL, CGFloat);
static void Alpha(NSView *self, SEL sel, CGFloat alpha) {
  if ([@(object_getClassName(self)) containsString:@"GPUINativeViewContainer"]) { fprintf(gLog, "ALPHA %.1f %.2f was %.2f implicit=%d disabled=%d layer=%.2f\n", Now(), alpha, self.alphaValue, NSAnimationContext.currentContext.allowsImplicitAnimation, CATransaction.disableActions, self.layer.opacity); fflush(gLog); }
  gAlpha(self, sel, alpha);
}
static void (*gHidden)(NSView *, SEL, BOOL);
static void Hidden(NSView *self, SEL sel, BOOL hidden) {
  NSString *name = @(object_getClassName(self));
  if (self.hidden != hidden && ([name containsString:@"GPUINativeViewContainer"] || [name containsString:@"RenderWidgetHostView"])) { fprintf(gLog, "HIDDEN %.1f %s %d implicit=%d disabled=%d\n", Now(), name.UTF8String, hidden, NSAnimationContext.currentContext.allowsImplicitAnimation, CATransaction.disableActions); fflush(gLog); }
  gHidden(self, sel, hidden);
}
__attribute__((constructor)) static void Start(void) {
  const char *path = getenv("LAYER_LOG");
  if (!path || !(gLog = fopen(path, "a"))) return;
  gDrop = getenv("LAYER_DROP") != NULL;
  fprintf(gLog, "START %.1f pid %d drop %d\n", Now(), getpid(), gDrop); fflush(gLog);
  Method m = class_getInstanceMethod(CALayer.class, @selector(addAnimation:forKey:));
  gAdd = (void *)method_setImplementation(m, (IMP)Add);
  m = class_getInstanceMethod(NSView.class, @selector(setAlphaValue:));
  gAlpha = (void *)method_setImplementation(m, (IMP)Alpha);
  m = class_getInstanceMethod(NSView.class, @selector(setHidden:));
  gHidden = (void *)method_setImplementation(m, (IMP)Hidden);
}
