// Probe: send WindowServer an accessibility matrix + scale (the Mac path for Reduce White Point).
// usage: apply_scale <scale>   (identity matrix; scale 1.0 = off)
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <CoreFoundation/CoreFoundation.h>
typedef int (*SetAdj)(CFDictionaryRef);
int main(int argc, char **argv) {
  void *sl = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);
  SetAdj set = (SetAdj)dlsym(sl, "SLSSetAccessibilityAdjustments");
  CFStringRef kM = *(CFStringRef *)dlsym(sl, "kSLSAccessibilityAdjustmentMatrix");
  CFStringRef kS = *(CFStringRef *)dlsym(sl, "kSLSAccessibilityAdjustmentScale");
  CFStringRef kO = *(CFStringRef *)dlsym(sl, "kSLSAccessibilityAdjustmentOptions");
  CFStringRef kT = *(CFStringRef *)dlsym(sl, "kSLSAccessibilityTargetDisplay");
  char b[4][128]; CFStringGetCString(kM,b[0],128,0); CFStringGetCString(kS,b[1],128,0); CFStringGetCString(kO,b[2],128,0); CFStringGetCString(kT,b[3],128,0);
  printf("keys: matrix=%s scale=%s options=%s target=%s\n", b[0], b[1], b[2], b[3]);
  double scale = argc > 1 ? atof(argv[1]) : 1.0;
  float m[9] = {1,0,0, 0,1,0, 0,0,1};
  CFDataRef data = CFDataCreate(NULL, (const UInt8 *)m, sizeof m);
  CFNumberRef s = CFNumberCreate(NULL, kCFNumberDoubleType, &scale);
  const void *keys[] = {kM, kS}; const void *vals[] = {data, s};
  CFDictionaryRef d = CFDictionaryCreate(NULL, keys, vals, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  int err = set(d);
  printf("SLSSetAccessibilityAdjustments(scale=%.4f) -> %d\n", scale, err);
  return err;
}
