@import Foundation;
@import CoreServices;
#import "CoreServices.h"
#import <objc/runtime.h>
#import "dlfcn.h"
#import <TSUtil.h>
#import <version.h>

// uicache on steroids

extern NSSet<NSString*>* immutableAppBundleIdentifiers(void);
extern NSDictionary* dumpEntitlementsFromBinaryAtPath(NSString* binaryPath);

NSDictionary *constructGroupsContainersForEntitlements(NSDictionary *entitlements, BOOL systemGroups) {
	if (!entitlements) return nil;

	NSString *entitlementForGroups;
	Class mcmClass;
	if (systemGroups) {
		entitlementForGroups = @"com.apple.security.system-groups";
		mcmClass = [MCMSystemDataContainer class];
	}
	else {
		entitlementForGroups = @"com.apple.security.application-groups";
		mcmClass = [MCMSharedDataContainer class];
	}

	NSArray *groupIDs = entitlements[entitlementForGroups];
	if (groupIDs && [groupIDs isKindOfClass:[NSArray class]]) {
		NSMutableDictionary *groupContainers = [NSMutableDictionary new];

		for (NSString *groupID in groupIDs) {
			MCMContainer *container = [mcmClass containerWithIdentifier:groupID createIfNecessary:YES existed:nil error:nil];
			if (container.url) {
				groupContainers[groupID] = container.url.path;
			}
		}

		return groupContainers.copy;
	}

	return nil;
}

BOOL constructContainerizationForEntitlements(NSDictionary *entitlements, NSString **customContainerOut) {
	NSNumber *noContainer = entitlements[@"com.apple.private.security.no-container"];
	if (noContainer && [noContainer isKindOfClass:[NSNumber class]]) {
		if (noContainer.boolValue) {
			return NO;
		}
	}

	NSNumber *containerRequired = entitlements[@"com.apple.private.security.container-required"];
	if (containerRequired && [containerRequired isKindOfClass:[NSNumber class]]) {
		if (!((NSNumber *)containerRequired).boolValue) {
			return NO;
		}
	}
	else if (containerRequired && [containerRequired isKindOfClass:[NSString class]]) {
		*customContainerOut = (NSString *)containerRequired;
	}

	return YES;
}

NSString *constructTeamIdentifierForEntitlements(NSDictionary *entitlements) {
	NSString *teamIdentifier = entitlements[@"com.apple.developer.team-identifier"];
	if (teamIdentifier) return teamIdentifier;
	return nil;
}

NSDictionary *constructEnvironmentVariablesForContainerPath(NSString *containerPath, BOOL isContainerized) {
	NSString *homeDir = isContainerized ? containerPath : @"/var/mobile";
	NSString *tmpDir = isContainerized ? [containerPath stringByAppendingPathComponent:@"tmp"] : @"/var/tmp";
	return @{
		@"CFFIXED_USER_HOME" : homeDir,
		@"HOME" : homeDir,
		@"TMPDIR" : tmpDir
	};
}

bool registerPath(NSString *path, BOOL unregister, BOOL forceSystem) {
	if (!path) return false;

	LSApplicationWorkspace *workspace = [LSApplicationWorkspace defaultWorkspace];
	if (unregister && ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
		LSApplicationProxy *app = [LSApplicationProxy applicationProxyForIdentifier:path];
		if (app.bundleURL) {
			path = [app bundleURL].path;
		}
	}

	path = path.stringByResolvingSymlinksInPath.stringByStandardizingPath;

	NSDictionary *appInfoPlist = [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@"Info.plist"]];
	NSString *appBundleID = [appInfoPlist objectForKey:@"CFBundleIdentifier"];
	if (!appBundleID && unregister) {
		appBundleID = [LSApplicationProxy applicationProxyForBundleURL:[NSURL fileURLWithPath:path]].bundleIdentifier;
	}

	if(appBundleID && [immutableAppBundleIdentifiers() containsObject:appBundleID.lowercaseString]) return false;
	if(!unregister && !appBundleID) return false;

	if (appBundleID && !unregister) {
		// iOS 27's lsd rejects -[LSApplicationWorkspace registerApplicationDictionary:]
		// ("You cannot use ... to register applications anymore"), which is why installs
		// used to die here with error 181. Instead: make sure the app's data container
		// exists, force LaunchServices to rescan the application databases (the same path
		// oneios-ipa's `register` uses successfully on this build), then verify the app is
		// really listed at this path before reporting success.
		NSString *appExecutablePath = [path stringByAppendingPathComponent:appInfoPlist[@"CFBundleExecutable"]];
		NSDictionary *entitlements = dumpEntitlementsFromBinaryAtPath(appExecutablePath);

		NSString *appDataContainerID = appBundleID;
		BOOL requiresContainer = constructContainerizationForEntitlements(entitlements, &appDataContainerID);
		if (requiresContainer) {
			Class containerClass = NSClassFromString(@"MCMAppDataContainer");
			NSError *containerError = nil;
			MCMContainer *appDataContainer = [containerClass containerWithIdentifier:appDataContainerID createIfNecessary:YES existed:nil error:&containerError];
			if (!appDataContainer) {
				// Another process may have created the container during the request.
				appDataContainer = [containerClass containerWithIdentifier:appDataContainerID createIfNecessary:NO existed:nil error:nil];
			}
			if (!appDataContainer) {
				NSLog(@"Error: no data container for %@: %@", appDataContainerID, containerError);
				fprintf(stderr, "Could not create data container for %s: %s\n", appDataContainerID.UTF8String, containerError.description.UTF8String ?: "no error returned");
				return false;
			}
		}

		if (![workspace respondsToSelector:@selector(_LSPrivateRebuildApplicationDatabasesForSystemApps:internal:user:)]) {
			NSLog(@"Error: LaunchServices has no application database rescan on this build");
			return false;
		}
		CFAbsoluteTime rescanStart = CFAbsoluteTimeGetCurrent();
		NSLog(@"Rescanning LaunchServices for %@", appBundleID);
		if (![workspace _LSPrivateRebuildApplicationDatabasesForSystemApps:YES internal:YES user:YES]) {
			NSLog(@"Error: LaunchServices rejected the application database rescan for %@", path);
			return false;
		}
		NSLog(@"LaunchServices rescan finished in %.1f seconds", CFAbsoluteTimeGetCurrent() - rescanStart);

		NSString *standardizedPath = path.stringByResolvingSymlinksInPath.stringByStandardizingPath;
		__block BOOL registered = NO;
		void (^checkProxy)(LSApplicationProxy *) = ^(LSApplicationProxy *proxy) {
			if (registered || !proxy) return;
			if (![[proxy bundleIdentifier] isEqualToString:appBundleID]) return;
			NSString *proxyPath = [proxy.bundleURL.path stringByResolvingSymlinksInPath];
			if (proxyPath && [proxyPath isEqualToString:standardizedPath]) {
				registered = YES;
			}
		};
		[workspace enumerateApplicationsOfType:0 block:checkProxy];
		if (!registered) {
			[workspace enumerateApplicationsOfType:1 block:checkProxy];
		}
		if (!registered) {
			NSLog(@"Error: LaunchServices did not list %@ at %@ after the rescan", appBundleID, standardizedPath);
			return false;
		}
	} else {
		NSURL *url = [NSURL fileURLWithPath:path];
		if (![workspace unregisterApplication:url]) {
			NSLog(@"Error: Unable to unregister %@", path);
			return false;
		}
	}
	return true;
}
