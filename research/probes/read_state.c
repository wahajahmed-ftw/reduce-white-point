// Read-only probe: prints Apple's hidden Reduce White Point state on macOS.
#include <dlfcn.h>
#include <stdio.h>
#include <stdbool.h>
#include <CoreFoundation/CoreFoundation.h>
int main(void) {
  void *ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
  void *ma = dlopen("/System/Library/Frameworks/MediaAccessibility.framework/MediaAccessibility", RTLD_NOW);
  bool (*enabled)(void) = dlsym(ax, "_AXSReduceWhitePointEnabled");
  double (*inten)(void) = dlsym(ma, "MADisplayFilterPrefGetReduceWhitePointIntensity");
  float (*inten_f)(void) = dlsym(ma, "MADisplayFilterPrefGetReduceWhitePointIntensity");
  double *mn = dlsym(ma, "kMADisplayFilterPrefReduceWhitePointIntensityMin");
  double *mx = dlsym(ma, "kMADisplayFilterPrefReduceWhitePointIntensityMax");
  float *mnf = (float*)mn, *mxf = (float*)mx;
  CFStringRef *key = dlsym(ma, "kMADisplayFilterPrefReduceWhitePointIntensityKey");
  CFStringRef *note = dlsym(ax, "kAXSReduceWhitePointEnabledNotification");
  printf("enabled=%d\n", enabled ? enabled() : -1);
  printf("intensity(double)=%f intensity(float)=%f\n", inten(), (double)inten_f());
  printf("min/max as double: %f %f ; as float: %f %f\n", *mn, *mx, *mnf, *mxf);
  printf("raw min bytes: %016llx max: %016llx\n", *(unsigned long long*)mn, *(unsigned long long*)mx);
  if (key) { char b[256]; CFStringGetCString(*key,b,256,kCFStringEncodingUTF8); printf("key=%s\n", b);}
  if (note) { char b[256]; CFStringGetCString(*note,b,256,kCFStringEncodingUTF8); printf("notification=%s\n", b);}
  return 0;
}
