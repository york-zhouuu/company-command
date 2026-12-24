// Read system-wide Energy Model channels. No elevated privileges.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
using Obj=CFTypeRef;
static void *lib=dlopen("/usr/lib/libIOReport.dylib",RTLD_LAZY);
#define FUNC(name,R,...) static auto name=(R(*)(__VA_ARGS__))dlsym(lib,#name)
FUNC(IOReportCopyChannelsInGroup,Obj,CFStringRef,CFStringRef,uint64_t,uint64_t,uint64_t);
FUNC(IOReportCreateSubscription,Obj,Obj,Obj,Obj*,uint64_t,Obj);
FUNC(IOReportCreateSamples,Obj,Obj,Obj,Obj);
FUNC(IOReportChannelGetChannelName,CFStringRef,Obj);
FUNC(IOReportChannelGetUnitLabel,CFStringRef,Obj);
FUNC(IOReportSimpleGetIntegerValue,int64_t,Obj,int);
extern "C" const char *snapshot(){
 @autoreleasepool {
  static Obj channels=IOReportCopyChannelsInGroup(CFSTR("Energy Model"),NULL,0,0,0);
  static Obj subch;
  static Obj sub=IOReportCreateSubscription(NULL,channels,&subch,0,NULL);
  if(!sub)return strdup("{}");
  NSDictionary *ss=CFBridgingRelease(IOReportCreateSamples(sub,channels,NULL));
  NSMutableDictionary *m=[NSMutableDictionary new];
  for(id entry in ss[@"IOReportChannels"]){
   Obj r=(__bridge Obj)entry;
   NSString *key=(__bridge NSString*)IOReportChannelGetChannelName(r);
   NSString *unit=(__bridge NSString*)IOReportChannelGetUnitLabel(r);
   if(key)m[[NSString stringWithFormat:@"%@ (%@)",key,unit]]=@(IOReportSimpleGetIntegerValue(r,0));
  }
  NSData *bytes=[NSJSONSerialization dataWithJSONObject:m options:0 error:nil];
  return strdup([[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] UTF8String]);
 }
}
extern "C" void release_sample(char *s){free(s);}
