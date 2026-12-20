//
//  OpenCCBridge.mm
//  Squirrel
//
//  Implements OpenCCBridge against OpenCC's stable C API loaded dynamically
//  from libopencc.1.4.dylib (bundled alongside librime 1.19.0) with a
//  RTLD_DEFAULT fallback for older statically-linked librime builds. This
//  eliminates any link-time C++ ABI coupling between Squirrel and librime's
//  internal OpenCC version.
//

#import "OpenCCBridge.h"
#include <dlfcn.h>

typedef void *opencc_t;
typedef opencc_t (*opencc_open_fn)(const char *configFileName);
typedef int (*opencc_close_fn)(opencc_t);
typedef char *(*opencc_convert_utf8_fn)(opencc_t, const char *input, size_t length);
typedef void (*opencc_convert_utf8_free_fn)(char *str);
typedef const char *(*opencc_error_fn)(void);

struct OpenCCAPI {
  opencc_open_fn open;
  opencc_close_fn close;
  opencc_convert_utf8_fn convert_utf8;
  opencc_convert_utf8_free_fn convert_utf8_free;
  opencc_error_fn error;
};

static const OpenCCAPI *loadOpenCCAPI(void) {
  static OpenCCAPI api;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    void *handle = NULL;
    NSString *frameworksPath = [[NSBundle mainBundle] privateFrameworksPath];
    if (frameworksPath.length > 0) {
      NSArray<NSString *> *candidates = @[
        @"libopencc.1.4.dylib",
        @"libopencc.1.2.dylib",
        @"libopencc.1.1.dylib",
        @"libopencc.dylib",
      ];
      for (NSString *name in candidates) {
        NSString *path = [frameworksPath stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
          handle = dlopen(path.fileSystemRepresentation, RTLD_LAZY | RTLD_LOCAL);
          if (handle) break;
        }
      }
    }
    if (!handle) {
      handle = dlopen("@rpath/libopencc.1.4.dylib", RTLD_LAZY | RTLD_LOCAL);
    }
    void *symSource = handle ?: RTLD_DEFAULT;
    api.open = (opencc_open_fn)dlsym(symSource, "opencc_open");
    api.close = (opencc_close_fn)dlsym(symSource, "opencc_close");
    api.convert_utf8 = (opencc_convert_utf8_fn)dlsym(symSource, "opencc_convert_utf8");
    api.convert_utf8_free = (opencc_convert_utf8_free_fn)dlsym(symSource, "opencc_convert_utf8_free");
    api.error = (opencc_error_fn)dlsym(symSource, "opencc_error");
    if (!api.open || !api.close || !api.convert_utf8 || !api.convert_utf8_free) {
      NSLog(@"[SquirrelVoice] OpenCC C API symbols not found (handle=%p)", handle);
      api = {};
    }
  });
  return api.open ? &api : NULL;
}

// opencc_open returns (opencc_t)-1 — not NULL — on failure.
static opencc_t const kOpenCCInvalid = (opencc_t)(intptr_t)-1;

@implementation OpenCCBridge {
  opencc_t _converter;
}

+ (instancetype)s2twpConverter {
  static OpenCCBridge *shared;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    shared = [[OpenCCBridge alloc] initWithConfig:@"opencc/s2twp.json"];
  });
  return shared;
}

- (instancetype)initWithConfig:(NSString *)config {
  if (self = [super init]) {
    const OpenCCAPI *api = loadOpenCCAPI();
    if (!api) {
      _converter = NULL;
      return self;
    }
    NSString *resolved = config;
    if (![config isAbsolutePath]) {
      NSString *shared = [[NSBundle mainBundle] sharedSupportPath];
      if (shared.length > 0) {
        NSString *candidate = [shared stringByAppendingPathComponent:config];
        if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) {
          resolved = candidate;
        }
      }
    }
    _converter = api->open(resolved.fileSystemRepresentation);
    if (_converter == kOpenCCInvalid) {
      const char *err = api->error ? api->error() : "unknown";
      NSLog(@"[SquirrelVoice] OpenCC open failed for %@: %s", resolved, err);
      _converter = NULL;
    }
  }
  return self;
}

- (NSString *)convert:(NSString *)input {
  const OpenCCAPI *api = loadOpenCCAPI();
  if (!api || _converter == NULL || input.length == 0) {
    return input;
  }
  char *out = api->convert_utf8(_converter, input.UTF8String, (size_t)-1);
  if (out == NULL) {
    return input;
  }
  NSString *result = [NSString stringWithUTF8String:out];
  api->convert_utf8_free(out);
  return result ?: input;
}

- (void)dealloc {
  const OpenCCAPI *api = loadOpenCCAPI();
  if (api && _converter != NULL && _converter != kOpenCCInvalid) {
    api->close(_converter);
  }
}

@end
