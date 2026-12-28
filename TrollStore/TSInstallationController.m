#import "TSInstallationController.h"

#import "TSApplicationsManager.h"
#import "TSAppInfo.h"
#import <TSUtil.h>
#import <TSPresentationDelegate.h>

extern NSUserDefaults* trollStoreUserDefaults(void);

NSString * const TSInstallConfirmNotification = @"TSInstallConfirmNotification";
NSString * const TSInstallProgressNotification = @"TSInstallProgressNotification";
// Accessed on the main queue.
static NSURLSessionDownloadTask* gDownloadTask;

@implementation TSInstallationController

+ (void)cancelDownload
{
	[gDownloadTask cancel];
}

+ (void)performAppInstallFromFile:(NSString*)pathToIPA forceInstall:(BOOL)force completion:(void (^)(int, NSString*))completion
{
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^
	{
		NSString* log = nil;
		int ret = [[TSApplicationsManager sharedInstance] installIpa:pathToIPA force:force log:&log];
		NSLog(@"[OneInstaller] install returned %d", ret);
		dispatch_async(dispatch_get_main_queue(), ^{
			if (completion) completion(ret, log);
		});
	});
}

+ (void)handleAppInstallFromFile:(NSString*)pathToIPA forceInstall:(BOOL)force completion:(void (^)(BOOL, NSError*))completionBlock
{
	dispatch_async(dispatch_get_main_queue(), ^{
		[[NSNotificationCenter defaultCenter] postNotificationName:@"TSInstallProgressStartedNotification" object:nil];
		[self performAppInstallFromFile:pathToIPA forceInstall:force completion:^(int ret, NSString* log) {
			[[NSNotificationCenter defaultCenter] postNotificationName:@"TSInstallProgressFinishedNotification" object:nil];
			[self presentAppInstallResult:ret log:log fromFile:pathToIPA completion:completionBlock];
		}];
	});
}

+ (void)presentAppInstallResult:(int)ret log:(NSString*)log fromFile:(NSString*)pathToIPA completion:(void (^)(BOOL, NSError*))completionBlock
{
			NSError* error = nil;
			if(ret != 0)
			{
				error = [[TSApplicationsManager sharedInstance] errorForCode:ret];
			}

			NSLog(@"installed app! ret:%d, error: %@", ret, error);

					if (ret == 0) {
						// success
						if(completionBlock) completionBlock(YES, nil);
					} else if (ret == 171) {
						// recoverable error
						UIAlertController* errorAlert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Install Error %d", ret] message:[error localizedDescription] preferredStyle:UIAlertControllerStyleAlert];
						UIAlertAction* closeAction = [UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action)
						{
							if(completionBlock) completionBlock(NO, error);
						}];
						[errorAlert addAction:closeAction];

						UIAlertAction* forceInstallAction = [UIAlertAction actionWithTitle:@"Force Installation" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action)
						{
							[self handleAppInstallFromFile:pathToIPA forceInstall:YES completion:completionBlock];
						}];
						[errorAlert addAction:forceInstallAction];

						[TSPresentationDelegate presentViewController:errorAlert animated:YES completion:nil];
					} else if (ret == 182) {
						// non-fatal informative message
						UIAlertController* rebootNotification = [UIAlertController alertControllerWithTitle:@"Reboot Required" message:[error localizedDescription] preferredStyle:UIAlertControllerStyleAlert];
						UIAlertAction* closeAction = [UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:^(UIAlertAction* action)
						{
							if(completionBlock) completionBlock(YES, nil);
						}];
						[rebootNotification addAction:closeAction];

						UIAlertAction* rebootAction = [UIAlertAction actionWithTitle:@"Reboot Now" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action)
						{
							if(completionBlock) completionBlock(YES, nil);
							spawnRoot(rootHelperPath(), @[@"reboot"], nil, nil);
						}];
						[rebootNotification addAction:rebootAction];

						[TSPresentationDelegate presentViewController:rebootNotification animated:YES completion:nil];
					} else if (ret == 184) {
						// warning
						UIAlertController* warningAlert = [UIAlertController alertControllerWithTitle:@"Warning" message:[error localizedDescription] preferredStyle:UIAlertControllerStyleAlert];
						UIAlertAction* closeAction = [UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:^(UIAlertAction* action)
						{
							if(completionBlock) completionBlock(YES, nil);
						}];
						[warningAlert addAction:closeAction];

						[TSPresentationDelegate presentViewController:warningAlert animated:YES completion:nil];
					} else {
						// unrecoverable error
						UIAlertController* errorAlert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Install Error %d", ret] message:[error localizedDescription] preferredStyle:UIAlertControllerStyleAlert];
						UIAlertAction* closeAction = [UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleDefault handler:nil];
						[errorAlert addAction:closeAction];

						UIAlertAction* copyLogAction = [UIAlertAction actionWithTitle:@"Copy Debug Log" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action)
						{
							UIPasteboard* pasteboard = [UIPasteboard generalPasteboard];
							pasteboard.string = log;
						}];
						[errorAlert addAction:copyLogAction];

						[TSPresentationDelegate presentViewController:errorAlert animated:YES completion:nil];

						if(completionBlock) completionBlock(NO, error);
					}
}

+ (void)presentInstallationAlertIfEnabledForFile:(NSString*)pathToIPA isRemoteInstall:(BOOL)remoteInstall completion:(void (^)(BOOL, NSError*))completionBlock
{
	NSNumber* installAlertConfigurationNum = [trollStoreUserDefaults() objectForKey:@"installAlertConfiguration"];
	NSUInteger installAlertConfiguration = 0;
	if(installAlertConfigurationNum)
	{
		installAlertConfiguration = installAlertConfigurationNum.unsignedIntegerValue;
		if(installAlertConfiguration > 2)
		{
			// broken pref? revert to 0
			installAlertConfiguration = 0;
		}
	}

	// Check if user disabled alert for this kind of install
	if(installAlertConfiguration > 0)
	{
		if(installAlertConfiguration == 2 || (installAlertConfiguration == 1 && !remoteInstall))
		{
			[self handleAppInstallFromFile:pathToIPA completion:completionBlock];
			return;
		}
	}

	// The SwiftUI layer presents the confirm bottom sheet.
	[[NSNotificationCenter defaultCenter] postNotificationName:TSInstallConfirmNotification object:nil userInfo:@{@"path": pathToIPA}];
	if(completionBlock) completionBlock(YES, nil);
}

+ (void)handleAppInstallFromFile:(NSString*)pathToIPA completion:(void (^)(BOOL, NSError*))completionBlock
{
	[self handleAppInstallFromFile:pathToIPA forceInstall:NO completion:completionBlock];
}

+ (void)handleAppInstallFromRemoteURL:(NSURL*)remoteURL completion:(void (^)(BOOL, NSError*))completionBlock
{
    if(!remoteURL || !remoteURL.scheme.length) {
        NSError* error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadURL userInfo:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Error" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleDefault handler:nil]];
            [TSPresentationDelegate presentViewController:alert animated:YES completion:nil];
            if(completionBlock) completionBlock(NO, error);
        });
        return;
    }

    NSURLRequest* downloadRequest = [NSURLRequest requestWithURL:remoteURL];
    dispatch_async(dispatch_get_main_queue(), ^{
        if(gDownloadTask) {
            if(completionBlock) completionBlock(NO, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorResourceUnavailable userInfo:nil]);
            return;
        }
        NSURLSessionDownloadTask* downloadTask = [NSURLSession.sharedSession downloadTaskWithRequest:downloadRequest completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
            NSError* downloadError = error;
            NSString* tmpIpaPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"tmp.ipa"];
            if(!downloadError && [response isKindOfClass:NSHTTPURLResponse.class]) {
                NSInteger status = ((NSHTTPURLResponse*)response).statusCode;
                if(status < 200 || status >= 300) {
                    downloadError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse
                                                    userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"The server returned HTTP %ld.", (long)status]}];
                }
            }
            if(!downloadError) {
                if(!location) {
                    downloadError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotCreateFile userInfo:nil];
                } else {
                    NSFileManager* fm = NSFileManager.defaultManager;
                    if([fm fileExistsAtPath:tmpIpaPath]) [fm removeItemAtPath:tmpIpaPath error:&downloadError];
                    // NSURLSession removes its temporary file when this completion
                    // handler returns. Move it before dispatching to the main queue.
                    if(!downloadError) [fm moveItemAtPath:location.path toPath:tmpIpaPath error:&downloadError];
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                gDownloadTask = nil;
                [[NSNotificationCenter defaultCenter] postNotificationName:@"TSDownloadProgressFinishedNotification" object:nil];
                if([downloadError.domain isEqualToString:NSURLErrorDomain] && downloadError.code == NSURLErrorCancelled) {
                    if(completionBlock) completionBlock(NO, downloadError);
                    return;
                }
                if(downloadError) {
                    UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Error" message:[NSString stringWithFormat:@"Error downloading app: %@", downloadError.localizedDescription] preferredStyle:UIAlertControllerStyleAlert];
                    [alert addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleDefault handler:nil]];
                    [TSPresentationDelegate presentViewController:alert animated:YES completion:^{
                        if(completionBlock) completionBlock(NO, downloadError);
                    }];
                } else {
                    [self presentInstallationAlertIfEnabledForFile:tmpIpaPath isRemoteInstall:YES completion:^(BOOL success, NSError* installError) {
                        // The IPA must survive until the user confirms.
                        if(completionBlock) completionBlock(success, installError);
                    }];
                }
            });
        }];
        gDownloadTask = downloadTask;
        [[NSNotificationCenter defaultCenter] postNotificationName:@"TSDownloadProgressStartedNotification" object:nil];
        [downloadTask resume];
    });
}

+ (void)installLdid
{
	fetchLatestLdidVersion(^(NSString* latestVersion)
	{
		if(!latestVersion) return;
		dispatch_async(dispatch_get_main_queue(), ^
		{
			NSURL* ldidURL = [NSURL URLWithString:@"https://github.com/opa334/ldid/releases/latest/download/ldid"];
			NSURLRequest* ldidRequest = [NSURLRequest requestWithURL:ldidURL];

			[TSPresentationDelegate startActivity:@"Installing ldid"];

			NSURLSessionDownloadTask* downloadTask = [NSURLSession.sharedSession downloadTaskWithRequest:ldidRequest completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error)
			{
				if(error)
				{
					UIAlertController* errorAlert = [UIAlertController alertControllerWithTitle:@"Error" message:[NSString stringWithFormat:@"Error downloading ldid: %@", error] preferredStyle:UIAlertControllerStyleAlert];
					UIAlertAction* closeAction = [UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleDefault handler:nil];
					[errorAlert addAction:closeAction];

					dispatch_async(dispatch_get_main_queue(), ^
					{
						[TSPresentationDelegate stopActivityWithCompletion:^
						{
							[TSPresentationDelegate presentViewController:errorAlert animated:YES completion:nil];
						}];
					});
				}
				else if(location)
				{
					spawnRoot(rootHelperPath(), @[@"install-ldid", location.path, latestVersion], nil, nil);
					dispatch_async(dispatch_get_main_queue(), ^
					{
						[TSPresentationDelegate stopActivityWithCompletion:nil];
						[[NSNotificationCenter defaultCenter] postNotificationName:@"TrollStoreReloadSettingsNotification" object:nil userInfo:nil];
					});
				}
			}];

			[downloadTask resume];
		});
	});
}

// Simulator flow: fresh random bundle id, then the same details alert,
// Installing activity and stored install a real IPA gets.
+ (void)handleSimulatedInstallFromFile:(NSString*)pathToIPA
{
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^
	{
		NSFileManager* fm = NSFileManager.defaultManager;
		NSString* work = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
		[fm createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:nil];

		NSString *(^q)(NSString *) = ^NSString *(NSString *s) { return [NSString stringWithFormat:@"'%@'", [s stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]]; };
		FILE* p = popen([NSString stringWithFormat:@"/usr/bin/unzip -qq %@ -d %@", q(pathToIPA), q(work)].UTF8String, "r");
		if (p) { while (!feof(p)) fgetc(p); pclose(p); }

		NSString* payload = [work stringByAppendingPathComponent:@"Payload"];
		NSString* appBundle = nil;
		for (NSString* item in [fm contentsOfDirectoryAtPath:payload error:nil] ?: @[])
		{
			if ([item.pathExtension isEqualToString:@"app"]) { appBundle = [payload stringByAppendingPathComponent:item]; break; }
		}
		if (!appBundle)
		{
			dispatch_async(dispatch_get_main_queue(), ^
			{
				UIAlertController* errorAlert = [UIAlertController alertControllerWithTitle:@"Error" message:@"The IPA does not contain an app." preferredStyle:UIAlertControllerStyleAlert];
				[errorAlert addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleDefault handler:nil]];
				[TSPresentationDelegate presentViewController:errorAlert animated:YES completion:nil];
			});
			return;
		}

		// Random bundle id so repeated simulated installs stay distinct.
		NSMutableDictionary* info = [[NSDictionary dictionaryWithContentsOfFile:[appBundle stringByAppendingPathComponent:@"Info.plist"]] mutableCopy] ?: [NSMutableDictionary new];
		info[@"CFBundleIdentifier"] = [NSString stringWithFormat:@"com.oneinstaller.sim.%08X%08X", arc4random(), arc4random()];
		[info writeToFile:[appBundle stringByAppendingPathComponent:@"Info.plist"] atomically:YES];

		p = popen([NSString stringWithFormat:@"cd %@ && /usr/bin/zip -qr sim.ipa Payload", q(work)].UTF8String, "r");
		if (p) { while (!feof(p)) fgetc(p); pclose(p); }

		NSString* simIpa = [work stringByAppendingPathComponent:@"sim.ipa"];
		dispatch_async(dispatch_get_main_queue(), ^
		{
			[self presentInstallationAlertIfEnabledForFile:simIpa isRemoteInstall:NO completion:^(BOOL success, NSError* error) {}];
		});
	});
}

// No file picker: build a throwaway IPA on the spot (random bundle id, the
// app's own binary as the executable) and run the install confirmation flow.
+ (void)simulateInstall
{
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^
	{
		NSFileManager* fm = NSFileManager.defaultManager;
		NSString* work = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
		NSString* appBundle = [work stringByAppendingPathComponent:@"Payload/Simulated App.app"];
		[fm createDirectoryAtPath:appBundle withIntermediateDirectories:YES attributes:nil error:nil];

		NSString* bundleId = [NSString stringWithFormat:@"com.oneinstaller.sim.%08X%08X", arc4random(), arc4random()];
		NSMutableDictionary* info = [@{
			@"CFBundleExecutable": @"Simulated App",
			@"CFBundleIdentifier": bundleId,
			@"CFBundleName": @"Simulated App",
			@"CFBundleDisplayName": @"Simulated App",
			@"CFBundlePackageType": @"APPL",
			@"CFBundleShortVersionString": @"1.0",
			@"CFBundleVersion": @"1",
			@"MinimumOSVersion": @"26.0",
		} mutableCopy];

		// Give it an icon so the list and sheets show something.
		// TSAppInfo parses "<IconName><size>@<scale>.png", so name it Icon180@3x.
		NSString* iconSrc = [NSString stringWithFormat:@"%@/AppIcon60x60@3x.png", [NSBundle mainBundle].bundlePath];
		if([[NSFileManager defaultManager] fileExistsAtPath:iconSrc])
		{
			[[NSFileManager defaultManager] copyItemAtPath:iconSrc toPath:[appBundle stringByAppendingPathComponent:@"Icon180@3x.png"] error:nil];
			info[@"CFBundleIcons"] = @{ @"CFBundlePrimaryIcon": @{ @"CFBundleIconFiles": @[@"Icon"] } };
		}

		[info writeToFile:[appBundle stringByAppendingPathComponent:@"Info.plist"] atomically:YES];

		// A real Mach-O so the simulated app is launchable.
		NSString* exe = [NSBundle mainBundle].executablePath;
		[fm copyItemAtPath:exe toPath:[appBundle stringByAppendingPathComponent:@"Simulated App"] error:nil];

		NSString *(^q)(NSString *) = ^NSString *(NSString *s) { return [NSString stringWithFormat:@"'%@'", [s stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]]; };
		FILE* p = popen([NSString stringWithFormat:@"cd %@ && /usr/bin/zip -qr sim.ipa Payload", q(work)].UTF8String, "r");
		if (p) { while (!feof(p)) fgetc(p); pclose(p); }

		NSString* simIpa = [work stringByAppendingPathComponent:@"sim.ipa"];
		dispatch_async(dispatch_get_main_queue(), ^
		{
			[self presentInstallationAlertIfEnabledForFile:simIpa isRemoteInstall:NO completion:^(BOOL success, NSError* error) {}];
		});
	});
}

@end
