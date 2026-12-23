#import <UIKit/UIKit.h>
#import "TSUtil.h"
#import "TSAppInfo.h"
#import "TSApplicationsManager.h"
#import "TSInstallationController.h"
#import "TSPresentationDelegate.h"

extern NSUserDefaults* trollStoreUserDefaults(void);

@interface UIImage (TSLiteIcons)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleID format:(NSInteger)format scale:(double)scale;
@end

void TSLoadInfo(id info, void (^completion)(NSError *));
void TSPresentInstallAlert(NSString *path, BOOL remote);