#import "TSAppInfo.h"
#import "TSInstallationController.h"
#import <UIKit/UIKit.h>

// The Swift object references the UIKit overlay's force-load symbol; UIKit is
// linked explicitly, so a no-op definition satisfies the linker.
__attribute__((used)) int _swift_FORCE_LOAD_$_swiftUIKit;

UIImage* imageWithSize(UIImage* image, CGSize size)
{
	if(CGSizeEqualToSize(image.size, size)) return image;
	UIGraphicsBeginImageContextWithOptions(size, NO, UIScreen.mainScreen.scale);
	CGRect imageRect = CGRectMake(0.0, 0.0, size.width, size.height);
	[image drawInRect:imageRect];
	UIImage* outImage = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return outImage;
}

// Swift-name-stable entry points for the two methods whose imported Swift
// names the importer mangles (loadInfoWithCompletion:, presentInstallationAlertIfEnabledForFile:...).
void TSLoadInfo(TSAppInfo *info, void (^completion)(NSError *))
{
	[info loadInfoWithCompletion:completion];
}

void TSPresentInstallAlert(NSString *path, BOOL remote)
{
	[TSInstallationController presentInstallationAlertIfEnabledForFile:path isRemoteInstall:remote completion:nil];
}